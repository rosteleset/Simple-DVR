package agent

import (
	"strings"
	"testing"
)

func TestClassifyMediaErrorText(t *testing.T) {
	cases := map[string]string{
		"rtsp://camera: Server returned 401 Unauthorized": "auth_failure",
		"Connection timed out while opening input":        "timeout",
		"media no progress for 30s":                       "no_progress",
		"rtsp read: End of file":                          "connection_closed",
		"codec not supported in flv":                      "codec_unsupported",
		"Could not write header for output file":          "muxer_error",
		"Could not find codec parameters":                 "invalid_stream",
		"No route to host":                                "network_unreachable",
		"exit status 1":                                   "process_exit",
	}
	for input, want := range cases {
		if got := classifyMediaErrorText(input); got != want {
			t.Fatalf("classifyMediaErrorText(%q) = %q, want %q", input, got, want)
		}
	}
}

func TestFFmpegProcessArgsNormalizeRTSPTimestampsForRTMP(t *testing.T) {
	args := ffmpegProcessArgs(MediaRunRequest{
		Config: Config{FFmpegPath: "ffmpeg"},
		Camera: CameraConfig{
			ID:      "cam-a",
			RTSPURL: "rtsp://user:pass@camera.local/stream1",
		},
		PublishURL: "rtmp://dvr.example.com/push/cam-a?token=secret",
	})

	assertArgAbsent(t, args, "-use_wallclock_as_timestamps")
	assertArgPair(t, args, "-rtsp_transport", "tcp")
	assertArgPair(t, args, "-fflags", "+genpts+igndts+discardcorrupt")
	assertArgPair(t, args, "-avoid_negative_ts", "make_zero")
	assertArgPair(t, args, "-max_interleave_delta", "0")
	assertArgPair(t, args, "-muxdelay", "0")
	assertArgPair(t, args, "-muxpreload", "0")
	assertArgPair(t, args, "-c", "copy")
}

func TestFFmpegProcessArgsCanRewriteBrokenRTMPTimestamps(t *testing.T) {
	args := ffmpegProcessArgs(MediaRunRequest{
		Config: Config{FFmpegPath: "ffmpeg"},
		Camera: CameraConfig{
			ID:                      "cam-a",
			RTSPURL:                 "rtsp://camera.local/stream1",
			RTMPTimestampRewriteFPS: 15,
		},
		PublishURL: "rtmp://dvr.example.com/push/cam-a?token=secret",
	})

	assertArgPair(t, args, "-bsf:v", "setts=pts=N/(15*TB):dts=N/(15*TB):duration=1/(15*TB)")
	assertArgPresent(t, args, "-an")
	assertArgAbsent(t, args, "-use_wallclock_as_timestamps")
	assertArgAbsent(t, args, "0:a:0?")
	assertArgPair(t, args, "-c", "copy")
}

func TestFFmpegProcessArgsCanUseUDPRTSPTransport(t *testing.T) {
	args := ffmpegProcessArgs(MediaRunRequest{
		Config: Config{FFmpegPath: "ffmpeg"},
		Camera: CameraConfig{
			ID:            "cam-a",
			RTSPURL:       "rtsp://camera.local/stream1",
			RTSPTransport: "udp",
		},
		PublishURL: "rtmp://dvr.example.com/push/cam-a?token=secret",
	})

	assertArgPair(t, args, "-rtsp_transport", "udp")
	assertArgPair(t, args, "-buffer_size", "2097152")
	assertArgPair(t, args, "-reorder_queue_size", "1024")
}

func TestFFmpegProcessArgsUsesMpegTSForSRT(t *testing.T) {
	args := ffmpegProcessArgs(MediaRunRequest{
		Config: Config{FFmpegPath: "ffmpeg"},
		Camera: CameraConfig{
			ID:      "cam-a",
			RTSPURL: "rtsp://camera.local/stream1",
		},
		Transport:  "srt",
		PublishURL: "srt://dvr.example.com:10080?mode=caller&streamid=sesame%3Astream%3Dcam-a",
	})

	assertArgPair(t, args, "-f", "mpegts")
	assertArgAbsent(t, args, "flv")
}

func TestFFmpegProcessArgsUsesWallclockTimestampsForSRT(t *testing.T) {
	args := ffmpegProcessArgs(MediaRunRequest{
		Config: Config{FFmpegPath: "ffmpeg"},
		Camera: CameraConfig{
			ID:                      "cam-a",
			RTSPURL:                 "rtsp://camera.local/stream1",
			RTMPTimestampRewriteFPS: 25,
		},
		Transport:  "srt",
		PublishURL: "srt://dvr.example.com:10080?mode=caller&streamid=sesame%3Astream%3Dcam-a",
	})

	assertArgPair(t, args, "-f", "mpegts")
	assertArgPair(t, args, "-use_wallclock_as_timestamps", "1")
	assertArgAbsent(t, args, "-bsf:v")
	assertArgAbsent(t, args, "-an")
	assertArgPresent(t, args, "0:a:0?")
	assertArgPair(t, args, "-c:v", "copy")
	assertArgPair(t, args, "-c:a", "aac")
	assertArgPair(t, args, "-b:a", "32k")
	assertArgPair(t, args, "-af:a:0", "aresample=async=1:first_pts=0")
}

func TestFFmpegProcessArgsUsesWallclockTimestampsForSRTWithoutConfiguredFPS(t *testing.T) {
	args := ffmpegProcessArgs(MediaRunRequest{
		Config: Config{FFmpegPath: "ffmpeg"},
		Camera: CameraConfig{
			ID:      "cam-a",
			RTSPURL: "rtsp://camera.local/stream2",
		},
		Transport:  "srt",
		PublishURL: "srt://dvr.example.com:10080?mode=caller&streamid=sesame%3Astream%3Dcam-a",
	})

	assertArgPair(t, args, "-f", "mpegts")
	assertArgPair(t, args, "-use_wallclock_as_timestamps", "1")
	assertArgAbsent(t, args, "-bsf:v")
	assertArgAbsent(t, args, "-an")
	assertArgPresent(t, args, "0:a:0?")
	assertArgPair(t, args, "-c:v", "copy")
	assertArgPair(t, args, "-c:a", "aac")
	assertArgPair(t, args, "-b:a", "32k")
	assertArgPair(t, args, "-af:a:0", "aresample=async=1:first_pts=0")
}

func TestRedactLogLineRedactsURLUserInfo(t *testing.T) {
	input := "Error opening input file rtsp://admin:secret@example.test:554/stream?token=abc"
	got := redactLogLine(input)
	if strings.Contains(got, "admin:secret") || strings.Contains(got, "token=abc") {
		t.Fatalf("redactLogLine leaked sensitive data: %s", got)
	}
	want := "Error opening input file rtsp://redacted:redacted@example.test:554/stream?token=<redacted>"
	if got != want {
		t.Fatalf("redactLogLine() = %q, want %q", got, want)
	}
}

func assertArgPair(t *testing.T, args []string, key string, value string) {
	t.Helper()
	for i := 0; i < len(args)-1; i++ {
		if args[i] == key && args[i+1] == value {
			return
		}
	}
	t.Fatalf("args do not include %s %s: %v", key, value, args)
}

func assertArgPresent(t *testing.T, args []string, key string) {
	t.Helper()
	for _, arg := range args {
		if arg == key {
			return
		}
	}
	t.Fatalf("args do not include %s: %v", key, args)
}

func assertArgAbsent(t *testing.T, args []string, key string) {
	t.Helper()
	for _, arg := range args {
		if arg == key {
			t.Fatalf("args should not include %s: %v", key, args)
		}
	}
}
