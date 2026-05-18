//go:build ffmpeg_native

package agent

import (
	"context"
	"fmt"
)

type NativeFFmpegRunner struct {
	agent *Agent
}

func NewNativeFFmpegRunner(agent *Agent) *NativeFFmpegRunner {
	return &NativeFFmpegRunner{agent: agent}
}

func (r *NativeFFmpegRunner) Name() string {
	return MediaRunnerNativeFFmpeg
}

func (r *NativeFFmpegRunner) Run(ctx context.Context, req MediaRunRequest) error {
	return fmt.Errorf("%s runner is compiled in but not implemented yet", r.Name())
}
