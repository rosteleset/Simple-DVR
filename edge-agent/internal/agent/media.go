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

func (m *MediaManager) Start(camera CameraConfig, publishURL string) error {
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

	go m.run(ctx, sessionID, runner, camera, publishURL)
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

func (m *MediaManager) run(ctx context.Context, sessionID string, runner MediaRunner, camera CameraConfig, publishURL string) {
	backoff := 1 * time.Second
	for {
		m.setRetry(camera.ID, sessionID, "")
		err := runner.Run(ctx, MediaRunRequest{
			Camera:     camera,
			PublishURL: publishURL,
			Config:     m.agent.Config(),
			UpdateStats: func(stats MediaStats) {
				m.updateStats(camera.ID, sessionID, stats)
			},
		})
		if ctx.Err() != nil {
			m.finish(camera.ID, sessionID, nil)
			return
		}
		if err == nil {
			err = fmt.Errorf("media runner exited")
		}
		wait := backoff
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
