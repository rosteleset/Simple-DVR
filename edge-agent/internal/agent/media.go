package agent

import (
	"context"
	"fmt"
	"net"
	"net/url"
	"strings"
	"sync"
	"time"
)

type MediaManager struct {
	agent *Agent
	mu    sync.RWMutex
	items map[string]*MediaSession
}

type MediaSession struct {
	SessionID  string     `json:"sessionId,omitempty"`
	CameraID   string     `json:"cameraId"`
	CameraName string     `json:"cameraName"`
	Backend    string     `json:"backend"`
	Transport  string     `json:"transport"`
	PublishURL string     `json:"publishUrl,omitempty"`
	Running    bool       `json:"running"`
	StartedAt  string     `json:"startedAt,omitempty"`
	StoppedAt  string     `json:"stoppedAt,omitempty"`
	LastError  string     `json:"lastError,omitempty"`
	Restarts   int        `json:"restarts"`
	NextRetry  string     `json:"nextRetry,omitempty"`
	Stats      MediaStats `json:"stats"`

	cancel context.CancelFunc
}

func NewMediaManager(agent *Agent) *MediaManager {
	return &MediaManager{agent: agent, items: make(map[string]*MediaSession)}
}

func (m *MediaManager) Start(camera CameraConfig, transport string, publishURL string) error {
	if !camera.Enabled {
		return fmt.Errorf("camera is disabled")
	}
	if !camera.ForwardingEnabled {
		return fmt.Errorf("media forwarding is disabled")
	}
	if publishURL == "" {
		return fmt.Errorf("publish URL is required")
	}
	if err := validateRTSPReachable(camera.RTSPURL, 5*time.Second); err != nil {
		return err
	}

	redactedPublishURL := redactURL(publishURL)
	transport = normalizePublishTransport(transport, publishURL)
	sessionID := mediaSessionID()
	var replaceCancel context.CancelFunc

	m.mu.Lock()
	if existing, ok := m.items[camera.ID]; ok && existing.Running {
		if existing.PublishURL == redactedPublishURL {
			m.mu.Unlock()
			return nil
		}
		replaceCancel = existing.cancel
	} else if m.runningLocked() >= m.agent.Config().MaxConcurrentMedia {
		m.mu.Unlock()
		return fmt.Errorf("max concurrent media sessions reached")
	}
	cfg := m.agent.Config()
	runner, err := newMediaRunner(cfg.MediaRunner, m.agent)
	if err != nil {
		m.mu.Unlock()
		return err
	}
	ctx, cancel := context.WithCancel(context.Background())
	session := &MediaSession{
		SessionID:  sessionID,
		CameraID:   camera.ID,
		CameraName: camera.Name,
		Backend:    runner.Name(),
		Transport:  transport,
		PublishURL: redactedPublishURL,
		Running:    true,
		StartedAt:  nowUTC(),
		cancel:     cancel,
	}
	m.items[camera.ID] = session
	m.mu.Unlock()

	if replaceCancel != nil {
		m.agent.logs.Printf("replacing media publish session camera=%s", camera.ID)
		replaceCancel()
	}

	go m.run(ctx, sessionID, runner, camera, transport, publishURL)
	return nil
}

func (m *MediaManager) Stop(cameraID string, reason string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if session, ok := m.items[cameraID]; ok && session.cancel != nil {
		m.agent.logs.Printf("stopping media camera=%s reason=%s", cameraID, reason)
		session.cancel()
	}
}

func (m *MediaManager) StopAll(reason string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, session := range m.items {
		if session.cancel != nil {
			m.agent.logs.Printf("stopping media camera=%s reason=%s", session.CameraID, reason)
			session.cancel()
		}
	}
}

func (m *MediaManager) Status() []MediaSession {
	m.mu.RLock()
	defer m.mu.RUnlock()
	out := make([]MediaSession, 0, len(m.items))
	for _, item := range m.items {
		copyItem := *item
		copyItem.cancel = nil
		out = append(out, copyItem)
	}
	return out
}

