package agent

import (
	"os"
	"path/filepath"
	"testing"
)

func TestParseSubscriptionAddress(t *testing.T) {
	xml := []byte(`<?xml version="1.0"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"
  xmlns:tev="http://www.onvif.org/ver10/events/wsdl"
  xmlns:wsa="http://www.w3.org/2005/08/addressing">
  <s:Body>
    <tev:CreatePullPointSubscriptionResponse>
      <tev:SubscriptionReference>
        <wsa:Address>http://192.168.8.97:1024/event-1024_1024</wsa:Address>
      </tev:SubscriptionReference>
    </tev:CreatePullPointSubscriptionResponse>
  </s:Body>
</s:Envelope>`)

	got := parseSubscriptionAddress(xml)
	want := "http://192.168.8.97:1024/event-1024_1024"
	if got != want {
		t.Fatalf("parseSubscriptionAddress() = %q, want %q", got, want)
	}
}

func TestParseSubscriptionReferenceParameters(t *testing.T) {
	xml := []byte(`<?xml version="1.0"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"
  xmlns:tev="http://www.onvif.org/ver10/events/wsdl"
  xmlns:wsa="http://www.w3.org/2005/08/addressing">
  <s:Body>
    <tev:CreatePullPointSubscriptionResponse>
      <tev:SubscriptionReference>
        <wsa:Address>http://192.168.8.97:1024/event-1024_1024</wsa:Address>
        <wsa:ReferenceParameters>
          <tev:SubscriptionId>sub-1</tev:SubscriptionId>
        </wsa:ReferenceParameters>
      </tev:SubscriptionReference>
    </tev:CreatePullPointSubscriptionResponse>
  </s:Body>
</s:Envelope>`)

	got := parseSubscriptionReferenceParameters(xml)
	if got == "" {
		t.Fatalf("parseSubscriptionReferenceParameters() is empty")
	}
	if got != "<tev:SubscriptionId>sub-1</tev:SubscriptionId>" {
		t.Fatalf("parseSubscriptionReferenceParameters() = %q", got)
	}
}

func TestParseONVIFEventMessages(t *testing.T) {
	xml := []byte(`<?xml version="1.0"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"
  xmlns:tev="http://www.onvif.org/ver10/events/wsdl"
  xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2"
  xmlns:tt="http://www.onvif.org/ver10/schema">
  <s:Body>
    <tev:PullMessagesResponse>
      <tev:CurrentTime>2026-05-17T20:10:00Z</tev:CurrentTime>
      <tev:TerminationTime>2026-05-17T21:10:00Z</tev:TerminationTime>
      <wsnt:NotificationMessage>
        <wsnt:Topic>tns1:RuleEngine/CellMotionDetector/Motion</wsnt:Topic>
        <wsnt:Message>
          <tt:Message UtcTime="2026-05-17T20:09:59.123Z" PropertyOperation="Changed">
            <tt:Source>
              <tt:SimpleItem Name="VideoSourceConfigurationToken" Value="profile_1"/>
            </tt:Source>
            <tt:Data>
              <tt:SimpleItem Name="IsMotion" Value="true"/>
            </tt:Data>
          </tt:Message>
        </wsnt:Message>
      </wsnt:NotificationMessage>
    </tev:PullMessagesResponse>
  </s:Body>
</s:Envelope>`)

	events, notifications := parseONVIFEventMessagesWithCount(xml, "garage")
	if notifications != 1 {
		t.Fatalf("notifications = %d, want 1", notifications)
	}
	if len(events) != 1 {
		t.Fatalf("len(events) = %d, want 1", len(events))
	}
	event := events[0]
	if event.AgentCameraID != "garage" {
		t.Fatalf("AgentCameraID = %q", event.AgentCameraID)
	}
	if event.Topic != "tns1:RuleEngine/CellMotionDetector/Motion" {
		t.Fatalf("Topic = %q", event.Topic)
	}
	if event.Operation != "Changed" {
		t.Fatalf("Operation = %q", event.Operation)
	}
	if event.UtcMs != 1_779_048_599_123 {
		t.Fatalf("UtcMs = %d", event.UtcMs)
	}
	if event.Motion == nil || !*event.Motion {
		t.Fatalf("Motion = %#v, want true", event.Motion)
	}
	if event.EventID == "" {
		t.Fatalf("EventID is empty")
	}
}

