package agent

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestSnapshotManagerFetchesManualURLAndCachesInMemory(t *testing.T) {
	requests := 0
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests++
		w.Header().Set("Content-Type", "image/jpeg")
		_, _ = w.Write([]byte{0xff, 0xd8, 0xff, 0xd9})
	}))
	defer server.Close()

	manager := NewSnapshotManager(&Agent{logs: NewRingLogger(10)})
	camera := CameraConfig{ID: "cam1", SnapshotURL: server.URL + "/snapshot.jpg"}

	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	first, err := manager.Get(ctx, camera, SnapshotOptions{})
	if err != nil {
		t.Fatalf("Get() error = %v", err)
	}
	if first.Source != "manual_url" || first.ContentType != "image/jpeg" || first.CacheHit {
		t.Fatalf("first snapshot = %#v", first)
	}

	second, err := manager.Get(ctx, camera, SnapshotOptions{})
	if err != nil {
		t.Fatalf("second Get() error = %v", err)
	}
	if !second.CacheHit {
		t.Fatalf("second snapshot should be cache hit: %#v", second)
	}
	if requests != 1 {
		t.Fatalf("requests = %d, want 1", requests)
	}
}

func TestSnapshotManagerRejectsNonHTTPManualURL(t *testing.T) {
	manager := NewSnapshotManager(&Agent{logs: NewRingLogger(10)})
	camera := CameraConfig{ID: "cam1", SnapshotURL: "file:///etc/passwd"}

	_, err := manager.Get(context.Background(), camera, SnapshotOptions{Fresh: true})
	if err == nil {
		t.Fatalf("Get() error = nil")
	}
}
