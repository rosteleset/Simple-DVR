package agent

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"
)

const Version = "0.1.0-dev"

type Agent struct {
	configPath string
	startedAt  time.Time
	logs       *RingLogger

	mu       sync.RWMutex
	config   Config
	sessions map[string]time.Time

	discoveryMu    sync.RWMutex
	onvifDiscovery ONVIFDiscoverySnapshot

	control   *ControlClient
	media     *MediaManager
	onvif     *ONVIFEventManager
	snapshots *SnapshotManager
	resources *ResourceMonitor
}

func New(configPath string) (*Agent, error) {
	cfg, err := loadConfig(configPath)
	if err != nil {
		return nil, err
	}
	logs := NewRingLogger(500)
	app := &Agent{
		configPath: configPath,
		startedAt:  time.Now(),
		logs:       logs,
		config:     cfg,
		sessions:   make(map[string]time.Time),
	}
	app.media = NewMediaManager(app)
	app.onvif = NewONVIFEventManager(app)
	app.snapshots = NewSnapshotManager(app)
	app.resources = NewResourceMonitor(configPath)
	app.control = NewControlClient(app)
	return app, nil
}

func (a *Agent) Run(ctx context.Context) error {
	a.logs.Printf("starting SesameDVR Edge Agent version=%s listen=%s", Version, a.Config().Listen)

	if err := a.onvif.LoadSpool(); err != nil {
		a.logs.Printf("ONVIF event spool load failed: %s", err)
	}
	go a.resources.Run(ctx, a)
	a.syncConfiguredONVIFCollectors("startup")
	go a.control.Run(ctx)

	server := &http.Server{
		Addr:              a.Config().Listen,
		Handler:           a.routes(),
		ReadHeaderTimeout: 5 * time.Second,
	}
	errCh := make(chan error, 1)
	go func() {
		if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	select {
	case <-ctx.Done():
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		a.media.StopAll("agent_shutdown")
		a.onvif.StopAll("agent_shutdown")
		_ = server.Shutdown(shutdownCtx)
		return ctx.Err()
	case err := <-errCh:
		if err != nil {
			return err
		}
		return nil
	}
}

func (a *Agent) Config() Config {
	a.mu.RLock()
	defer a.mu.RUnlock()
	return a.config
}

func (a *Agent) SaveConfig(mutator func(*Config) error) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	next := a.config
	if err := mutator(&next); err != nil {
		return err
	}
	normalizeConfig(&next)
	if err := saveConfig(a.configPath, next); err != nil {
		return err
	}
	a.config = next
	return nil
}

func (a *Agent) FindCamera(id string) (CameraConfig, bool) {
	cfg := a.Config()
	for _, camera := range cfg.Cameras {
		if camera.ID == id {
			return camera, true
		}
	}
	return CameraConfig{}, false
}

func (a *Agent) UpsertCamera(camera CameraConfig) error {
	err := a.SaveConfig(func(cfg *Config) error {
		if camera.ID == "" {
			camera.ID = stableCameraID(camera.Name, camera.RTSPURL)
		}
		if camera.Name == "" {
			camera.Name = camera.ID
		}
		for i := range cfg.Cameras {
			if cfg.Cameras[i].ID == camera.ID {
				if camera.RTSPURL == "" {
					camera.RTSPURL = cfg.Cameras[i].RTSPURL
				}
				if camera.SnapshotURL == "" {
					camera.SnapshotURL = cfg.Cameras[i].SnapshotURL
				}
				if camera.RTSPTransport == "" {
					camera.RTSPTransport = cfg.Cameras[i].RTSPTransport
				}
				if camera.ONVIF.Password == "" {
					camera.ONVIF.Password = cfg.Cameras[i].ONVIF.Password
				}
				if camera.RTSPURL == "" {
					return fmt.Errorf("rtspUrl is required")
				}
				cfg.Cameras[i] = camera
				return nil
			}
		}
		if camera.RTSPURL == "" {
			return fmt.Errorf("rtspUrl is required")
		}
		cfg.Cameras = append(cfg.Cameras, camera)
		return nil
	})
	if err != nil {
		return err
	}
	if updated, ok := a.FindCamera(camera.ID); ok {
		a.syncCameraONVIFCollector(updated, "camera_config_changed")
	}
	a.sendCameraSnapshot()
	return nil
}

