package agent

import (
	"bufio"
	"context"
	"fmt"
	"os/exec"
	"strconv"
	"strings"
	"sync"
)

type FFmpegProcessRunner struct {
	agent *Agent
}

func NewFFmpegProcessRunner(agent *Agent) *FFmpegProcessRunner {
	return &FFmpegProcessRunner{agent: agent}
}

func (r *FFmpegProcessRunner) Name() string {
	return MediaRunnerFFmpegProcess
}

func (r *FFmpegProcessRunner) Run(ctx context.Context, req MediaRunRequest) error {
	camera := req.Camera
	args := ffmpegProcessArgs(req)
	r.agent.logs.Printf(
		"starting media runner=%s camera=%s publish=%s",
		r.Name(),
		camera.ID,
		redactURL(req.PublishURL),
	)
	cmd := exec.CommandContext(ctx, req.Config.FFmpegPath, args...)
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	stderr, err := cmd.StderrPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	stderrTail := newLineTail(20)
	req.emitStats(MediaStats{
		Connected:      true,
		LastProgressAt: nowUTC(),
		LastMessage:    "process_started",
	})

	go func() {
		scanner := bufio.NewScanner(stderr)
		for scanner.Scan() {
			line := strings.TrimSpace(scanner.Text())
			if line != "" {
				stderrTail.Add(line)
				r.agent.logs.Printf("ffmpeg camera=%s %s", camera.ID, line)
			}
		}
	}()
	go r.readProgress(camera.ID, stdoutScanner(stdout), req)

	err = cmd.Wait()
	if ctx.Err() != nil {
		return ctx.Err()
	}
	if err != nil {
		stderrText := stderrTail.String()
		class := classifyFFmpegFailure(err, stderrText)
		message := class
		if stderrText != "" {
			message = class + ": " + lastNonEmptyLine(stderrText)
		}
		req.emitStats(MediaStats{
			Connected:      false,
			LastProgressAt: nowUTC(),
			LastMessage:    "process_exited",
			LastError:      message,
			LastErrorClass: class,
		})
		return fmt.Errorf("%s: %w", message, err)
	}
	return nil
}

func ffmpegProcessArgs(req MediaRunRequest) []string {
	camera := req.Camera
	rtspTransport := normalizeRTSPTransport(camera.RTSPTransport)
	args := []string{
		"-hide_banner",
		"-loglevel", "warning",
		"-nostats",
		"-progress", "pipe:1",
		"-rtsp_transport", rtspTransport,
		"-timeout", "5000000",
		"-fflags", "+genpts+igndts+discardcorrupt",
		"-analyzeduration", "5000000",
		"-probesize", "5000000",
	}
	if rtspTransport == "udp" {
		args = append(args,
			"-buffer_size", "2097152",
			"-reorder_queue_size", "1024",
		)
	}
	if wallclockTimestampsForRequest(req) {
		args = append(args,
			"-use_wallclock_as_timestamps", "1",
		)
	}
	args = append(args,
		"-i", camera.RTSPURL,
		"-map", "0:v:0?",
	)
	if transcodeAudioForSRT(req) {
		args = append(args,
			"-map", "0:a:0?",
			"-c:v", "copy",
			"-c:a", "aac",
			"-b:a", "32k",
			"-af:a:0", "aresample=async=1:first_pts=0",
		)
	} else if fps := timestampRewriteFPSForRequest(req); fps > 0 {
		filter := fmt.Sprintf(
			"setts=pts=N/(%g*TB):dts=N/(%g*TB):duration=1/(%g*TB)",
			fps,
			fps,
			fps,
		)
		args = append(args,
			"-an",
			"-c", "copy",
			"-bsf:v", filter,
		)
	} else if !copyAudioForRequest(req) {
		args = append(args,
			"-an",
			"-c", "copy",
		)
	} else {
		args = append(args,
			"-map", "0:a:0?",
			"-c", "copy",
		)
	}
	args = append(args,
		"-avoid_negative_ts", "make_zero",
		"-max_interleave_delta", "0",
		"-muxdelay", "0",
		"-muxpreload", "0",
		"-f", publishMuxer(req),
		req.PublishURL,
	)
	return args
}

func transcodeAudioForSRT(req MediaRunRequest) bool {
	return normalizePublishTransport(req.Transport, req.PublishURL) == "srt" && copyAudioForRequest(req)
}

func publishMuxer(req MediaRunRequest) string {
	transport := normalizePublishTransport(req.Transport, req.PublishURL)
	if transport == "srt" || strings.HasPrefix(strings.ToLower(req.PublishURL), "srt://") {
		return "mpegts"
	}
	return "flv"
}

