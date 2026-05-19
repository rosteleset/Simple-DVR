package agent

import (
	"context"
	"encoding/json"
	"testing"
)

func TestCommandRunnerDeduplicatesAndCachesResult(t *testing.T) {
	client := NewControlClient(nil)
	msg := ControlMessage{CommandID: "cmd-1", Name: "list_cameras"}

	record, duplicate, cached, err := client.queueCommand(msg)
	if err != nil {
		t.Fatalf("queueCommand() error = %v", err)
	}
	if duplicate || cached != nil || record.Status != "queued" {
		t.Fatalf("first queue = duplicate %v cached %v status %q", duplicate, cached != nil, record.Status)
	}

	record, duplicate, cached, err = client.queueCommand(msg)
	if err != nil {
		t.Fatalf("duplicate queueCommand() error = %v", err)
	}
	if !duplicate || cached != nil || record.DuplicateCount != 1 {
		t.Fatalf("running duplicate = duplicate %v cached %v count %d", duplicate, cached != nil, record.DuplicateCount)
	}

	running := client.startCommand("cmd-1", context.Background())
	if running == nil {
		t.Fatalf("startCommand() returned nil")
	}
	response := client.completeCommand("cmd-1", map[string]any{"ok": true}, nil)
	if response["ok"] != true {
		t.Fatalf("response ok = %#v", response["ok"])
	}

	record, duplicate, cached, err = client.queueCommand(msg)
	if err != nil {
		t.Fatalf("completed duplicate queueCommand() error = %v", err)
	}
	if !duplicate || cached == nil || record.Status != "completed" || record.DuplicateCount != 2 {
		t.Fatalf("completed duplicate = duplicate %v cached %v status %q count %d", duplicate, cached != nil, record.Status, record.DuplicateCount)
	}
}

func TestControlMessageAcceptsServerCommandField(t *testing.T) {
	client := NewControlClient(nil)
	msg := ControlMessage{CommandID: "cmd-1", Command: "list_cameras"}

	record, _, _, err := client.queueCommand(msg)
	if err != nil {
		t.Fatalf("queueCommand() error = %v", err)
	}
	if record.Name != "list_cameras" {
		t.Fatalf("command name = %q", record.Name)
	}
}

func TestCommandRunnerCancelsQueuedCommand(t *testing.T) {
	client := NewControlClient(nil)
	msg := ControlMessage{CommandID: "cmd-cancel", Name: "scan_onvif"}

	if _, _, _, err := client.queueCommand(msg); err != nil {
		t.Fatalf("queueCommand() error = %v", err)
	}
	cancelled, status := client.cancelCommand("cmd-cancel", "test_cancel")
	if !cancelled {
		t.Fatalf("cancelCommand() cancelled = false")
	}
	if status.Status != "cancelled" || status.Error != "test_cancel" {
		t.Fatalf("cancel status = %#v", status)
	}
	if running := client.startCommand("cmd-cancel", context.Background()); running != nil {
		t.Fatalf("cancelled queued command was started")
	}
}

func TestMediaCommandPayloadAcceptsNestedPublish(t *testing.T) {
	raw := json.RawMessage(`{
		"agentCameraId": "cam1",
		"streamName": "gate",
		"publish": {
			"url": "rtmp://dvr.example.com/push/gate?token=secret",
			"token": "secret",
			"rtmpBaseUrl": "rtmp://dvr.example.com"
		}
	}`)

	payload, err := mediaCommandPayloadFromJSON(raw)
	if err != nil {
		t.Fatalf("mediaCommandPayloadFromJSON() error = %v", err)
	}

	if payload.cameraID() != "cam1" {
		t.Fatalf("cameraID = %q", payload.cameraID())
	}
	if payload.publishURL() != "rtmp://dvr.example.com/push/gate?token=secret" {
		t.Fatalf("publishURL = %q", payload.publishURL())
	}
	if payload.transport() != "rtmp" {
		t.Fatalf("transport = %q", payload.transport())
	}
	if payload.publishToken() != "secret" {
		t.Fatalf("publishToken = %q", payload.publishToken())
	}
	if payload.rtmpBaseURL() != "rtmp://dvr.example.com" {
		t.Fatalf("rtmpBaseURL = %q", payload.rtmpBaseURL())
	}
}

func TestMediaCommandPayloadBuildsURLFromTopLevelFields(t *testing.T) {
	raw := json.RawMessage(`{
		"cameraId": "cam1",
		"streamName": "gate",
		"publishToken": "secret",
		"rtmpBaseUrl": "rtmp://dvr.example.com"
	}`)

	payload, err := mediaCommandPayloadFromJSON(raw)
	if err != nil {
		t.Fatalf("mediaCommandPayloadFromJSON() error = %v", err)
	}

	publishURL, err := buildPublishURL(
		Config{},
		payload.transport(),
		payload.publishURL(),
		payload.rtmpBaseURL(),
		payload.srtBaseURL(),
		payload.streamName(),
		payload.publishToken(),
	)
	if err != nil {
		t.Fatalf("buildPublishURL() error = %v", err)
	}
	if publishURL != "rtmp://dvr.example.com/push/gate?token=secret" {
		t.Fatalf("publishURL = %q", publishURL)
	}
}

func TestMediaCommandPayloadBuildsSRTURLFromTopLevelFields(t *testing.T) {
	raw := json.RawMessage(`{
		"cameraId": "cam1",
		"transport": "srt",
		"streamName": "gate",
		"publishToken": "secret",
		"srtBaseUrl": "srt://dvr.example.com:10080"
	}`)

	payload, err := mediaCommandPayloadFromJSON(raw)
	if err != nil {
		t.Fatalf("mediaCommandPayloadFromJSON() error = %v", err)
	}

	publishURL, err := buildPublishURL(
		Config{},
		payload.transport(),
		payload.publishURL(),
		payload.rtmpBaseURL(),
		payload.srtBaseURL(),
		payload.streamName(),
		payload.publishToken(),
	)
	if err != nil {
		t.Fatalf("buildPublishURL() error = %v", err)
	}
	if publishURL != "srt://dvr.example.com:10080?mode=caller&transtype=live&pkt_size=1316&streamid=sesame%3Astream%3Dgate" {
		t.Fatalf("publishURL = %q", publishURL)
	}
}