func (m *MediaManager) run(ctx context.Context, sessionID string, runner MediaRunner, camera CameraConfig, transport string, publishURL string) {
	backoff := 1 * time.Second
	for {
		m.setRetry(camera.ID, sessionID, "")
		cfg := m.agent.Config()
		attemptCtx, attemptCancel := context.WithCancel(ctx)
		progressCh := make(chan MediaStats, 1)
		watchdogResult := m.watchMediaProgress(
			attemptCtx,
			attemptCancel,
			camera.ID,
			sessionID,
			runner.Name(),
			time.Duration(cfg.MediaNoProgressTimeoutSec)*time.Second,
			progressCh,
		)
		err := runner.Run(attemptCtx, MediaRunRequest{
			Camera:     camera,
			Transport:  transport,
			PublishURL: publishURL,
			Config:     cfg,
			UpdateStats: func(stats MediaStats) {
				m.updateStats(camera.ID, sessionID, stats)
				signalMediaProgress(progressCh, stats)
			},
		})
		attemptCancel()
		if watchdogErr := <-watchdogResult; watchdogErr != nil && ctx.Err() == nil {
			err = watchdogErr
		}
		if ctx.Err() != nil {
			m.finish(camera.ID, sessionID, nil)
			return
		}
		if err == nil {
			err = fmt.Errorf("media runner exited")
		}
		wait := backoff
		if transport == "srt" {
			wait += mediaSRTJitter(camera.ID)
		}
		m.markRetry(camera.ID, sessionID, err, wait)
		m.agent.logs.Printf(
			"media runner failed camera=%s runner=%s retry_in=%s error=%s",
			camera.ID,
			runner.Name(),
			wait,
			err,
		)
		if !sleepContextDone(ctx, wait) {
			m.finish(camera.ID, sessionID, nil)
			return
		}
		if backoff < 30*time.Second {
			backoff *= 2
		}
	}
}

func mediaSRTJitter(cameraID string) time.Duration {
	sum := 0
	for _, char := range cameraID {
		sum += int(char)
	}
	return time.Duration(250+sum%750) * time.Millisecond
}

func normalizePublishTransport(transport string, publishURL string) string {
	transport = strings.ToLower(strings.TrimSpace(transport))
	scheme := ""
	if parsed, err := url.Parse(publishURL); err == nil {
		scheme = strings.ToLower(parsed.Scheme)
	}
	if transport == "srt" || scheme == "srt" {
		return "srt"
	}
	return "rtmp"
}

func (m *MediaManager) watchMediaProgress(
	ctx context.Context,
	cancel context.CancelFunc,
	cameraID string,
	sessionID string,
	runnerName string,
	timeout time.Duration,
	progress <-chan MediaStats,
) <-chan error {
	done := make(chan error, 1)
	if timeout <= 0 {
		done <- nil
		close(done)
		return done
	}
	go func() {
		defer close(done)
		timer := time.NewTimer(timeout)
		defer timer.Stop()
		lastMarker := int64(0)
		for {
			select {
			case <-ctx.Done():
				done <- nil
				return
			case stats := <-progress:
				if marker := mediaStatsProgressMarker(stats); marker > 0 && marker != lastMarker {
					lastMarker = marker
					resetTimer(timer, timeout)
				}
			case <-timer.C:
				errText := fmt.Sprintf("media no progress for %s", timeout)
				err := fmt.Errorf("%s", errText)
				m.agent.logs.Printf("media no-progress watchdog camera=%s runner=%s timeout=%s", cameraID, runnerName, timeout)
				m.updateStats(cameraID, sessionID, MediaStats{
					Connected:       false,
					LastProgressAt:  nowUTC(),
					LastMessage:     "no_progress_watchdog",
					LastError:       errText,
					LastErrorClass:  "no_progress",
					ReconnectReason: "no_progress",
				})
				cancel()
				done <- err
				return
			}
		}
	}()
	return done
}

