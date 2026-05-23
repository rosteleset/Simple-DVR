package agent

import (
	"bytes"
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

type ONVIFEventManager struct {
	agent           *Agent
	mu              sync.RWMutex
	items           map[string]*ONVIFCollectorSession
	motionState     map[string]map[string]bool
	spool           []spooledONVIFBatch
	spoolEventCount int
	spoolDropped    int64
}

type ONVIFCollectorSession struct {
	CameraID        string `json:"cameraId"`
	CameraName      string `json:"cameraName"`
	Running         bool   `json:"running"`
	Mode            string `json:"mode,omitempty"`
	State           string `json:"state,omitempty"`
	StartedAt       string `json:"startedAt,omitempty"`
	StoppedAt       string `json:"stoppedAt,omitempty"`
	LastError       string `json:"lastError,omitempty"`
	LastEventAt     string `json:"lastEventAt,omitempty"`
	LastPollAt      string `json:"lastPollAt,omitempty"`
	LastStatusAt    string `json:"lastStatusAt,omitempty"`
	FallbackReason  string `json:"fallbackReason,omitempty"`
	EventsReceived  int64  `json:"eventsReceived"`
	EventsSent      int64  `json:"eventsSent"`
	EventsQueued    int64  `json:"eventsQueued"`
	Pulls           int64  `json:"pulls"`
	Notifications   int64  `json:"notifications"`
	SubscriptionURL string `json:"subscriptionUrl,omitempty"`
	NextRetry       string `json:"nextRetry,omitempty"`

	cancel context.CancelFunc
}

type AgentONVIFEvent struct {
	AgentCameraID string            `json:"agentCameraId"`
	EventID       string            `json:"eventId,omitempty"`
	EventType     string            `json:"eventType,omitempty"`
	Topic         string            `json:"topic,omitempty"`
	Operation     string            `json:"operation,omitempty"`
	EventTime     string            `json:"eventTime,omitempty"`
	UtcMs         int64             `json:"utcMs,omitempty"`
	SourceStatus  string            `json:"sourceStatus,omitempty"`
	Payload       map[string]any    `json:"payload,omitempty"`
	Motion        *bool             `json:"motion,omitempty"`
	Transition    *MotionTransition `json:"motionTransition,omitempty"`
	Raw           map[string]any    `json:"raw,omitempty"`
}

type MotionTransition struct {
	From *bool `json:"from"`
	To   bool  `json:"to"`
}

type ONVIFEventSpoolStatus struct {
	QueuedBatches int    `json:"queuedBatches"`
	QueuedEvents  int    `json:"queuedEvents"`
	DroppedEvents int64  `json:"droppedEvents"`
	MaxEvents     int    `json:"maxEvents"`
	OldestAt      string `json:"oldestAt,omitempty"`
	Persisted     bool   `json:"persisted"`
	Path          string `json:"path,omitempty"`
}

type spooledONVIFBatch struct {
	CameraID  string            `json:"cameraId"`
	Events    []AgentONVIFEvent `json:"events"`
	CreatedAt string            `json:"createdAt"`
}

const (
	maxONVIFSpoolEvents       = 2000
	maxONVIFSpoolFlushBatches = 50
	onvifPullPointInterval    = 2 * time.Second
	onvifPollingInterval      = 30 * time.Second
	onvifPollSubscriptionTTL  = "PT45S"
)

func NewONVIFEventManager(agent *Agent) *ONVIFEventManager {
	return &ONVIFEventManager{
		agent:       agent,
		items:       make(map[string]*ONVIFCollectorSession),
		motionState: make(map[string]map[string]bool),
	}
}

func (m *ONVIFEventManager) Start(camera CameraConfig) error {
	if !camera.ONVIF.Enabled {
		return fmt.Errorf("ONVIF is disabled for camera")
	}
	if onvifDeviceURL(camera.ONVIF) == "" {
		return fmt.Errorf("ONVIF endpoint is not configured")
	}

	m.mu.Lock()
	if existing, ok := m.items[camera.ID]; ok && existing.Running {
		m.mu.Unlock()
		return nil
	}
	ctx, cancel := context.WithCancel(context.Background())
	session := &ONVIFCollectorSession{
		CameraID:   camera.ID,
		CameraName: camera.Name,
		Running:    true,
		Mode:       "starting",
		State:      "starting",
		StartedAt:  nowUTC(),
		cancel:     cancel,
	}
	m.items[camera.ID] = session
	m.mu.Unlock()

	m.agent.logs.Printf("starting ONVIF events camera=%s endpoint=%s", camera.ID, onvifDeviceURL(camera.ONVIF))
	go m.run(ctx, camera)
	return nil
}

func (m *ONVIFEventManager) Stop(cameraID string, reason string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if session, ok := m.items[cameraID]; ok && session.cancel != nil {
		m.agent.logs.Printf("stopping ONVIF events camera=%s reason=%s", cameraID, reason)
		session.cancel()
	}
	delete(m.motionState, cameraID)
}

func (m *ONVIFEventManager) StopAll(reason string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, session := range m.items {
		if session.cancel != nil {
			m.agent.logs.Printf("stopping ONVIF events camera=%s reason=%s", session.CameraID, reason)
			session.cancel()
		}
	}
}

func (m *ONVIFEventManager) Status() []ONVIFCollectorSession {
	m.mu.RLock()
	defer m.mu.RUnlock()
	out := make([]ONVIFCollectorSession, 0, len(m.items))
	for _, item := range m.items {
		copyItem := *item
		copyItem.cancel = nil
		out = append(out, copyItem)
	}
	return out
}

func (m *ONVIFEventManager) SpoolStatus() ONVIFEventSpoolStatus {
	m.mu.RLock()
	defer m.mu.RUnlock()
	status := ONVIFEventSpoolStatus{
		QueuedBatches: len(m.spool),
		QueuedEvents:  m.spoolEventCount,
		DroppedEvents: m.spoolDropped,
		MaxEvents:     maxONVIFSpoolEvents,
	}
	if m.agent != nil {
		status.Path = m.agent.ONVIFSpoolPath()
		status.Persisted = true
	}
	if len(m.spool) > 0 {
		status.OldestAt = m.spool[0].CreatedAt
	}
	return status
}

func (m *ONVIFEventManager) LoadSpool() error {
	if m.agent == nil {
		return nil
	}
	path := m.agent.ONVIFSpoolPath()
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var batches []spooledONVIFBatch
	if err := json.Unmarshal(data, &batches); err != nil {
		return err
	}

	m.mu.Lock()
	m.spool = m.spool[:0]
	m.spoolEventCount = 0
	for _, batch := range batches {
		if batch.CameraID == "" || len(batch.Events) == 0 {
			continue
		}
		if batch.CreatedAt == "" {
			batch.CreatedAt = nowUTC()
		}
		batch.Events = append([]AgentONVIFEvent(nil), batch.Events...)
		m.spool = append(m.spool, batch)
		m.spoolEventCount += len(batch.Events)
	}
	m.trimSpoolLocked()
	err = m.persistSpoolLocked()
	queuedEvents := m.spoolEventCount
	queuedBatches := len(m.spool)
	m.mu.Unlock()
	if err != nil {
		return err
	}
	if queuedEvents > 0 {
		m.agent.logs.Printf("loaded ONVIF event spool batches=%d events=%d path=%s", queuedBatches, queuedEvents, path)
	}
	return nil
}

func (m *ONVIFEventManager) run(ctx context.Context, camera CameraConfig) {
	backoff := 2 * time.Second
	for {
		err := m.runPullPoint(ctx, camera)
		if ctx.Err() != nil {
			m.finish(camera.ID, nil)
			return
		}
		if err != nil {
			m.agent.logs.Printf("ONVIF PullPoint failed camera=%s fallback=polling error=%s", camera.ID, err)
			err = m.runPollingFallback(ctx, camera, err)
			if ctx.Err() != nil {
				m.finish(camera.ID, nil)
				return
			}
		}
		if err == nil {
			err = fmt.Errorf("ONVIF collector exited")
		}
		wait := backoff
		m.markRetry(camera.ID, err, wait)
		m.agent.logs.Printf("ONVIF events failed camera=%s retry_in=%s error=%s", camera.ID, wait, err)
		if !sleepContextDone(ctx, wait) {
			m.finish(camera.ID, nil)
			return
		}
		if backoff < 60*time.Second {
			backoff *= 2
		}
	}
}

func (m *ONVIFEventManager) runPullPoint(ctx context.Context, camera CameraConfig) error {
	client := &onvifSOAPClient{
		username: camera.ONVIF.Username,
		password: camera.ONVIF.Password,
	}
	deviceURL := onvifDeviceURL(camera.ONVIF)
	capsXML, err := client.call(ctx, deviceURL, "http://www.onvif.org/ver10/device/wsdl/GetCapabilities", `<tds:GetCapabilities><tds:Category>All</tds:Category></tds:GetCapabilities>`)
	if err != nil {
		return err
	}
	caps := parseONVIFCapabilities(capsXML)
	if caps.EventsURL == "" {
		return fmt.Errorf("ONVIF events service is not advertised")
	}
	subscription, err := client.createPullPointSubscription(ctx, caps.EventsURL, "PT1H")
	if err != nil {
		return err
	}
	m.setCollectorMode(camera.ID, "pullpoint", "running", "", subscription.URL)
	m.sendStatus(camera.ID)

	ticker := time.NewTicker(onvifPullPointInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-ticker.C:
			events, notifications, err := client.pullMessages(ctx, subscription, camera.ID)
			m.incrementPulls(camera.ID, notifications)
			if err != nil {
				return err
			}
			if len(events) == 0 {
				m.sendStatus(camera.ID)
				continue
			}
			m.deliverEvents(camera.ID, events)
			m.sendStatus(camera.ID)
		}
	}
}

