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
	Transport   string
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
	InputBytes        int64   `json:"inputBytes,omitempty"`
	InputBitrateKbps  float64 `json:"inputBitrateKbps,omitempty"`
	OutputBytes       int64   `json:"outputBytes,omitempty"`
	OutputBitrateKbps float64 `json:"outputBitrateKbps,omitempty"`
	OutputTimeMs      int64   `json:"outputTimeMs,omitempty"`
	VideoCodec        string  `json:"videoCodec,omitempty"`
	AudioCodec        string  `json:"audioCodec,omitempty"`
	VideoFrames       int64   `json:"videoFrames,omitempty"`
	PacketsTotal      int64   `json:"packetsTotal,omitempty"`
	VideoPackets      int64   `json:"videoPackets,omitempty"`
	AudioPackets      int64   `json:"audioPackets,omitempty"`
	LastPacketAt      string  `json:"lastPacketAt,omitempty"`
	LastKeyframeAt    string  `json:"lastKeyframeAt,omitempty"`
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

func timestampRewriteFPSForRequest(req MediaRunRequest) float64 {
	if normalizePublishTransport(req.Transport, req.PublishURL) == "srt" {
		return 0
	}
	return req.Camera.RTMPTimestampRewriteFPS
}

func wallclockTimestampsForRequest(req MediaRunRequest) bool {
	return normalizePublishTransport(req.Transport, req.PublishURL) == "srt" &&
		req.Camera.RTMPTimestampRewriteFPS > 0
}

func copyAudioForRequest(req MediaRunRequest) bool {
	if normalizePublishTransport(req.Transport, req.PublishURL) == "srt" {
		return false
	}
	return timestampRewriteFPSForRequest(req) <= 0
}
