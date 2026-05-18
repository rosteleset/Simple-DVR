package agent

import "testing"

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

	events := parseONVIFEventMessages(xml, "garage")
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