func (m *ONVIFEventManager) runPollingFallback(ctx context.Context, camera CameraConfig, fallbackReason error) error {
	client := &onvifSOAPClient{
		username: camera.ONVIF.Username,
		password: camera.ONVIF.Password,
	}
	reason := ""
	if fallbackReason != nil {
		reason = fallbackReason.Error()
	}
	m.setCollectorMode(camera.ID, "polling", "running", reason, "")
	m.sendStatus(camera.ID)

	timer := time.NewTimer(0)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-timer.C:
			err := m.pollONVIFEvents(ctx, client, camera)
			if err != nil {
				m.markPollingError(camera.ID, err)
				m.agent.logs.Printf("ONVIF polling fallback failed camera=%s retry_in=%s error=%s", camera.ID, onvifPollingInterval, err)
			}
			m.sendStatus(camera.ID)
			timer.Reset(onvifPollingInterval)
		}
	}
}

func (m *ONVIFEventManager) pollONVIFEvents(ctx context.Context, client *onvifSOAPClient, camera CameraConfig) error {
	deviceURL := onvifDeviceURL(camera.ONVIF)
	capsXML, err := client.call(ctx, deviceURL, "http://www.onvif.org/ver10/device/wsdl/GetCapabilities", `<tds:GetCapabilities><tds:Category>All</tds:Category></tds:GetCapabilities>`)
	if err != nil {
		return err
	}
	caps := parseONVIFCapabilities(capsXML)
	if caps.EventsURL == "" {
		return fmt.Errorf("ONVIF polling fallback unavailable: events service is not advertised")
	}

	subscription, err := client.createPullPointSubscription(ctx, caps.EventsURL, onvifPollSubscriptionTTL)
	if err != nil {
		return err
	}
	defer func() {
		if err := client.unsubscribe(ctx, subscription); err != nil {
			m.agent.logs.Printf("ONVIF polling fallback unsubscribe failed camera=%s error=%s", camera.ID, err)
		}
	}()
	m.setCollectorMode(camera.ID, "polling", "running", "", subscription.URL)
	_ = client.setSynchronizationPoint(ctx, subscription)
	events, notifications, err := client.pullMessages(ctx, subscription, camera.ID)
	m.incrementPulls(camera.ID, notifications)
	if err != nil {
		return err
	}
	m.deliverEvents(camera.ID, events)
	return nil
}