func (a *Agent) UpsertCameraPatch(patch cameraConfigPatch) (CameraConfig, error) {
	var updated CameraConfig
	err := a.SaveConfig(func(cfg *Config) error {
		cameraID := cameraConfigPatchID(patch)
		for i := range cfg.Cameras {
			if cfg.Cameras[i].ID != cameraID {
				continue
			}
			camera := cfg.Cameras[i]
			applyCameraConfigPatch(&camera, patch)
			if camera.RTSPURL == "" {
				return fmt.Errorf("rtspUrl is required")
			}
			cfg.Cameras[i] = camera
			updated = camera
			return nil
		}

		camera := CameraConfig{}
		applyCameraConfigPatch(&camera, patch)
		if camera.ID == "" {
			camera.ID = stableCameraID(camera.Name, camera.RTSPURL)
		}
		if camera.Name == "" {
			camera.Name = camera.ID
		}
		if camera.RTSPURL == "" {
			return fmt.Errorf("rtspUrl is required")
		}
		cfg.Cameras = append(cfg.Cameras, camera)
		updated = camera
		return nil
	})
	if err != nil {
		return CameraConfig{}, err
	}
	a.syncCameraONVIFCollector(updated, "camera_config_changed")
	a.sendCameraSnapshot()
	return updated, nil
}

func applyCameraConfigPatch(camera *CameraConfig, patch cameraConfigPatch) {
	if value := cameraConfigPatchID(patch); value != "" {
		camera.ID = value
	}
	if patch.Name != nil {
		camera.Name = *patch.Name
	}
	if patch.RTSPURL != nil {
		camera.RTSPURL = *patch.RTSPURL
	}
	if patch.RTSPTransport != nil {
		camera.RTSPTransport = *patch.RTSPTransport
	}
	if patch.SnapshotURL != nil {
		camera.SnapshotURL = *patch.SnapshotURL
	}
	if patch.Enabled != nil {
		camera.Enabled = *patch.Enabled
	}
	if patch.ForwardingEnabled != nil {
		camera.ForwardingEnabled = *patch.ForwardingEnabled
	}
	if patch.RTMPTimestampRewriteFPS != nil {
		camera.RTMPTimestampRewriteFPS = *patch.RTMPTimestampRewriteFPS
	}
	if patch.ONVIF != nil {
		applyONVIFConfigPatch(&camera.ONVIF, *patch.ONVIF)
	}
}

func applyONVIFConfigPatch(onvif *ONVIFConfig, patch onvifConfigPatch) {
	if patch.Enabled != nil {
		onvif.Enabled = *patch.Enabled
	}
	if patch.Host != nil {
		onvif.Host = *patch.Host
	}
	if patch.Port != nil {
		onvif.Port = *patch.Port
	}
	if patch.Path != nil {
		onvif.Path = *patch.Path
	}
	if patch.Username != nil {
		onvif.Username = *patch.Username
	}
	if patch.Password != nil {
		onvif.Password = *patch.Password
	}
}

func (a *Agent) DeleteCamera(id string) error {
	a.media.Stop(id, "camera_deleted")
	a.onvif.Stop(id, "camera_deleted")
	err := a.SaveConfig(func(cfg *Config) error {
		out := cfg.Cameras[:0]
		found := false
		for _, camera := range cfg.Cameras {
			if camera.ID == id {
				found = true
				continue
			}
			out = append(out, camera)
		}
		if !found {
			return fmt.Errorf("camera not found")
		}
		cfg.Cameras = out
		return nil
	})
	if err != nil {
		return err
	}
	a.sendCameraSnapshot()
	return nil
}

func (a *Agent) sendCameraSnapshot() {
	if a.control == nil {
		return
	}
	if err := a.control.SendCameraSnapshot(); err != nil && err.Error() != "control_not_connected" {
		a.logs.Printf("camera snapshot send failed: %s", err)
	}
}

func (a *Agent) StateDir() string {
	configDir := filepath.Dir(a.configPath)
	configBase := filepath.Base(configDir)
	if strings.HasPrefix(filepath.Clean(a.configPath), "/etc/") && configBase != "." && configBase != "/" {
		return filepath.Join("/var/lib", configBase)
	}
	return filepath.Join(configDir, ".sesame-dvr-edge-agent-state")
}

func (a *Agent) ONVIFSpoolPath() string {
	return filepath.Join(a.StateDir(), "onvif-event-spool.json")
}

