package agent

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os/exec"
	"strings"
	"sync"
	"time"
)

const (
	defaultSnapshotTimeout = 1500 * time.Millisecond
	defaultSnapshotCache   = 1 * time.Second
	maxSnapshotBytes       = 3 * 1024 * 1024
)

type SnapshotOptions struct {
	Fresh   bool
	Timeout time.Duration
}

type SnapshotResult struct {
	CameraID    string `json:"cameraId"`
	ContentType string `json:"contentType"`
	Source      string `json:"source"`
	CapturedAt  string `json:"capturedAt"`
	CacheHit    bool   `json:"cacheHit"`
	AgeMs       int64  `json:"ageMs"`
	Data        []byte `json:"-"`
}

type snapshotCacheEntry struct {
	result     SnapshotResult
	capturedAt time.Time
	expiresAt  time.Time
}

type snapshotInflight struct {
	done   chan struct{}
	result SnapshotResult
	err    error
}

type SnapshotManager struct {
	agent *Agent

	mu       sync.Mutex
	cache    map[string]snapshotCacheEntry
	inflight map[string]*snapshotInflight
}

func NewSnapshotManager(agent *Agent) *SnapshotManager {
	return &SnapshotManager{
		agent:    agent,
		cache:    make(map[string]snapshotCacheEntry),
		inflight: make(map[string]*snapshotInflight),
	}
}

func (m *SnapshotManager) Get(ctx context.Context, camera CameraConfig, opts SnapshotOptions) (SnapshotResult, error) {
	if opts.Timeout <= 0 {
		opts.Timeout = defaultSnapshotTimeout
	}
	if _, ok := ctx.Deadline(); !ok {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, opts.Timeout)
		defer cancel()
	}
	if !opts.Fresh {
		if result, ok := m.cached(camera.ID); ok {
			return result, nil
		}
	}

	m.mu.Lock()
	if !opts.Fresh {
		if result, ok := m.cachedLocked(camera.ID, time.Now()); ok {
			m.mu.Unlock()
			return result, nil
		}
	}
	if inflight := m.inflight[camera.ID]; inflight != nil {
		done := inflight.done
		m.mu.Unlock()
		select {
		case <-done:
			return cloneSnapshotResult(inflight.result), inflight.err
		case <-ctx.Done():
			return SnapshotResult{}, ctx.Err()
		}
	}

	inflight := &snapshotInflight{done: make(chan struct{})}
	m.inflight[camera.ID] = inflight
	m.mu.Unlock()

	result, err := m.fetch(ctx, camera)
	if err == nil {
		now := time.Now()
		result.CameraID = camera.ID
		result.CapturedAt = now.UTC().Format(time.RFC3339Nano)
		result.CacheHit = false
		result.AgeMs = 0
		if result.ContentType == "" {
			result.ContentType = "image/jpeg"
		}
		m.store(camera.ID, result, now)
	}

	m.mu.Lock()
	inflight.result = cloneSnapshotResult(result)
	inflight.err = err
	delete(m.inflight, camera.ID)
	close(inflight.done)
	m.mu.Unlock()

	return result, err
}

func (m *SnapshotManager) cached(cameraID string) (SnapshotResult, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.cachedLocked(cameraID, time.Now())
}

func (m *SnapshotManager) cachedLocked(cameraID string, now time.Time) (SnapshotResult, bool) {
	entry, ok := m.cache[cameraID]
	if !ok || now.After(entry.expiresAt) {
		if ok {
			delete(m.cache, cameraID)
		}
		return SnapshotResult{}, false
	}
	result := cloneSnapshotResult(entry.result)
	result.CacheHit = true
	result.AgeMs = now.Sub(entry.capturedAt).Milliseconds()
	return result, true
}

func (m *SnapshotManager) store(cameraID string, result SnapshotResult, now time.Time) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.cache[cameraID] = snapshotCacheEntry{
		result:     cloneSnapshotResult(result),
		capturedAt: now,
		expiresAt:  now.Add(defaultSnapshotCache),
	}
}

func (m *SnapshotManager) fetch(ctx context.Context, camera CameraConfig) (SnapshotResult, error) {
	var lastErr error
	if rawURL := strings.TrimSpace(camera.SnapshotURL); rawURL != "" {
		result, err := fetchHTTPSnapshot(ctx, rawURL, camera, "manual_url")
		if err == nil {
			return result, nil
		}
		lastErr = err
		m.agent.logs.Printf("snapshot camera=%s source=manual_url failed: %s", camera.ID, err)
	}

	if camera.ONVIF.Enabled || camera.ONVIF.Host != "" {
		uri, err := GetONVIFSnapshotURI(ctx, camera)
		if err == nil {
			result, err := fetchHTTPSnapshot(ctx, uri.URI, camera, "onvif_snapshot_uri")
			if err == nil {
				return result, nil
			}
			lastErr = err
			m.agent.logs.Printf("snapshot camera=%s source=onvif_snapshot_uri failed: %s", camera.ID, err)
		} else {
			lastErr = err
			m.agent.logs.Printf("snapshot camera=%s source=onvif failed: %s", camera.ID, err)
		}
	}

	if strings.TrimSpace(camera.RTSPURL) != "" {
		result, err := m.fetchRTSPSnapshot(ctx, camera)
		if err == nil {
			return result, nil
		}
		lastErr = err
		m.agent.logs.Printf("snapshot camera=%s source=rtsp_ffmpeg failed: %s", camera.ID, err)
	}

	if lastErr != nil {
		return SnapshotResult{}, lastErr
	}
	return SnapshotResult{}, fmt.Errorf("snapshot source is not configured")
}