func TestONVIFEventManagerFiltersMotionTransitions(t *testing.T) {
	manager := NewONVIFEventManager(nil)
	truthy := true
	falsy := false
	events := []AgentONVIFEvent{
		{
			AgentCameraID: "garage",
			Topic:         "tns1:RuleEngine/CellMotionDetector/Motion",
			Operation:     "Initialized",
			Payload:       map[string]any{"source": map[string]any{"Rule": "motion"}},
			Motion:        &truthy,
		},
		{
			AgentCameraID: "garage",
			Topic:         "tns1:RuleEngine/CellMotionDetector/Motion",
			Operation:     "Initialized",
			Payload:       map[string]any{"source": map[string]any{"Rule": "motion"}},
			Motion:        &truthy,
		},
		{
			AgentCameraID: "garage",
			Topic:         "tns1:RuleEngine/CellMotionDetector/Motion",
			Operation:     "Changed",
			Payload:       map[string]any{"source": map[string]any{"Rule": "motion"}},
			Motion:        &falsy,
		},
		{
			AgentCameraID: "garage",
			Topic:         "tns1:Device/Trigger/DigitalInput",
			Operation:     "Changed",
			Payload:       map[string]any{"source": map[string]any{"Input": "1"}},
		},
	}

	filtered := manager.filterMotionTransitions("garage", events)
	if len(filtered) != 3 {
		t.Fatalf("len(filtered) = %d, want 3", len(filtered))
	}
	if filtered[0].Transition == nil || filtered[0].Transition.From != nil || !filtered[0].Transition.To {
		t.Fatalf("first transition = %#v, want nil -> true", filtered[0].Transition)
	}
	if filtered[1].Transition == nil || filtered[1].Transition.From == nil || *filtered[1].Transition.From != true || filtered[1].Transition.To {
		t.Fatalf("second transition = %#v, want true -> false", filtered[1].Transition)
	}
	if filtered[2].Topic != "tns1:Device/Trigger/DigitalInput" || filtered[2].Transition != nil {
		t.Fatalf("third event = %#v, want unchanged non-motion event", filtered[2])
	}
}

func TestONVIFEventSpoolIsBounded(t *testing.T) {
	manager := NewONVIFEventManager(nil)
	events := make([]AgentONVIFEvent, maxONVIFSpoolEvents+10)
	for i := range events {
		events[i] = AgentONVIFEvent{AgentCameraID: "garage", EventID: "event"}
	}

	manager.spoolEvents("garage", events)
	status := manager.SpoolStatus()
	if status.QueuedEvents > maxONVIFSpoolEvents {
		t.Fatalf("QueuedEvents = %d, want <= %d", status.QueuedEvents, maxONVIFSpoolEvents)
	}
	if status.DroppedEvents == 0 {
		t.Fatalf("DroppedEvents = 0, want bounded spool to drop old events")
	}
	if status.QueuedBatches != 0 {
		t.Fatalf("QueuedBatches = %d, want oversized batch dropped as a whole", status.QueuedBatches)
	}
}

func TestONVIFEventSpoolPersistsAndLoads(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	agent := &Agent{configPath: configPath, logs: NewRingLogger(10)}
	manager := NewONVIFEventManager(agent)
	events := []AgentONVIFEvent{
		{AgentCameraID: "garage", EventID: "event-1", EventType: "motion"},
		{AgentCameraID: "garage", EventID: "event-2", EventType: "motion"},
	}

	manager.spoolEvents("garage", events)
	if _, err := os.Stat(agent.ONVIFSpoolPath()); err != nil {
		t.Fatalf("spool file was not written: %v", err)
	}

	loaded := NewONVIFEventManager(agent)
	if err := loaded.LoadSpool(); err != nil {
		t.Fatalf("LoadSpool() error = %v", err)
	}
	status := loaded.SpoolStatus()
	if status.QueuedBatches != 1 || status.QueuedEvents != 2 {
		t.Fatalf("loaded status = %#v, want one batch with two events", status)
	}

	batch, ok := loaded.peekSpool()
	if !ok {
		t.Fatalf("loaded spool is empty")
	}
	if batch.CameraID != "garage" || len(batch.Events) != 2 || batch.Events[0].EventID != "event-1" {
		t.Fatalf("loaded batch = %#v", batch)
	}
}

func TestONVIFEventSpoolFileRemovedWhenEmpty(t *testing.T) {
	configPath := filepath.Join(t.TempDir(), "config.json")
	agent := &Agent{configPath: configPath, logs: NewRingLogger(10)}
	manager := NewONVIFEventManager(agent)

	manager.spoolEvents("garage", []AgentONVIFEvent{{AgentCameraID: "garage", EventID: "event-1"}})
	manager.dropSpoolHead()

	if _, err := os.Stat(agent.ONVIFSpoolPath()); !os.IsNotExist(err) {
		t.Fatalf("spool file still exists or stat failed unexpectedly: %v", err)
	}
	status := manager.SpoolStatus()
	if status.QueuedEvents != 0 || status.QueuedBatches != 0 {
		t.Fatalf("status = %#v, want empty spool", status)
	}
}