func signalMediaProgress(ch chan MediaStats, stats MediaStats) {
	select {
	case ch <- stats:
	default:
		select {
		case <-ch:
		default:
		}
		select {
		case ch <- stats:
		default:
		}
	}
}

func mediaStatsProgressMarker(stats MediaStats) int64 {
	switch {
	case stats.PacketsTotal > 0:
		return stats.PacketsTotal
	case stats.VideoPackets+stats.AudioPackets > 0:
		return stats.VideoPackets + stats.AudioPackets
	case stats.InputBytes > 0:
		return stats.InputBytes
	case stats.OutputBytes > 0:
		return stats.OutputBytes
	case stats.OutputTimeMs > 0:
		return stats.OutputTimeMs
	case stats.VideoFrames > 0:
		return stats.VideoFrames
	default:
		return 0
	}
}

func resetTimer(timer *time.Timer, duration time.Duration) {
	if !timer.Stop() {
		select {
		case <-timer.C:
		default:
		}
	}
	timer.Reset(duration)
}

func (m *MediaManager) finish(cameraID string, sessionID string, err error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	if session.SessionID != sessionID {
		return
	}
	session.Running = false
	session.StoppedAt = nowUTC()
	session.cancel = nil
	session.NextRetry = ""
	session.Stats.Connected = false
	if err != nil {
		session.LastError = err.Error()
		session.Stats.LastError = err.Error()
		m.agent.logs.Printf("media stopped camera=%s error=%s", cameraID, err)
	} else {
		m.agent.logs.Printf("media stopped camera=%s", cameraID)
	}
}

func (m *MediaManager) updateStats(cameraID string, sessionID string, stats MediaStats) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	if session.SessionID != sessionID {
		return
	}
	session.Stats = stats
	if stats.LastError != "" {
		session.LastError = stats.LastError
	}
}

func (m *MediaManager) markRetry(cameraID string, sessionID string, err error, wait time.Duration) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	if session.SessionID != sessionID {
		return
	}
	session.Restarts++
	session.LastError = err.Error()
	session.NextRetry = time.Now().Add(wait).UTC().Format(time.RFC3339)
	session.Stats.Connected = false
	session.Stats.LastError = err.Error()
	session.Stats.ReconnectCount = session.Restarts
	session.Stats.ReconnectReason = classifyMediaErrorText(err.Error())
}

func (m *MediaManager) setRetry(cameraID string, sessionID string, nextRetry string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	if session.SessionID != sessionID {
		return
	}
	session.NextRetry = nextRetry
	if nextRetry == "" {
		session.LastError = ""
		session.Stats.LastError = ""
	}
}

func mediaSessionID() string {
	return fmt.Sprintf("media-%d", time.Now().UnixNano())
}

func (m *MediaManager) runningLocked() int {
	n := 0
	for _, item := range m.items {
		if item.Running {
			n++
		}
	}
	return n
}

func validateRTSPReachable(rawURL string, timeout time.Duration) error {
	parsed, err := url.Parse(rawURL)
	if err != nil {
		return fmt.Errorf("invalid RTSP URL")
	}
	if parsed.Scheme != "rtsp" && parsed.Scheme != "rtsps" {
		return fmt.Errorf("camera source must be RTSP")
	}
	host := parsed.Host
	if host == "" {
		return fmt.Errorf("RTSP URL has no host")
	}
	if !strings.Contains(host, ":") {
		if parsed.Scheme == "rtsps" {
			host += ":322"
		} else {
			host += ":554"
		}
	}
	conn, err := net.DialTimeout("tcp", host, timeout)
	if err != nil {
		return fmt.Errorf("RTSP host is not reachable: %w", err)
	}
	_ = conn.Close()
	return nil
}