func fetchHTTPSnapshot(ctx context.Context, rawURL string, camera CameraConfig, source string) (SnapshotResult, error) {
	parsed, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil {
		return SnapshotResult{}, err
	}
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return SnapshotResult{}, fmt.Errorf("snapshot URL must use http or https")
	}
	client := &http.Client{
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if len(via) >= 3 {
				return errors.New("too many redirects")
			}
			if req.URL.Scheme != "http" && req.URL.Scheme != "https" {
				return http.ErrUseLastResponse
			}
			return nil
		},
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, parsed.String(), nil)
	if err != nil {
		return SnapshotResult{}, err
	}
	req.Header.Set("User-Agent", "sesame-dvr-edge-agent")
	if parsed.User == nil && camera.ONVIF.Username != "" {
		req.SetBasicAuth(camera.ONVIF.Username, camera.ONVIF.Password)
	}
	resp, err := client.Do(req)
	if err != nil {
		return SnapshotResult{}, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return SnapshotResult{}, fmt.Errorf("snapshot HTTP %d", resp.StatusCode)
	}
	data, err := readLimited(resp.Body, maxSnapshotBytes)
	if err != nil {
		return SnapshotResult{}, err
	}
	contentType := resp.Header.Get("Content-Type")
	if contentType == "" {
		contentType = http.DetectContentType(data)
	}
	contentType = strings.ToLower(strings.TrimSpace(strings.Split(contentType, ";")[0]))
	if !strings.HasPrefix(contentType, "image/") {
		return SnapshotResult{}, fmt.Errorf("snapshot response is not an image: %s", contentType)
	}
	return SnapshotResult{ContentType: contentType, Source: source, Data: data}, nil
}

func (m *SnapshotManager) fetchRTSPSnapshot(ctx context.Context, camera CameraConfig) (SnapshotResult, error) {
	cfg := m.agent.Config()
	ffmpegPath := strings.TrimSpace(cfg.SnapshotFFmpegPath)
	if ffmpegPath == "" {
		ffmpegPath = strings.TrimSpace(cfg.FFmpegPath)
	}
	if ffmpegPath == "" {
		ffmpegPath = "ffmpeg"
	}
	rtspTransport := normalizeRTSPTransport(camera.RTSPTransport)
	args := []string{
		"-hide_banner",
		"-loglevel", "error",
		"-nostdin",
		"-rtsp_transport", rtspTransport,
		"-timeout", "1500000",
		"-i", camera.RTSPURL,
		"-frames:v", "1",
		"-an",
		"-f", "image2pipe",
		"-vcodec", "mjpeg",
		"pipe:1",
	}
	cmd := exec.CommandContext(ctx, ffmpegPath, args...)
	var stdout cappedBuffer
	var stderr cappedBuffer
	stdout.max = maxSnapshotBytes
	stderr.max = 64 * 1024
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		if ctx.Err() != nil {
			return SnapshotResult{}, ctx.Err()
		}
		detail := strings.TrimSpace(stderr.String())
		if detail != "" {
			return SnapshotResult{}, fmt.Errorf("ffmpeg snapshot failed: %s: %w", detail, err)
		}
		return SnapshotResult{}, fmt.Errorf("ffmpeg snapshot failed: %w", err)
	}
	data := stdout.Bytes()
	if len(data) == 0 {
		return SnapshotResult{}, fmt.Errorf("ffmpeg snapshot returned no image")
	}
	return SnapshotResult{ContentType: "image/jpeg", Source: "rtsp_ffmpeg", Data: data}, nil
}

func (result SnapshotResult) PublicMap(includeData bool) map[string]any {
	out := map[string]any{
		"cameraId":    result.CameraID,
		"contentType": result.ContentType,
		"source":      result.Source,
		"capturedAt":  result.CapturedAt,
		"cacheHit":    result.CacheHit,
		"ageMs":       result.AgeMs,
		"bytes":       len(result.Data),
	}
	if includeData {
		out["dataBase64"] = base64.StdEncoding.EncodeToString(result.Data)
	}
	return out
}

func cloneSnapshotResult(result SnapshotResult) SnapshotResult {
	if result.Data != nil {
		result.Data = append([]byte(nil), result.Data...)
	}
	return result
}

func readLimited(reader io.Reader, max int) ([]byte, error) {
	data, err := io.ReadAll(io.LimitReader(reader, int64(max)+1))
	if err != nil {
		return nil, err
	}
	if len(data) > max {
		return nil, fmt.Errorf("snapshot exceeds %d bytes", max)
	}
	if len(data) == 0 {
		return nil, fmt.Errorf("snapshot response is empty")
	}
	return data, nil
}

type cappedBuffer struct {
	buf bytes.Buffer
	max int
}

func (b *cappedBuffer) Write(p []byte) (int, error) {
	if b.max <= 0 || b.buf.Len()+len(p) <= b.max {
		return b.buf.Write(p)
	}
	remaining := b.max - b.buf.Len()
	if remaining > 0 {
		_, _ = b.buf.Write(p[:remaining])
		return remaining, fmt.Errorf("snapshot exceeds %d bytes", b.max)
	}
	return 0, fmt.Errorf("snapshot exceeds %d bytes", b.max)
}

func (b *cappedBuffer) Bytes() []byte {
	return b.buf.Bytes()
}

func (b *cappedBuffer) String() string {
	return b.buf.String()
}