func (m *ONVIFEventManager) deliverEvents(cameraID string, events []AgentONVIFEvent) {
	if len(events) == 0 {
		return
	}
	m.markEventsReceived(cameraID, int64(len(events)))
	events = m.filterMotionTransitions(cameraID, events)
	if len(events) == 0 {
		m.sendStatus(cameraID)
		return
	}
	if err := m.FlushSpool(); err != nil && err.Error() != "control_not_connected" {
		m.agent.logs.Printf("ONVIF event spool flush deferred error=%s", err)
	}
	if err := m.agent.control.SendONVIFEvents(cameraID, events); err != nil {
		m.spoolEvents(cameraID, events)
		if err.Error() != "control_not_connected" {
			m.agent.logs.Printf("ONVIF events queued camera=%s count=%d error=%s", cameraID, len(events), err)
		}
		return
	}
	m.markEventsSent(cameraID, int64(len(events)))
}

func (m *ONVIFEventManager) filterMotionTransitions(cameraID string, events []AgentONVIFEvent) []AgentONVIFEvent {
	m.mu.Lock()
	defer m.mu.Unlock()

	state := m.motionState[cameraID]
	if state == nil {
		state = make(map[string]bool)
		m.motionState[cameraID] = state
	}

	out := make([]AgentONVIFEvent, 0, len(events))
	for _, event := range events {
		if event.Motion == nil {
			out = append(out, event)
			continue
		}
		key := motionStateKey(event)
		motion := *event.Motion
		previous, known := state[key]
		state[key] = motion
		if known && previous == motion {
			continue
		}
		if known {
			prev := previous
			event.Transition = &MotionTransition{From: &prev, To: motion}
		} else {
			event.Transition = &MotionTransition{From: nil, To: motion}
		}
		out = append(out, event)
	}
	return out
}

