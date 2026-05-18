package agent

import "testing"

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
