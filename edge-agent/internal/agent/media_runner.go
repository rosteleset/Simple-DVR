package agent

import (
	"context"
	"fmt"
)

const (
	MediaRunnerFFmpegProcess = "ffmpeg_process"
	MediaRunnerNativeFFmpeg  = "native_ffmpeg"
)

type MediaRunRequest struct {
	Camera      CameraConfig
	PublishURL  string
	Config      Config
	UpdateStats func(MediaStats)
}

type MediaRunner interface {
	Name() string
	Run(ctx context.Context, req MediaRunRequest) error
}

type MediaStats struct {
	Connected         bool    `json:"connected"`
	LastProgressAt    string  `json:"lastProgressAt,omitempty"`
	OutputBytes       int64   `json:"outputBytes,omitempty"`
	OutputBitrateKbps float64 `json:"outputBitrateKbps,omitempty"`
	OutputTimeMs      int64   `json:"outputTimeMs,omitempty"`
	VideoFrames       int64   `json:"videoFrames,omitempty"`
	Speed             float64 `json:"speed,omitempty"`
	LastMessage       string  `json:"lastMessage,omitempty"`
	LastError         string  `json:"lastError,omitempty"`
	LastErrorClass    string  `json:"lastErrorClass,omitempty"`
	ReconnectCount    int     `json:"reconnectCount,omitempty"`
	ReconnectReason   string  `json:"reconnectReason,omitempty"`
}

func normalizeMediaRunner(name string) string {
	if name == "" {
		return MediaRunnerFFmpegProcess
	}
	switch name {
	case MediaRunnerFFmpegProcess, MediaRunnerNativeFFmpeg:
		return name
	default:
		return name
	}
}

func unsupportedMediaRunner(name string) error {
	return fmt.Errorf("media runner %q is not available in this build", name)
}