func (m *ONVIFEventManager) FlushSpool() error {
	for flushed := 0; flushed < maxONVIFSpoolFlushBatches; flushed++ {
		batch, ok := m.peekSpool()
		if !ok {
			return nil
		}
		if err := m.agent.control.SendONVIFEvents(batch.CameraID, batch.Events); err != nil {
			return err
		}
		m.dropSpoolHead()
		m.markEventsSent(batch.CameraID, int64(len(batch.Events)))
	}
	return nil
}

func (m *ONVIFEventManager) spoolEvents(cameraID string, events []AgentONVIFEvent) {
	if len(events) == 0 {
		return
	}
	copied := make([]AgentONVIFEvent, len(events))
	copy(copied, events)

	m.mu.Lock()
	m.spool = append(m.spool, spooledONVIFBatch{
		CameraID:  cameraID,
		Events:    copied,
		CreatedAt: nowUTC(),
	})
	m.spoolEventCount += len(copied)
	if session, ok := m.items[cameraID]; ok {
		session.EventsQueued += int64(len(copied))
		session.State = "queued"
	}
	m.trimSpoolLocked()
	err := m.persistSpoolLocked()
	m.mu.Unlock()
	if err != nil && m.agent != nil {
		m.agent.logs.Printf("ONVIF event spool persist failed: %s", err)
	}
}

func (m *ONVIFEventManager) peekSpool() (spooledONVIFBatch, bool) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	if len(m.spool) == 0 {
		return spooledONVIFBatch{}, false
	}
	batch := m.spool[0]
	batch.Events = append([]AgentONVIFEvent(nil), batch.Events...)
	return batch, true
}

func (m *ONVIFEventManager) dropSpoolHead() {
	m.mu.Lock()
	if len(m.spool) == 0 {
		m.mu.Unlock()
		return
	}
	dropped := len(m.spool[0].Events)
	m.spool = m.spool[1:]
	m.spoolEventCount -= dropped
	if m.spoolEventCount < 0 {
		m.spoolEventCount = 0
	}
	err := m.persistSpoolLocked()
	m.mu.Unlock()
	if err != nil && m.agent != nil {
		m.agent.logs.Printf("ONVIF event spool persist failed: %s", err)
	}
}

func (m *ONVIFEventManager) trimSpoolLocked() {
	for m.spoolEventCount > maxONVIFSpoolEvents && len(m.spool) > 0 {
		dropped := len(m.spool[0].Events)
		m.spool = m.spool[1:]
		m.spoolEventCount -= dropped
		m.spoolDropped += int64(dropped)
	}
	if m.spoolEventCount < 0 {
		m.spoolEventCount = 0
	}
}

