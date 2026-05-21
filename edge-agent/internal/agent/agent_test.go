package agent

import (
	"path/filepath"
	"testing"
	"time"
)

func TestCameraWantsONVIFCollector(t *testing.T) {
	base := CameraConfig{
		ID:      "cam1",
		Name:    "Camera 1",
		RTSPURL: "rtsp://example.test/stream",
		Enabled: true,
		ONVIF: ONVIFConfig{
			Enabled: true,
			Host:    "192.0.2.10",
			Port:    80,
			Path:    "/onvif/device_service",
		},
	}
	if !cameraWantsONVIFCollector(base) {
		t.Fatalf("enabled camera with configured ONVIF should start collector")
	}

	disabledCamera := base
	disabledCamera.Enabled = false
	if cameraWantsONVIFCollector(disabledCamera) {
		t.Fatalf("disabled camera should not start ONVIF collector")
	}

	disabledONVIF := base
	disabledONVIF.ONVIF.Enabled = false
	if cameraWantsONVIFCollector(disabledONVIF) {
		t.Fatalf("camera with disabled ONVIF should not start collector")
	}

	missingEndpoint := base
	missingEndpoint.ONVIF.Host = ""
	if cameraWantsONVIFCollector(missingEndpoint) {
		t.Fatalf("camera without ONVIF endpoint should not start collector")
	}
}

func TestUpsertCameraPatchPreservesExistingFields(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	initial := defaultConfig()
	initial.Cameras = []CameraConfig{
		{
			ID:                      "cam1",
			Name:                    "old name",
			RTSPURL:                 "rtsp://user:secret@example.test/stream",
			RTSPTransport:           "tcp",
			SnapshotURL:             "http://example.test/snapshot.jpg",
			Enabled:                 true,
			ForwardingEnabled:       true,
			RTMPTimestampRewriteFPS: 15,
			ONVIF: ONVIFConfig{
				Enabled:  true,
				Host:     "",
				Port:     2020,
				Path:     "/onvif/device_service",
				Username: "user",
				Password: "secret",
			},
		},
	}
	if err := saveConfig(configPath, initial); err != nil {
		t.Fatalf("saveConfig() error = %v", err)
	}

	app, err := New(configPath)
	if err != nil {
		t.Fatalf("New() error = %v", err)
	}

	id := "cam1"
	name := "new name"
	updated, err := app.UpsertCameraPatch(cameraConfigPatch{ID: &id, Name: &name})
	if err != nil {
		t.Fatalf("UpsertCameraPatch() error = %v", err)
	}
	if updated.Name != "new name" {
		t.Fatalf("name = %q", updated.Name)
	}
	if !updated.Enabled || !updated.ForwardingEnabled {
		t.Fatalf("booleans were not preserved: enabled=%v forwarding=%v", updated.Enabled, updated.ForwardingEnabled)
	}
	if updated.RTMPTimestampRewriteFPS != 15 {
		t.Fatalf("rewrite fps = %v", updated.RTMPTimestampRewriteFPS)
	}
	if !updated.ONVIF.Enabled || updated.ONVIF.Port != 2020 || updated.ONVIF.Username != "user" || updated.ONVIF.Password != "secret" {
		t.Fatalf("ONVIF config was not preserved: %#v", updated.ONVIF)
	}

	enabled := false
	updated, err = app.UpsertCameraPatch(cameraConfigPatch{ID: &id, Enabled: &enabled})
	if err != nil {
		t.Fatalf("UpsertCameraPatch(disable) error = %v", err)
	}
	if updated.Enabled {
		t.Fatalf("explicit enabled=false was not applied")
	}
	if !updated.ForwardingEnabled {
		t.Fatalf("forwardingEnabled should remain true")
	}
}

func TestMediaStartCreatesRetrySessionWhenRTSPIsTemporarilyUnavailable(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	cfg := defaultConfig()
	cfg.MediaRunner = MediaRunnerFFmpegProcess
	cfg.FFmpegPath = "/bin/false"
	cfg.MaxConcurrentMedia = 1
	if err := saveConfig(configPath, cfg); err != nil {
		t.Fatalf("saveConfig() error = %v", err)
	}

	app, err := New(configPath)
	if err != nil {
		t.Fatalf("New() error = %v", err)
	}

	camera := CameraConfig{
		ID:                "cam1",
		Name:              "Camera 1",
		RTSPURL:           "rtsp://127.0.0.1:1/stream",
		Enabled:           true,
		ForwardingEnabled: true,
	}
	err = app.media.Start(camera, "srt", "srt://dvr.example.com:10080?mode=caller&streamid=sesame%3Astream%3Dcam1")
	if err != nil {
		t.Fatalf("Start() should create a retrying session instead of failing RTSP preflight: %v", err)
	}
	defer app.media.Stop(camera.ID, "test_cleanup")

	deadline := time.Now().Add(2 * time.Second)
	for {
		sessions := app.media.Status()
		if len(sessions) == 1 && sessions[0].Running {
			return
		}
		if time.Now().After(deadline) {
			t.Fatalf("media session was not created: %#v", sessions)
		}
		time.Sleep(10 * time.Millisecond)
	}
}