func (a *Agent) syncConfiguredONVIFCollectors(reason string) {
	for _, camera := range a.Config().Cameras {
		a.syncCameraONVIFCollector(camera, reason)
	}
}

func (a *Agent) syncCameraONVIFCollector(camera CameraConfig, reason string) {
	if cameraWantsONVIFCollector(camera) {
		if err := a.onvif.Start(camera); err != nil {
			a.logs.Printf("ONVIF auto-start skipped camera=%s reason=%s error=%s", camera.ID, reason, err)
		}
		return
	}
	a.onvif.Stop(camera.ID, reason)
}

func cameraWantsONVIFCollector(camera CameraConfig) bool {
	return camera.Enabled && camera.ONVIF.Enabled && onvifDeviceURL(camera.ONVIF) != ""
}

func (a *Agent) StatusSnapshot(redact bool) map[string]any {
	var mem runtime.MemStats
	runtime.ReadMemStats(&mem)
	cfg := a.Config()

	var config any = cfg
	if redact {
		config = cfg.Public()
	}

	return map[string]any{
		"version":         Version,
		"startedAt":       a.startedAt.UTC().Format(time.RFC3339),
		"uptimeSec":       int64(time.Since(a.startedAt).Seconds()),
		"config":          config,
		"control":         a.control.Status(),
		"media":           a.media.Status(),
		"onvif":           a.onvif.Status(),
		"onvifEventSpool": a.onvif.SpoolStatus(),
		"onvifDiscovery":  a.ONVIFDiscovery(),
		"resources":       a.resources.Snapshot(),
		"memory":          map[string]uint64{"alloc": mem.Alloc, "sys": mem.Sys, "heapAlloc": mem.HeapAlloc},
		"goroutines":      runtime.NumGoroutine(),
		"now":             nowUTC(),
		"setupNeeded":     cfg.AdminPasswordHash == "",
		"authenticated":   false,
	}
}

func (a *Agent) UpdateONVIFDiscovery(candidates []ONVIFCandidate, timeout time.Duration, scanErr error) ONVIFDiscoverySnapshot {
	snapshot := ONVIFDiscoverySnapshot{
		LastScanAt:     nowUTC(),
		TimeoutSeconds: int(timeout.Seconds()),
		Candidates:     cloneONVIFCandidates(candidates),
	}
	if scanErr != nil {
		snapshot.Error = scanErr.Error()
	}

	a.discoveryMu.Lock()
	a.onvifDiscovery = snapshot
	a.discoveryMu.Unlock()

	a.sendONVIFDiscovery(snapshot)
	return snapshot
}

func (a *Agent) ONVIFDiscovery() ONVIFDiscoverySnapshot {
	a.discoveryMu.RLock()
	defer a.discoveryMu.RUnlock()
	snapshot := a.onvifDiscovery
	snapshot.Candidates = cloneONVIFCandidates(snapshot.Candidates)
	return snapshot
}

func (a *Agent) sendONVIFDiscovery(snapshot ONVIFDiscoverySnapshot) {
	if a.control == nil {
		return
	}
	if err := a.control.SendONVIFDiscovery(snapshot); err != nil && err.Error() != "control_not_connected" {
		a.logs.Printf("ONVIF discovery send failed: %s", err)
	}
}

func cloneONVIFCandidates(in []ONVIFCandidate) []ONVIFCandidate {
	if len(in) == 0 {
		return nil
	}
	out := make([]ONVIFCandidate, len(in))
	for i, candidate := range in {
		out[i] = candidate
		out[i].XAddrs = append([]string(nil), candidate.XAddrs...)
		out[i].Types = append([]string(nil), candidate.Types...)
		out[i].Scopes = append([]string(nil), candidate.Scopes...)
	}
	return out
}

func (a *Agent) issueSession() (string, error) {
	token, err := randomToken(32)
	if err != nil {
		return "", err
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.sessions[token] = time.Now().Add(24 * time.Hour)
	return token, nil
}

func (a *Agent) verifySession(token string) bool {
	if token == "" {
		return false
	}
	now := time.Now()
	a.mu.Lock()
	defer a.mu.Unlock()
	expires, ok := a.sessions[token]
	if !ok {
		return false
	}
	if now.After(expires) {
		delete(a.sessions, token)
		return false
	}
	a.sessions[token] = now.Add(24 * time.Hour)
	return true
}

func (a *Agent) clearSession(token string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	delete(a.sessions, token)
}