func (m *ONVIFEventManager) persistSpoolLocked() error {
	if m.agent == nil {
		return nil
	}
	path := m.agent.ONVIFSpoolPath()
	if len(m.spool) == 0 {
		err := os.Remove(path)
		if err == nil || os.IsNotExist(err) {
			return nil
		}
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	data, err := json.MarshalIndent(m.spool, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, append(data, '\n'), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

type onvifSubscription struct {
	URL                 string
	EventsURL           string
	ReferenceParameters string
	Filtered            bool
}

func (c *onvifSOAPClient) createPullPointSubscription(ctx context.Context, endpoint string, ttl string) (onvifSubscription, error) {
	subscription, err := c.createPullPointSubscriptionRequest(ctx, endpoint, ttl, true)
	if err == nil {
		return subscription, nil
	}
	if !retryONVIFSubscriptionWithoutFilter(err) {
		return onvifSubscription{}, err
	}
	return c.createPullPointSubscriptionRequest(ctx, endpoint, ttl, false)
}

func (c *onvifSOAPClient) createPullPointSubscriptionRequest(ctx context.Context, endpoint string, ttl string, useMotionFilter bool) (onvifSubscription, error) {
	body := `<tev:CreatePullPointSubscription>` + onvifMotionFilter(useMotionFilter) + `<tev:InitialTerminationTime>` + xmlEscape(ttl) + `</tev:InitialTerminationTime></tev:CreatePullPointSubscription>`
	data, err := c.call(ctx, endpoint, "http://www.onvif.org/ver10/events/wsdl/EventPortType/CreatePullPointSubscription", body)
	if err != nil {
		return onvifSubscription{}, err
	}
	url := parseSubscriptionAddress(data)
	if url == "" {
		url = endpoint
	}
	return onvifSubscription{
		URL:                 url,
		EventsURL:           endpoint,
		ReferenceParameters: parseSubscriptionReferenceParameters(data),
		Filtered:            useMotionFilter,
	}, nil
}

func (c *onvifSOAPClient) pullMessages(ctx context.Context, subscription onvifSubscription, cameraID string) ([]AgentONVIFEvent, int, error) {
	body := `<tev:PullMessages><tev:Timeout>PT5S</tev:Timeout><tev:MessageLimit>50</tev:MessageLimit></tev:PullMessages>`
	data, err := c.callWithHeader(ctx, subscription.URL, "http://www.onvif.org/ver10/events/wsdl/PullPointSubscription/PullMessages", subscriptionHeader(subscription), body)
	if err != nil {
		return nil, 0, err
	}
	events, notifications := parseONVIFEventMessagesWithCount(data, cameraID)
	return events, notifications, nil
}

func (c *onvifSOAPClient) setSynchronizationPoint(ctx context.Context, subscription onvifSubscription) error {
	_, err := c.callWithHeader(
		ctx,
		subscription.URL,
		"http://www.onvif.org/ver10/events/wsdl/PullPointSubscription/SetSynchronizationPoint",
		subscriptionHeader(subscription),
		`<tev:SetSynchronizationPoint/>`,
	)
	return err
}

func (c *onvifSOAPClient) unsubscribe(ctx context.Context, subscription onvifSubscription) error {
	_, err := c.callWithHeader(
		ctx,
		subscription.URL,
		"http://docs.oasis-open.org/wsn/bw-2/SubscriptionManager/UnsubscribeRequest",
		subscriptionHeader(subscription),
		`<wsnt:Unsubscribe/>`,
	)
	return err
}

func subscriptionHeader(subscription onvifSubscription) string {
	header := `<wsa:To>` + xmlEscape(subscription.URL) + `</wsa:To>`
	if subscription.ReferenceParameters != "" {
		header += subscription.ReferenceParameters
	}
	return header
}

func retryONVIFSubscriptionWithoutFilter(err error) bool {
	text := strings.ToLower(err.Error())
	return strings.Contains(text, "invalidfilter") ||
		strings.Contains(text, "topicexpression") ||
		strings.Contains(text, "filter") ||
		strings.Contains(text, "http 500") ||
		strings.Contains(text, "http 501")
}

func onvifMotionFilter(enabled bool) string {
	if !enabled {
		return ""
	}
	return `<tev:Filter><wsnt:TopicExpression Dialect="http://www.onvif.org/ver10/tev/topicExpression/ConcreteSet">tns1:RuleEngine/CellMotionDetector/Motion</wsnt:TopicExpression></tev:Filter>`
}

func parseSubscriptionAddress(data []byte) string {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	inSubscription := false
	for {
		token, err := decoder.Token()
		if err != nil {
			return ""
		}
		switch item := token.(type) {
		case xml.StartElement:
			if item.Name.Local == "SubscriptionReference" {
				inSubscription = true
				continue
			}
			if inSubscription && item.Name.Local == "Address" {
				address := strings.TrimSpace(readElementText(decoder, item))
				if strings.HasPrefix(address, "http://") || strings.HasPrefix(address, "https://") {
					return address
				}
			}
		case xml.EndElement:
			if item.Name.Local == "SubscriptionReference" {
				inSubscription = false
			}
		}
	}
}

var subscriptionReferenceParametersRE = regexp.MustCompile(`(?is)<(?:[\w.-]+:)?ReferenceParameters\b[^>]*>(.*?)</(?:[\w.-]+:)?ReferenceParameters>`)

func parseSubscriptionReferenceParameters(data []byte) string {
	matches := subscriptionReferenceParametersRE.FindSubmatch(data)
	if len(matches) != 2 {
		return ""
	}
	return strings.TrimSpace(string(matches[1]))
}

type notificationMessageXML struct {
	Topic   string                 `xml:"Topic"`
	Message notificationPayloadXML `xml:"Message"`
}

type notificationPayloadXML struct {
	Inner notificationInnerXML `xml:"Message"`
}

type notificationInnerXML struct {
	UtcTime           string         `xml:"UtcTime,attr"`
	PropertyOperation string         `xml:"PropertyOperation,attr"`
	Source            simpleItemsXML `xml:"Source"`
	Data              simpleItemsXML `xml:"Data"`
	Key               simpleItemsXML `xml:"Key"`
}

type simpleItemsXML struct {
	SimpleItems []simpleItemXML `xml:"SimpleItem"`
}

type simpleItemXML struct {
	Name  string `xml:"Name,attr"`
	Value string `xml:"Value,attr"`
}

func parseONVIFEventMessages(data []byte, cameraID string) []AgentONVIFEvent {
	events, _ := parseONVIFEventMessagesWithCount(data, cameraID)
	return events
}

func parseONVIFEventMessagesWithCount(data []byte, cameraID string) ([]AgentONVIFEvent, int) {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	out := []AgentONVIFEvent{}
	notifications := 0
	for {
		token, err := decoder.Token()
		if err != nil {
			return out, notifications
		}
		start, ok := token.(xml.StartElement)
		if !ok || start.Name.Local != "NotificationMessage" {
			continue
		}
		notifications++
		var raw notificationMessageXML
		if err := decoder.DecodeElement(&raw, &start); err != nil {
			continue
		}
		event := buildAgentONVIFEvent(cameraID, raw)
		if event.EventID != "" || event.Topic != "" || event.EventTime != "" {
			out = append(out, event)
		}
	}
}

func buildAgentONVIFEvent(cameraID string, raw notificationMessageXML) AgentONVIFEvent {
	eventTime := strings.TrimSpace(raw.Message.Inner.UtcTime)
	utcMs := int64(0)
	if parsed, err := time.Parse(time.RFC3339Nano, eventTime); err == nil {
		utcMs = parsed.UnixMilli()
	}
	source := simpleItemsToMap(raw.Message.Inner.Source.SimpleItems)
	data := simpleItemsToMap(raw.Message.Inner.Data.SimpleItems)
	key := simpleItemsToMap(raw.Message.Inner.Key.SimpleItems)
	payload := map[string]any{}
	if len(source) > 0 {
		payload["source"] = source
	}
	if len(data) > 0 {
		payload["data"] = data
	}
	if len(key) > 0 {
		payload["key"] = key
	}
	motion := motionValue(data)
	event := AgentONVIFEvent{
		AgentCameraID: cameraID,
		Topic:         strings.TrimSpace(raw.Topic),
		EventType:     strings.TrimSpace(raw.Topic),
		Operation:     strings.TrimSpace(raw.Message.Inner.PropertyOperation),
		EventTime:     eventTime,
		UtcMs:         utcMs,
		SourceStatus:  "ok",
		Payload:       payload,
		Motion:        motion,
		Raw: map[string]any{
			"topic":     strings.TrimSpace(raw.Topic),
			"operation": strings.TrimSpace(raw.Message.Inner.PropertyOperation),
		},
	}
	event.EventID = stableONVIFEventID(event)
	return event
}

func simpleItemsToMap(items []simpleItemXML) map[string]any {
	out := map[string]any{}
	for _, item := range items {
		name := strings.TrimSpace(item.Name)
		if name == "" {
			continue
		}
		out[name] = parseONVIFItemValue(item.Value)
	}
	return out
}

func parseONVIFItemValue(value string) any {
	trimmed := strings.TrimSpace(value)
	switch strings.ToLower(trimmed) {
	case "true", "1", "yes", "on", "active":
		return true
	case "false", "0", "no", "off", "inactive":
		return false
	default:
		return trimmed
	}
}

func motionValue(data map[string]any) *bool {
	for name, value := range data {
		normalized := strings.ToLower(name)
		if !strings.Contains(normalized, "motion") && normalized != "state" && normalized != "active" {
			continue
		}
		switch typed := value.(type) {
		case bool:
			return &typed
		case string:
			parsed := typed == "true" || typed == "1" || strings.EqualFold(typed, "active")
			return &parsed
		}
	}
	return nil
}

func motionStateKey(event AgentONVIFEvent) string {
	return strings.Join([]string{
		event.Topic,
		sourceStateKey(event.Payload),
	}, "|")
}

func sourceStateKey(payload map[string]any) string {
	source, ok := payload["source"].(map[string]any)
	if !ok || len(source) == 0 {
		return ""
	}

	parts := make([]string, 0, len(source))
	for key, value := range source {
		parts = append(parts, fmt.Sprintf("%s=%v", key, value))
	}
	sort.Strings(parts)
	return strings.Join(parts, ",")
}

func stableONVIFEventID(event AgentONVIFEvent) string {
	raw, _ := json.Marshal([]any{event.AgentCameraID, event.Topic, event.Operation, event.EventTime, event.Payload})
	sum := sha1.Sum(raw)
	return hex.EncodeToString(sum[:])
}

func (m *ONVIFEventManager) finish(cameraID string, err error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	session.Running = false
	session.StoppedAt = nowUTC()
	session.cancel = nil
	session.NextRetry = ""
	session.State = "stopped"
	if err != nil {
		session.LastError = err.Error()
	}
	m.agent.logs.Printf("ONVIF events stopped camera=%s", cameraID)
}

func (m *ONVIFEventManager) markRetry(cameraID string, err error, wait time.Duration) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	session.LastError = err.Error()
	session.NextRetry = time.Now().Add(wait).UTC().Format(time.RFC3339)
	session.State = "retrying"
}

func (m *ONVIFEventManager) setCollectorMode(cameraID string, mode string, state string, fallbackReason string, subscriptionURL string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	if mode != "" {
		session.Mode = mode
	}
	if state != "" {
		session.State = state
	}
	if fallbackReason != "" {
		session.FallbackReason = fallbackReason
	}
	if subscriptionURL != "" {
		session.SubscriptionURL = subscriptionURL
	}
	if state == "running" {
		session.LastError = ""
		session.NextRetry = ""
	}
	session.LastStatusAt = nowUTC()
}

func (m *ONVIFEventManager) markPollingError(cameraID string, err error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	session.State = "polling_error"
	session.LastError = err.Error()
	session.LastStatusAt = nowUTC()
}

func (m *ONVIFEventManager) incrementPulls(cameraID string, notifications int) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	session.Pulls++
	session.LastPollAt = nowUTC()
	session.LastStatusAt = session.LastPollAt
	if notifications > 0 {
		session.Notifications += int64(notifications)
	}
}

func (m *ONVIFEventManager) markEventsReceived(cameraID string, count int64) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	session.EventsReceived += count
	session.LastEventAt = nowUTC()
	session.LastStatusAt = session.LastEventAt
}

func (m *ONVIFEventManager) markEventsSent(cameraID string, count int64) {
	m.mu.Lock()
	defer m.mu.Unlock()
	session, ok := m.items[cameraID]
	if !ok {
		return
	}
	session.EventsSent += count
	session.State = "running"
	session.LastStatusAt = nowUTC()
}

func (m *ONVIFEventManager) sendStatus(cameraID string) {
	status, ok := m.statusByCamera(cameraID)
	if !ok {
		return
	}
	if err := m.agent.control.SendONVIFStatus(status); err != nil && err.Error() != "control_not_connected" {
		m.agent.logs.Printf("ONVIF status send failed camera=%s error=%s", cameraID, err)
	}
}

func (m *ONVIFEventManager) statusByCamera(cameraID string) (ONVIFCollectorSession, bool) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	session, ok := m.items[cameraID]
	if !ok {
		return ONVIFCollectorSession{}, false
	}
	copyItem := *session
	copyItem.cancel = nil
	return copyItem, true
}