func (r *FFmpegProcessRunner) readProgress(cameraID string, scanner *bufio.Scanner, req MediaRunRequest) {
	fields := map[string]string{}
	stats := MediaStats{Connected: true, LastProgressAt: nowUTC()}
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		if key != "progress" {
			fields[key] = value
			continue
		}
		stats.Connected = value != "end"
		stats.LastProgressAt = nowUTC()
		stats.LastMessage = "progress=" + value
		stats.OutputBytes = parseInt64(fields["total_size"])
		stats.OutputBitrateKbps = parseBitrateKbps(fields["bitrate"])
		stats.OutputTimeMs = parseInt64(fields["out_time_ms"])
		stats.VideoFrames = parseInt64(fields["frame"])
		stats.Speed = parseSpeed(fields["speed"])
		req.emitStats(stats)
		fields = map[string]string{}
	}
	if err := scanner.Err(); err != nil {
		r.agent.logs.Printf("ffmpeg progress camera=%s error=%s", cameraID, err)
	}
}

func stdoutScanner(reader interface{ Read([]byte) (int, error) }) *bufio.Scanner {
	scanner := bufio.NewScanner(reader)
	scanner.Buffer(make([]byte, 1024), 1024*1024)
	return scanner
}

func (req MediaRunRequest) emitStats(stats MediaStats) {
	if req.UpdateStats != nil {
		req.UpdateStats(stats)
	}
}

func parseInt64(raw string) int64 {
	raw = strings.TrimSpace(raw)
	if raw == "" || raw == "N/A" {
		return 0
	}
	value, _ := strconv.ParseInt(raw, 10, 64)
	return value
}

func parseBitrateKbps(raw string) float64 {
	raw = strings.TrimSpace(raw)
	raw = strings.TrimSuffix(raw, "kbits/s")
	raw = strings.TrimSpace(raw)
	if raw == "" || raw == "N/A" {
		return 0
	}
	value, _ := strconv.ParseFloat(raw, 64)
	return value
}

func parseSpeed(raw string) float64 {
	raw = strings.TrimSpace(raw)
	raw = strings.TrimSuffix(raw, "x")
	if raw == "" || raw == "N/A" {
		return 0
	}
	value, _ := strconv.ParseFloat(raw, 64)
	return value
}

type lineTail struct {
	mu    sync.Mutex
	limit int
	lines []string
}

func newLineTail(limit int) *lineTail {
	return &lineTail{limit: limit}
}

func (t *lineTail) Add(line string) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.lines = append(t.lines, line)
	if len(t.lines) > t.limit {
		t.lines = t.lines[len(t.lines)-t.limit:]
	}
}

func (t *lineTail) String() string {
	t.mu.Lock()
	defer t.mu.Unlock()
	return strings.Join(t.lines, "\n")
}

func classifyFFmpegFailure(err error, stderrText string) string {
	text := strings.ToLower(stderrText + "\n" + err.Error())
	return classifyMediaErrorText(text)
}

func classifyMediaErrorText(text string) string {
	normalized := strings.ToLower(text)
	switch {
	case strings.Contains(normalized, "no progress"):
		return "no_progress"
	case strings.Contains(normalized, "401 unauthorized") ||
		strings.Contains(normalized, "unauthorized") ||
		strings.Contains(normalized, "authorization failed") ||
		strings.Contains(normalized, "authentication"):
		return "auth_failure"
	case strings.Contains(normalized, "timed out") ||
		strings.Contains(normalized, "timeout") ||
		strings.Contains(normalized, "i/o timeout"):
		return "timeout"
	case strings.Contains(normalized, "end of file") ||
		strings.Contains(normalized, "eof") ||
		strings.Contains(normalized, "connection reset") ||
		strings.Contains(normalized, "connection refused") ||
		strings.Contains(normalized, "broken pipe"):
		return "connection_closed"
	case strings.Contains(normalized, "codec") && strings.Contains(normalized, "not supported"):
		return "codec_unsupported"
	case strings.Contains(normalized, "could not write header") ||
		strings.Contains(normalized, "muxer") ||
		strings.Contains(normalized, "invalid argument"):
		return "muxer_error"
	case strings.Contains(normalized, "invalid data") ||
		strings.Contains(normalized, "could not find codec parameters"):
		return "invalid_stream"
	case strings.Contains(normalized, "no route to host") ||
		strings.Contains(normalized, "network is unreachable"):
		return "network_unreachable"
	default:
		return "process_exit"
	}
}

func lastNonEmptyLine(text string) string {
	lines := strings.Split(text, "\n")
	for i := len(lines) - 1; i >= 0; i-- {
		line := strings.TrimSpace(lines[i])
		if line != "" {
			return line
		}
	}
	return ""
}
