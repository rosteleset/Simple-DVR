package agent

import "testing"

func TestClassifyMediaErrorText(t *testing.T) {
	cases := map[string]string{
		"rtsp://camera: Server returned 401 Unauthorized": "auth_failure",
		"Connection timed out while opening input":        "timeout",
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
