//go:build ffmpeg_native

package agent

func newMediaRunner(name string, agent *Agent) (MediaRunner, error) {
	switch normalizeMediaRunner(name) {
	case MediaRunnerFFmpegProcess:
		return NewFFmpegProcessRunner(agent), nil
	case MediaRunnerNativeFFmpeg:
		return NewNativeFFmpegRunner(agent), nil
	default:
		return nil, unsupportedMediaRunner(name)
	}
}
