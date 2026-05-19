package agent

import (
	"fmt"
	"log"
	"regexp"
	"strings"
	"sync"
	"time"
)

var logURLUserInfoPattern = regexp.MustCompile(`(?i)\b([a-z][a-z0-9+.-]*://)([^/@\s]+)@`)

type RingLogger struct {
	mu    sync.Mutex
	lines []string
	next  int
	full  bool
}

func NewRingLogger(size int) *RingLogger {
	if size < 1 {
		size = 1
	}
	return &RingLogger{lines: make([]string, size)}
}

func (l *RingLogger) Printf(format string, args ...any) {
	line := fmt.Sprintf(format, args...)
	line = redactLogLine(line)
	stamped := time.Now().UTC().Format(time.RFC3339) + " " + line
	log.Print(stamped)

	l.mu.Lock()
	defer l.mu.Unlock()
	l.lines[l.next] = stamped
	l.next = (l.next + 1) % len(l.lines)
	if l.next == 0 {
		l.full = true
	}
}

func (l *RingLogger) Lines(limit int) []string {
	l.mu.Lock()
	defer l.mu.Unlock()

	var ordered []string
	if l.full {
		ordered = append(ordered, l.lines[l.next:]...)
		ordered = append(ordered, l.lines[:l.next]...)
	} else {
		ordered = append(ordered, l.lines[:l.next]...)
	}
	if limit > 0 && len(ordered) > limit {
		ordered = ordered[len(ordered)-limit:]
	}
	out := make([]string, len(ordered))
	copy(out, ordered)
	return out
}

func redactLogLine(line string) string {
	replacements := []string{"token=", "password=", "passphrase=", "agentSecret=", "secret="}
	out := logURLUserInfoPattern.ReplaceAllString(line, "${1}redacted:redacted@")
	for _, marker := range replacements {
		idx := strings.Index(out, marker)
		for idx >= 0 {
			start := idx + len(marker)
			end := start
			for end < len(out) && out[end] != ' ' && out[end] != '&' && out[end] != '\n' && out[end] != '\t' {
				end++
			}
			out = out[:start] + "<redacted>" + out[end:]
			idx = strings.Index(out[start:], marker)
			if idx >= 0 {
				idx += start
			}
		}
	}
	return out
}
