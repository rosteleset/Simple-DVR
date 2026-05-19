package agent

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"sesameware.com/sesame-dvr-edge-agent/internal/ws"
)

type ControlClient struct {
	agent        *Agent
	mu           sync.RWMutex
	state        ControlStatus
	current      *ws.Conn
	queue        chan queuedCommand
	commands     map[string]*commandRecord
	commandOrder []string
	runnerOnce   sync.Once
}

type ControlStatus struct {
	Connected   bool            `json:"connected"`
	LastConnect string          `json:"lastConnect,omitempty"`
	LastSeen    string          `json:"lastSeen,omitempty"`
	LastError   string          `json:"lastError,omitempty"`
	Reconnects  int             `json:"reconnects"`
	LastCommand string          `json:"lastCommand,omitempty"`
	ControlURL  string          `json:"controlUrl,omitempty"`
	Commands    []CommandStatus `json:"commands,omitempty"`
}

type ControlMessage struct {
	Type      string          `json:"type"`
	CommandID string          `json:"commandId,omitempty"`
	Command   string          `json:"command,omitempty"`
	Name      string          `json:"name,omitempty"`
	Payload   json.RawMessage `json:"payload,omitempty"`
}

type CommandStatus struct {
	CommandID      string `json:"commandId"`
	Name           string `json:"name"`
	Status         string `json:"status"`
	QueuedAt       string `json:"queuedAt,omitempty"`
	StartedAt      string `json:"startedAt,omitempty"`
	CompletedAt    string `json:"completedAt,omitempty"`
	LastSeenAt     string `json:"lastSeenAt,omitempty"`
	TimeoutSeconds int    `json:"timeoutSeconds,omitempty"`
	DuplicateCount int    `json:"duplicateCount,omitempty"`
	Error          string `json:"error,omitempty"`
}

type commandRecord struct {
	CommandStatus
	msg      ControlMessage
	cancel   context.CancelFunc
	response map[string]any
}

type queuedCommand struct {
	id string
}

const (
	maxCommandQueue   = 100
	maxCommandHistory = 100
)

var agentCapabilities = []string{"rtmp_push", "srt_push", "onvif_events", "diagnostics", "camera_config"}

func NewControlClient(agent *Agent) *ControlClient {
	return &ControlClient{
		agent:    agent,
		queue:    make(chan queuedCommand, maxCommandQueue),
		commands: make(map[string]*commandRecord),
	}
}

func (c *ControlClient) Run(ctx context.Context) {
	c.runnerOnce.Do(func() {
		go c.commandWorker(ctx)
	})

	backoff := 2 * time.Second
	for {
		select {
		case <-ctx.Done():
			return
		default:
		}

		cfg := c.agent.Config()
		if cfg.AgentID == "" || cfg.AgentSecret == "" || cfg.ServerURL == "" {
			c.setDisconnected("not_enrolled")
			sleepContext(ctx, 5*time.Second)
			continue
		}

		err := c.connectOnce(ctx, cfg)
		if err != nil {
			c.agent.logs.Printf("control connection failed: %v", err)
			c.setDisconnected(err.Error())
			sleepContext(ctx, backoff)
			if backoff < 60*time.Second {
				backoff *= 2
			}
			continue
		}
		backoff = 2 * time.Second
	}
}

func (c *ControlClient) Status() ControlStatus {
	c.mu.RLock()
	defer c.mu.RUnlock()
	status := c.state
	status.Commands = c.commandStatusesLocked(20)
	return status
}

func (c *ControlClient) connectOnce(ctx context.Context, cfg Config) error {
	controlURL, err := controlURL(cfg)
	if err != nil {
		return err
	}
	headers := http.Header{}
	headers.Set("X-Sesame-Agent-ID", cfg.AgentID)
	headers.Set("X-Sesame-Agent-Secret", cfg.AgentSecret)
	headers.Set("X-Sesame-Agent-Version", Version)
	headers.Set("X-Agent-Id", cfg.AgentID)
	headers.Set("X-Agent-Secret", cfg.AgentSecret)

	conn, err := ws.Dial(ctx, controlURL, headers)
	if err != nil {
		return err
	}
	defer conn.Close()

	c.setConnected(conn, controlURL)
	defer c.clearConnection(conn)
	c.agent.logs.Printf("control connected url=%s", controlURL)

	done := make(chan error, 1)
	go func() {
		done <- c.readLoop(ctx, conn)
	}()

	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()

	if err := c.sendStatus(conn); err != nil {
		return err
	}
	if err := c.sendCameraSnapshot(conn); err != nil {
		return err
	}
	if err := c.sendONVIFDiscovery(conn, c.agent.ONVIFDiscovery()); err != nil {
		return err
	}
	go func() {
		if err := c.agent.onvif.FlushSpool(); err != nil && err.Error() != "control_not_connected" {
			c.agent.logs.Printf("ONVIF event spool flush failed after reconnect: %s", err)
		}
	}()

	for {
		select {
		case <-ctx.Done():
			return nil
		case err := <-done:
			return err
		case <-ticker.C:
			if err := c.sendStatus(conn); err != nil {
				return err
			}
			if err := c.sendPing(conn); err != nil {
				return err
			}
		}
	}
}

func (c *ControlClient) readLoop(ctx context.Context, conn *ws.Conn) error {
	for {
		_ = conn.SetReadDeadline(time.Now().Add(90 * time.Second))
		opcode, payload, err := conn.ReadMessage()
		if err != nil {
			return err
		}
		if opcode != ws.OpcodeText && opcode != ws.OpcodeBinary {
			continue
		}
		var msg ControlMessage
		if err := json.Unmarshal(payload, &msg); err != nil {
			c.agent.logs.Printf("invalid control message: %v", err)
			continue
		}
		msg.Normalize()
		c.mu.Lock()
		c.state.LastSeen = nowUTC()
		if msg.CommandID != "" {
			c.state.LastCommand = msg.CommandID + ":" + msg.Name
		}
		c.mu.Unlock()
		if msg.Type == "command" {
			go c.handleCommand(ctx, conn, msg)
		}
	}
}

func (msg *ControlMessage) Normalize() {
	name := firstNonEmpty(msg.Name, msg.Command)
	msg.Name = name
	msg.Command = name
}

func (c *ControlClient) sendStatus(conn *ws.Conn) error {
	cfg := c.agent.Config()
	payload := c.agent.StatusSnapshot(true)
	payload["authenticated"] = true
	mediaStatus := c.agent.media.Status()
	onvifStatus := c.agent.onvif.Status()
	return conn.WriteJSON(map[string]any{
		"type":                  "status",
		"agentId":               cfg.AgentID,
		"version":               Version,
		"capabilities":          agentCapabilities,
		"timestamp":             nowUTC(),
		"uptimeSeconds":         int64(time.Since(c.agent.startedAt).Seconds()),
		"activeMediaSessions":   activeMediaSessions(mediaStatus),
		"activeOnvifCollectors": activeONVIFCollectors(onvifStatus),
		"hardware":              hardwareInfo(),
		"metrics": map[string]any{
			"media":           mediaStatus,
			"onvif":           onvifStatus,
			"onvifEventSpool": c.agent.onvif.SpoolStatus(),
			"onvifDiscovery":  c.agent.ONVIFDiscovery(),
			"resources":       c.agent.resources.Snapshot(),
		},
		"payload": payload,
	})
}

func (c *ControlClient) sendPing(conn *ws.Conn) error {
	return conn.WriteJSON(map[string]any{
		"type":      "ping",
		"timestamp": nowUTC(),
	})
}

func (c *ControlClient) sendCameraSnapshot(conn *ws.Conn) error {
	return conn.WriteJSON(map[string]any{
		"type":      "camera_snapshot",
		"timestamp": nowUTC(),
		"cameras":   c.agent.Config().Public().Cameras,
	})
}

func (c *ControlClient) SendCameraSnapshot() error {
	return c.SendJSON(map[string]any{
		"type":      "camera_snapshot",
		"timestamp": nowUTC(),
		"cameras":   c.agent.Config().Public().Cameras,
	})
}

func (c *ControlClient) SendONVIFStatus(status ONVIFCollectorSession) error {
	return c.SendJSON(map[string]any{
		"type":      "onvif_status",
		"timestamp": nowUTC(),
		"cameraId":  status.CameraID,
		"status":    status,
	})
}

func (c *ControlClient) SendONVIFEvents(cameraID string, events []AgentONVIFEvent) error {
	if len(events) == 0 {
		return nil
	}
	return c.SendJSON(map[string]any{
		"type":          "onvif_events_batch",
		"timestamp":     nowUTC(),
		"agentCameraId": cameraID,
		"events":        events,
	})
}

func (c *ControlClient) SendONVIFDiscovery(snapshot ONVIFDiscoverySnapshot) error {
	return c.SendJSON(map[string]any{
		"type":      "onvif_discovery",
		"timestamp": nowUTC(),
		"discovery": snapshot,
	})
}

func (c *ControlClient) SendJSON(value any) error {
	c.mu.RLock()
	conn := c.current
	connected := c.state.Connected
	c.mu.RUnlock()
	if !connected || conn == nil {
		return fmt.Errorf("control_not_connected")
	}
	return conn.WriteJSON(value)
}

func (c *ControlClient) sendONVIFDiscovery(conn *ws.Conn, snapshot ONVIFDiscoverySnapshot) error {
	if snapshot.LastScanAt == "" {
		return nil
	}
	return conn.WriteJSON(map[string]any{
		"type":      "onvif_discovery",
		"timestamp": nowUTC(),
		"discovery": snapshot,
	})
}

func (c *ControlClient) handleCommand(ctx context.Context, conn *ws.Conn, msg ControlMessage) {
	msg.Normalize()
	if msg.Name == "cancel_command" {
		c.handleCancelCommand(conn, msg)
		return
	}
	record, duplicate, cachedResponse, err := c.queueCommand(msg)
	if err != nil {
		response := commandResponse(msg.CommandID, msg.Name, nil, err)
		_ = conn.WriteJSON(response)
		return
	}

	ack := map[string]any{
		"type":      "command_ack",
		"commandId": record.CommandID,
		"name":      record.Name,
		"timestamp": nowUTC(),
		"status":    record.Status,
	}
	if duplicate {
		ack["duplicate"] = true
	}
	_ = conn.WriteJSON(ack)

	if cachedResponse != nil {
		_ = conn.WriteJSON(cachedResponse)
		return
	}

	select {
	case c.queue <- queuedCommand{id: record.CommandID}:
	case <-ctx.Done():
		response := c.completeCommand(record.CommandID, nil, ctx.Err())
		_ = conn.WriteJSON(response)
	default:
		response := c.completeCommand(record.CommandID, nil, fmt.Errorf("command_queue_full"))
		_ = conn.WriteJSON(response)
	}
}

func (c *ControlClient) handleCancelCommand(conn *ws.Conn, msg ControlMessage) {
	var payload struct {
		CommandID string `json:"commandId"`
		Reason    string `json:"reason"`
	}
	err := decodeCommandPayload(msg.Payload, &payload)
	if err != nil {
		_ = conn.WriteJSON(commandResponse(msg.CommandID, msg.Name, nil, err))
		return
	}
	if payload.CommandID == "" {
		_ = conn.WriteJSON(commandResponse(msg.CommandID, msg.Name, nil, fmt.Errorf("commandId is required")))
		return
	}
	cancelled, status := c.cancelCommand(payload.CommandID, firstNonEmpty(payload.Reason, "server_cancelled"))
	result := map[string]any{"command": status, "cancelled": cancelled}
	_ = conn.WriteJSON(map[string]any{
		"type":      "command_ack",
		"commandId": msg.CommandID,
		"name":      msg.Name,
		"timestamp": nowUTC(),
	})
	_ = conn.WriteJSON(commandResponse(msg.CommandID, msg.Name, result, nil))
}

func (c *ControlClient) commandWorker(ctx context.Context) {
	for {
		select {
		case <-ctx.Done():
			c.cancelActiveCommands("agent_shutdown")
			return
		case item := <-c.queue:
			record := c.startCommand(item.id, ctx)
			if record == nil {
				continue
			}
			result, err := c.runCommand(record.context, record.msg)
			if record.context.Err() != nil && err == nil {
				err = record.context.Err()
			}
			record.cancel()
			response := c.completeCommand(record.id, result, err)
			if err := c.SendJSON(response); err != nil && err.Error() != "control_not_connected" {
				c.agent.logs.Printf("command result send failed id=%s name=%s error=%s", record.id, record.name, err)
			}
		}
	}
}

type runningCommand struct {
	id      string
	name    string
	msg     ControlMessage
	context context.Context
	cancel  context.CancelFunc
}

func commandResponse(commandID string, name string, result any, err error) map[string]any {
	response := map[string]any{
		"type":      "command_result",
		"commandId": commandID,
		"name":      name,
		"timestamp": nowUTC(),
		"ok":        err == nil,
		"result":    result,
	}
	if err != nil {
		response["error"] = err.Error()
	}
	return response
}

func (c *ControlClient) queueCommand(msg ControlMessage) (*commandRecord, bool, map[string]any, error) {
	msg.Normalize()
	if msg.Name == "" {
		return nil, false, nil, fmt.Errorf("command name is required")
	}
	if msg.CommandID == "" {
		msg.CommandID = fmt.Sprintf("local-%d", time.Now().UnixNano())
	}

	now := nowUTC()
	c.mu.Lock()
	defer c.mu.Unlock()

	if existing, ok := c.commands[msg.CommandID]; ok {
		existing.DuplicateCount++
		existing.LastSeenAt = now
		c.logf("command duplicate id=%s name=%s status=%s duplicates=%d", existing.CommandID, existing.Name, existing.Status, existing.DuplicateCount)
		if existing.response != nil {
			return cloneCommandRecord(existing), true, cloneMap(existing.response), nil
		}
		return cloneCommandRecord(existing), true, nil, nil
	}

	timeout := commandTimeout(msg.Name)
	record := &commandRecord{
		CommandStatus: CommandStatus{
			CommandID:      msg.CommandID,
			Name:           msg.Name,
			Status:         "queued",
			QueuedAt:       now,
			LastSeenAt:     now,
			TimeoutSeconds: int(timeout.Seconds()),
		},
		msg: msg,
	}
	c.commands[msg.CommandID] = record
	c.commandOrder = append(c.commandOrder, msg.CommandID)
	c.pruneCommandHistoryLocked()
	c.logf("command queued id=%s name=%s timeout=%s", record.CommandID, record.Name, timeout)
	return cloneCommandRecord(record), false, nil, nil
}

func (c *ControlClient) startCommand(commandID string, parent context.Context) *runningCommand {
	c.mu.Lock()
	defer c.mu.Unlock()

	record, ok := c.commands[commandID]
	if !ok || record.Status != "queued" {
		return nil
	}
	commandCtx, cancel := context.WithTimeout(parent, commandTimeout(record.Name))
	record.Status = "running"
	record.StartedAt = nowUTC()
	record.cancel = cancel
	c.logf("command started id=%s name=%s", record.CommandID, record.Name)
	return &runningCommand{
		id:      record.CommandID,
		name:    record.Name,
		msg:     record.msg,
		context: commandCtx,
		cancel:  cancel,
	}
}

func (c *ControlClient) completeCommand(commandID string, result any, err error) map[string]any {
	c.mu.Lock()
	defer c.mu.Unlock()

	record, ok := c.commands[commandID]
	if !ok {
		return commandResponse(commandID, "", result, err)
	}
	if errors.Is(err, context.DeadlineExceeded) {
		record.Status = "timeout"
	} else if errors.Is(err, context.Canceled) {
		record.Status = "cancelled"
	} else if err != nil {
		record.Status = "failed"
	} else {
		record.Status = "completed"
	}
	record.CompletedAt = nowUTC()
	record.cancel = nil
	if err != nil {
		record.Error = err.Error()
	} else {
		record.Error = ""
	}
	if err != nil {
		c.logf("command completed id=%s name=%s status=%s error=%s", record.CommandID, record.Name, record.Status, err)
	} else {
		c.logf("command completed id=%s name=%s status=%s", record.CommandID, record.Name, record.Status)
	}
	response := commandResponse(record.CommandID, record.Name, result, err)
	record.response = cloneMap(response)
	c.pruneCommandHistoryLocked()
	return response
}

func (c *ControlClient) cancelCommand(commandID string, reason string) (bool, CommandStatus) {
	var cancel context.CancelFunc
	now := nowUTC()

	c.mu.Lock()
	record, ok := c.commands[commandID]
	if !ok {
		c.mu.Unlock()
		return false, CommandStatus{CommandID: commandID, Status: "not_found", Error: "command not found"}
	}
	switch record.Status {
	case "queued":
		record.Status = "cancelled"
		record.CompletedAt = now
		record.Error = reason
		record.response = commandResponse(record.CommandID, record.Name, nil, context.Canceled)
		c.logf("command cancelled id=%s name=%s reason=%s", record.CommandID, record.Name, reason)
	case "running":
		record.Status = "cancelling"
		record.Error = reason
		cancel = record.cancel
		c.logf("command cancelling id=%s name=%s reason=%s", record.CommandID, record.Name, reason)
	default:
		status := record.CommandStatus
		c.mu.Unlock()
		return false, status
	}
	status := record.CommandStatus
	c.mu.Unlock()

	if cancel != nil {
		cancel()
	}
	return true, status
}

func (c *ControlClient) cancelActiveCommands(reason string) {
	c.mu.RLock()
	var ids []string
	for id, record := range c.commands {
		if record.Status == "queued" || record.Status == "running" {
			ids = append(ids, id)
		}
	}
	c.mu.RUnlock()
	for _, id := range ids {
		c.cancelCommand(id, reason)
	}
}

func (c *ControlClient) commandStatusesLocked(limit int) []CommandStatus {
	if limit <= 0 || limit > len(c.commandOrder) {
		limit = len(c.commandOrder)
	}
	statuses := make([]CommandStatus, 0, limit)
	for i := len(c.commandOrder) - 1; i >= 0 && len(statuses) < limit; i-- {
		if record, ok := c.commands[c.commandOrder[i]]; ok {
			statuses = append(statuses, record.CommandStatus)
		}
	}
	return statuses
}

func (c *ControlClient) pruneCommandHistoryLocked() {
	if len(c.commandOrder) <= maxCommandHistory {
		return
	}
	remove := len(c.commandOrder) - maxCommandHistory
	kept := c.commandOrder[:0]
	for _, id := range c.commandOrder {
		record := c.commands[id]
		if record == nil {
			continue
		}
		active := record.Status == "queued" || record.Status == "running" || record.Status == "cancelling"
		if remove > 0 && !active {
			delete(c.commands, id)
			remove--
			continue
		}
		kept = append(kept, id)
	}
	c.commandOrder = kept
}

func (c *ControlClient) logf(format string, args ...any) {
	if c != nil && c.agent != nil && c.agent.logs != nil {
		c.agent.logs.Printf(format, args...)
	}
}

func cloneCommandRecord(record *commandRecord) *commandRecord {
	if record == nil {
		return nil
	}
	copy := *record
	copy.response = cloneMap(record.response)
	return &copy
}

func cloneMap(in map[string]any) map[string]any {
	if in == nil {
		return nil
	}
	out := make(map[string]any, len(in))
	for key, value := range in {
		out[key] = value
	}
	return out
}

func commandTimeout(name string) time.Duration {
	switch name {
	case "scan_onvif", "test_camera", "collect_diagnostics":
		return 30 * time.Second
	case "get_snapshot":
		return 5 * time.Second
	case "start_media", "restart_media":
		return 20 * time.Second
	default:
		return 10 * time.Second
	}
}

func (c *ControlClient) runCommand(ctx context.Context, msg ControlMessage) (any, error) {
	switch msg.Name {
	case "list_cameras":
		return c.agent.Config().Public().Cameras, nil
	case "scan_onvif":
		var payload struct {
			TimeoutSec int `json:"timeoutSec"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		timeout := time.Duration(payload.TimeoutSec) * time.Second
		if timeout <= 0 || timeout > 15*time.Second {
			timeout = 3 * time.Second
		}
		scanCtx, cancel := context.WithTimeout(ctx, timeout+time.Second)
		defer cancel()
		candidates, err := DiscoverONVIF(scanCtx, timeout)
		c.agent.UpdateONVIFDiscovery(candidates, timeout, err)
		if err != nil {
			return nil, err
		}
		c.agent.logs.Printf("server command scan_onvif candidates=%d timeout=%s", len(candidates), timeout)
		return map[string]any{"candidates": candidates}, nil
	case "test_camera":
		var payload struct {
			CameraID string `json:"cameraId"`
			ID       string `json:"id"`
			RTSP     bool   `json:"rtsp"`
			ONVIF    bool   `json:"onvif"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		cameraID := firstNonEmpty(payload.CameraID, payload.ID)
		camera, ok := c.agent.FindCamera(cameraID)
		if !ok {
			return nil, fmt.Errorf("camera not found")
		}
		result := map[string]any{"cameraId": camera.ID}
		if !payload.ONVIF || payload.RTSP {
			if err := validateRTSPReachable(camera.RTSPURL, 5*time.Second); err != nil {
				return result, err
			}
			result["rtsp"] = "ok"
		}
		if payload.ONVIF || camera.ONVIF.Enabled {
			testCtx, cancel := context.WithTimeout(ctx, 15*time.Second)
			defer cancel()
			onvifResult, err := TestONVIFCamera(testCtx, camera)
			if err != nil {
				return result, err
			}
			result["onvif"] = onvifResult
		}
		return result, nil
	case "get_snapshot":
		var payload struct {
			CameraID          string `json:"cameraId"`
			AgentCameraID     string `json:"agentCameraId"`
			ID                string `json:"id"`
			Fresh             bool   `json:"fresh"`
			TimeoutMs         int    `json:"timeoutMs"`
			SnapshotTimeoutMs int    `json:"snapshotTimeoutMs"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		cameraID := firstNonEmpty(payload.CameraID, payload.AgentCameraID, payload.ID)
		if cameraID == "" {
			return nil, fmt.Errorf("cameraId is required")
		}
		camera, ok := c.agent.FindCamera(cameraID)
		if !ok {
			return nil, fmt.Errorf("camera not found")
		}
		timeoutMs := payload.SnapshotTimeoutMs
		if timeoutMs <= 0 {
			timeoutMs = payload.TimeoutMs
		}
		timeout := time.Duration(timeoutMs) * time.Millisecond
		if timeout <= 0 {
			timeout = defaultSnapshotTimeout
		}
		if timeout < 100*time.Millisecond {
			timeout = 100 * time.Millisecond
		}
		if timeout > 5*time.Second {
			timeout = 5 * time.Second
		}
		snapshotCtx, cancel := context.WithTimeout(ctx, timeout)
		defer cancel()
		result, err := c.agent.snapshots.Get(snapshotCtx, camera, SnapshotOptions{
			Fresh:   payload.Fresh,
			Timeout: timeout,
		})
		if err != nil {
			return nil, err
		}
		return result.PublicMap(true), nil
	case "collect_diagnostics":
		return map[string]any{"diagnostics": c.agent.Diagnostics()}, nil
	case "agent_log_tail":
		var payload struct {
			Lines int `json:"lines"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		if payload.Lines <= 0 || payload.Lines > 500 {
			payload.Lines = 200
		}
		return map[string]any{"lines": c.agent.logs.Lines(payload.Lines)}, nil
	case "start_onvif_events":
		var payload struct {
			CameraID string `json:"cameraId"`
			ID       string `json:"id"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		cameraID := firstNonEmpty(payload.CameraID, payload.ID)
		camera, ok := c.agent.FindCamera(cameraID)
		if !ok {
			return nil, fmt.Errorf("camera not found")
		}
		if err := c.agent.onvif.Start(camera); err != nil {
			return nil, err
		}
		return map[string]any{"cameraId": camera.ID}, nil
	case "stop_onvif_events":
		var payload struct {
			CameraID string `json:"cameraId"`
			ID       string `json:"id"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		cameraID := firstNonEmpty(payload.CameraID, payload.ID)
		if cameraID == "" {
			return nil, fmt.Errorf("cameraId is required")
		}
		c.agent.onvif.Stop(cameraID, "server_command")
		return map[string]any{"cameraId": cameraID}, nil
	case "update_camera_config":
		patch, err := cameraConfigPatchFromCommandPayload(msg.Payload)
		if err != nil {
			return nil, err
		}
		updated, err := c.agent.UpsertCameraPatch(patch)
		if err != nil {
			return nil, err
		}
		return map[string]any{"camera": updated.Public()}, nil
	case "delete_camera_config":
		var payload struct {
			CameraID string `json:"cameraId"`
			ID       string `json:"id"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		cameraID := firstNonEmpty(payload.CameraID, payload.ID)
		if cameraID == "" {
			return nil, fmt.Errorf("cameraId is required")
		}
		if err := c.agent.DeleteCamera(cameraID); err != nil {
			return nil, err
		}
		return map[string]any{"cameraId": cameraID}, nil
	case "update_agent_config":
		patch, err := agentConfigPatchFromCommandPayload(msg.Payload)
		if err != nil {
			return nil, err
		}
		restartRequired := patch.Listen != nil
		if err := c.agent.SaveConfig(func(cfg *Config) error {
			applyAgentConfigPatch(cfg, patch)
			return nil
		}); err != nil {
			return nil, err
		}
		return map[string]any{
			"config":          c.agent.Config().Public(),
			"restartRequired": restartRequired,
		}, nil
	case "start_media":
		payload, err := mediaCommandPayloadFromJSON(msg.Payload)
		if err != nil {
			return nil, err
		}
		cameraID := payload.cameraID()
		camera, ok := c.agent.FindCamera(cameraID)
		if !ok {
			return nil, fmt.Errorf("camera not found")
		}
		publishURL, err := buildPublishURL(
			c.agent.Config(),
			payload.transport(),
			payload.publishURL(),
			payload.rtmpBaseURL(),
			payload.srtBaseURL(),
			payload.streamName(),
			payload.publishToken(),
		)
		if err != nil {
			return nil, err
		}
		if err := c.agent.media.Start(camera, payload.transport(), publishURL); err != nil {
			return nil, err
		}
		return map[string]any{"cameraId": camera.ID, "publishUrl": redactURL(publishURL)}, nil
	case "stop_media":
		var payload struct {
			CameraID      string `json:"cameraId"`
			AgentCameraID string `json:"agentCameraId"`
			ID            string `json:"id"`
		}
		if err := decodeCommandPayload(msg.Payload, &payload); err != nil {
			return nil, err
		}
		cameraID := firstNonEmpty(payload.CameraID, payload.AgentCameraID, payload.ID)
		if cameraID == "" {
			return nil, fmt.Errorf("cameraId is required")
		}
		c.agent.media.Stop(cameraID, "server_command")
		return map[string]any{"cameraId": cameraID}, nil
	case "restart_media":
		payload, err := mediaCommandPayloadFromJSON(msg.Payload)
		if err != nil {
			return nil, err
		}
		cameraID := payload.cameraID()
		if cameraID == "" {
			return nil, fmt.Errorf("cameraId is required")
		}
		c.agent.media.Stop(cameraID, "server_restart_command")
		sleepContext(ctx, 500*time.Millisecond)
		camera, ok := c.agent.FindCamera(cameraID)
		if !ok {
			return nil, fmt.Errorf("camera not found")
		}
		publishURL, err := buildPublishURL(
			c.agent.Config(),
			payload.transport(),
			payload.publishURL(),
			payload.rtmpBaseURL(),
			payload.srtBaseURL(),
			payload.streamName(),
			payload.publishToken(),
		)
		if err != nil {
			return nil, err
		}
		if err := c.agent.media.Start(camera, payload.transport(), publishURL); err != nil {
			return nil, err
		}
		return map[string]any{"cameraId": camera.ID, "publishUrl": redactURL(publishURL)}, nil
	default:
		return nil, fmt.Errorf("unsupported command %q", msg.Name)
	}
}

type mediaCommandPayload struct {
	CameraID      string `json:"cameraId"`
	AgentCameraID string `json:"agentCameraId"`
	ID            string `json:"id"`
	PublishURL    string `json:"publishUrl"`
	Transport     string `json:"transport"`
	StreamName    string `json:"streamName"`
	PublishToken  string `json:"publishToken"`
	RTMPBaseURL   string `json:"rtmpBaseUrl"`
	SRTBaseURL    string `json:"srtBaseUrl"`
	Publish       struct {
		URL         string `json:"url"`
		Transport   string `json:"transport"`
		StreamName  string `json:"streamName"`
		Token       string `json:"token"`
		RTMPBaseURL string `json:"rtmpBaseUrl"`
		SRTBaseURL  string `json:"srtBaseUrl"`
	} `json:"publish"`
}

func mediaCommandPayloadFromJSON(payload json.RawMessage) (mediaCommandPayload, error) {
	var out mediaCommandPayload
	if err := decodeCommandPayload(payload, &out); err != nil {
		return mediaCommandPayload{}, err
	}
	return out, nil
}

func (p mediaCommandPayload) cameraID() string {
	return firstNonEmpty(p.CameraID, p.AgentCameraID, p.ID)
}

func (p mediaCommandPayload) publishURL() string {
	return firstNonEmpty(p.PublishURL, p.Publish.URL)
}

func (p mediaCommandPayload) transport() string {
	transport := strings.ToLower(strings.TrimSpace(firstNonEmpty(p.Transport, p.Publish.Transport)))
	switch transport {
	case "srt":
		return "srt"
	default:
		return "rtmp"
	}
}

func (p mediaCommandPayload) streamName() string {
	return firstNonEmpty(p.StreamName, p.Publish.StreamName)
}

func (p mediaCommandPayload) publishToken() string {
	return firstNonEmpty(p.PublishToken, p.Publish.Token)
}

func (p mediaCommandPayload) rtmpBaseURL() string {
	return firstNonEmpty(p.RTMPBaseURL, p.Publish.RTMPBaseURL)
}

func (p mediaCommandPayload) srtBaseURL() string {
	return firstNonEmpty(p.SRTBaseURL, p.Publish.SRTBaseURL)
}

func decodeCommandPayload(payload json.RawMessage, out any) error {
	if len(bytes.TrimSpace(payload)) == 0 {
		payload = []byte("{}")
	}
	return json.Unmarshal(payload, out)
}

type cameraConfigPatch struct {
	CameraID                *string           `json:"cameraId"`
	AgentCameraID           *string           `json:"agentCameraId"`
	ID                      *string           `json:"id"`
	Name                    *string           `json:"name"`
	RTSPURL                 *string           `json:"rtspUrl"`
	RTSPTransport           *string           `json:"rtspTransport"`
	SnapshotURL             *string           `json:"snapshotUrl"`
	Enabled                 *bool             `json:"enabled"`
	ForwardingEnabled       *bool             `json:"forwardingEnabled"`
	RTMPTimestampRewriteFPS *float64          `json:"rtmpTimestampRewriteFps"`
	ONVIF                   *onvifConfigPatch `json:"onvif"`
}

type onvifConfigPatch struct {
	Enabled  *bool   `json:"enabled"`
	Host     *string `json:"host"`
	Port     *int    `json:"port"`
	Path     *string `json:"path"`
	Username *string `json:"username"`
	Password *string `json:"password"`
}

func cameraConfigPatchFromCommandPayload(payload json.RawMessage) (cameraConfigPatch, error) {
	var envelope struct {
		Camera *cameraConfigPatch `json:"camera"`
	}
	if err := decodeCommandPayload(payload, &envelope); err != nil {
		return cameraConfigPatch{}, err
	}
	if envelope.Camera != nil {
		if !cameraConfigPatchHasChanges(*envelope.Camera) {
			return cameraConfigPatch{}, fmt.Errorf("camera config patch is required")
		}
		return *envelope.Camera, nil
	}

	var patch cameraConfigPatch
	if err := decodeCommandPayload(payload, &patch); err != nil {
		return cameraConfigPatch{}, err
	}
	if !cameraConfigPatchHasChanges(patch) {
		return cameraConfigPatch{}, fmt.Errorf("camera config patch is required")
	}
	return patch, nil
}

func cameraConfigPatchHasChanges(patch cameraConfigPatch) bool {
	return patch.Name != nil ||
		patch.RTSPURL != nil ||
		patch.RTSPTransport != nil ||
		patch.SnapshotURL != nil ||
		patch.Enabled != nil ||
		patch.ForwardingEnabled != nil ||
		patch.RTMPTimestampRewriteFPS != nil ||
		(patch.ONVIF != nil && onvifConfigPatchHasChanges(*patch.ONVIF))
}

func onvifConfigPatchHasChanges(patch onvifConfigPatch) bool {
	return patch.Enabled != nil ||
		patch.Host != nil ||
		patch.Port != nil ||
		patch.Path != nil ||
		patch.Username != nil ||
		patch.Password != nil
}

func cameraConfigPatchID(patch cameraConfigPatch) string {
	for _, value := range []*string{patch.CameraID, patch.AgentCameraID, patch.ID} {
		if value != nil {
			trimmed := strings.TrimSpace(*value)
			if trimmed != "" {
				return trimmed
			}
		}
	}
	return ""
}

type agentConfigPatch struct {
	AgentName                 *string `json:"agentName"`
	Listen                    *string `json:"listen"`
	ServerURL                 *string `json:"serverUrl"`
	ControlURL                *string `json:"controlUrl"`
	MediaRunner               *string `json:"mediaRunner"`
	FFmpegPath                *string `json:"ffmpegPath"`
	SnapshotFFmpegPath        *string `json:"snapshotFfmpegPath"`
	MaxConcurrentMedia        *int    `json:"maxConcurrentMedia"`
	MediaNoProgressTimeoutSec *int    `json:"mediaNoProgressTimeoutSec"`
}

func agentConfigPatchFromCommandPayload(payload json.RawMessage) (agentConfigPatch, error) {
	var envelope struct {
		Config *agentConfigPatch `json:"config"`
	}
	if err := decodeCommandPayload(payload, &envelope); err != nil {
		return agentConfigPatch{}, err
	}
	if envelope.Config != nil {
		if !agentConfigPatchHasChanges(*envelope.Config) {
			return agentConfigPatch{}, fmt.Errorf("agent config patch is required")
		}
		return *envelope.Config, nil
	}

	var patch agentConfigPatch
	if err := decodeCommandPayload(payload, &patch); err != nil {
		return agentConfigPatch{}, err
	}
	if !agentConfigPatchHasChanges(patch) {
		return agentConfigPatch{}, fmt.Errorf("agent config patch is required")
	}
	return patch, nil
}

func agentConfigPatchHasChanges(patch agentConfigPatch) bool {
	return patch.AgentName != nil ||
		patch.Listen != nil ||
		patch.ServerURL != nil ||
		patch.ControlURL != nil ||
		patch.MediaRunner != nil ||
		patch.FFmpegPath != nil ||
		patch.SnapshotFFmpegPath != nil ||
		patch.MaxConcurrentMedia != nil ||
		patch.MediaNoProgressTimeoutSec != nil
}

func applyAgentConfigPatch(cfg *Config, patch agentConfigPatch) {
	if patch.AgentName != nil {
		cfg.AgentName = *patch.AgentName
	}
	if patch.Listen != nil {
		cfg.Listen = *patch.Listen
	}
	if patch.ServerURL != nil {
		cfg.ServerURL = strings.TrimRight(*patch.ServerURL, "/")
	}
	if patch.ControlURL != nil {
		cfg.ControlURL = *patch.ControlURL
	}
	if patch.MediaRunner != nil {
		cfg.MediaRunner = *patch.MediaRunner
	}
	if patch.FFmpegPath != nil {
		cfg.FFmpegPath = *patch.FFmpegPath
	}
	if patch.SnapshotFFmpegPath != nil {
		cfg.SnapshotFFmpegPath = *patch.SnapshotFFmpegPath
	}
	if patch.MaxConcurrentMedia != nil {
		cfg.MaxConcurrentMedia = *patch.MaxConcurrentMedia
	}
	if patch.MediaNoProgressTimeoutSec != nil {
		cfg.MediaNoProgressTimeoutSec = *patch.MediaNoProgressTimeoutSec
	}
}

func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if value != "" {
			return value
		}
	}
	return ""
}

type EnrollRequest struct {
	ServerURL string `json:"serverUrl"`
	AgentName string `json:"agentName"`
	Password  string `json:"password"`
}

func (a *Agent) Enroll(ctx context.Context, req EnrollRequest) (map[string]any, error) {
	serverURL := strings.TrimRight(req.ServerURL, "/")
	if serverURL == "" {
		return nil, fmt.Errorf("serverUrl is required")
	}
	payload := map[string]any{
		"agentName":    req.AgentName,
		"password":     req.Password,
		"hardware":     hardwareInfo(),
		"version":      Version,
		"capabilities": agentCapabilities,
	}
	body, _ := json.Marshal(payload)
	httpReq, err := http.NewRequestWithContext(ctx, http.MethodPost, serverURL+"/api/agents/enroll", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	httpReq.Header.Set("Content-Type", "application/json")
	resp, err := http.DefaultClient.Do(httpReq)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	respBody, _ := io.ReadAll(io.LimitReader(resp.Body, 1024*1024))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("enrollment failed: %s %s", resp.Status, strings.TrimSpace(string(respBody)))
	}
	var out struct {
		AgentID     string `json:"agentId"`
		AgentSecret string `json:"agentSecret"`
		ControlURL  string `json:"controlUrl"`
		ServerTime  string `json:"serverTime"`
	}
	if err := json.Unmarshal(respBody, &out); err != nil {
		return nil, err
	}
	if out.AgentID == "" || out.AgentSecret == "" {
		return nil, fmt.Errorf("enrollment response did not include agent credentials")
	}
	if err := a.SaveConfig(func(cfg *Config) error {
		cfg.ServerURL = serverURL
		if req.AgentName != "" {
			cfg.AgentName = req.AgentName
		}
		cfg.AgentID = out.AgentID
		cfg.AgentSecret = out.AgentSecret
		cfg.ControlURL = out.ControlURL
		return nil
	}); err != nil {
		return nil, err
	}
	a.logs.Printf("agent enrolled id=%s server=%s", out.AgentID, serverURL)
	return map[string]any{"agentId": out.AgentID, "controlUrl": out.ControlURL, "serverTime": out.ServerTime}, nil
}

func controlURL(cfg Config) (string, error) {
	if cfg.ControlURL != "" {
		return cfg.ControlURL, nil
	}
	parsed, err := url.Parse(cfg.ServerURL)
	if err != nil {
		return "", err
	}
	switch parsed.Scheme {
	case "https":
		parsed.Scheme = "wss"
	case "http":
		parsed.Scheme = "ws"
	default:
		return "", fmt.Errorf("unsupported server URL scheme")
	}
	parsed.Path = "/agent/v1/connect"
	parsed.RawQuery = ""
	return parsed.String(), nil
}

func buildPublishURL(cfg Config, transport string, explicitURL string, rtmpBaseURL string, srtBaseURL string, streamName string, token string) (string, error) {
	if explicitURL != "" {
		return explicitURL, nil
	}
	if streamName == "" || token == "" {
		return "", fmt.Errorf("streamName and publishToken are required")
	}
	if transport == "srt" {
		base := strings.TrimRight(srtBaseURL, "/")
		if base == "" {
			parsed, err := url.Parse(cfg.ServerURL)
			if err != nil {
				return "", err
			}
			base = "srt://" + parsed.Host
		}
		separator := "?"
		if strings.Contains(base, "?") {
			separator = "&"
		}
		return fmt.Sprintf("%s%smode=caller&transtype=live&pkt_size=1316&streamid=%s", base, separator, url.QueryEscape("sesame:stream="+streamName)), nil
	}
	base := strings.TrimRight(rtmpBaseURL, "/")
	if base == "" {
		parsed, err := url.Parse(cfg.ServerURL)
		if err != nil {
			return "", err
		}
		base = "rtmp://" + parsed.Host
	}
	return fmt.Sprintf("%s/push/%s?token=%s", base, url.PathEscape(streamName), url.QueryEscape(token)), nil
}

func (c *ControlClient) setDisconnected(reason string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.state.Connected = false
	c.state.LastError = reason
	c.current = nil
}

func (c *ControlClient) setConnected(conn *ws.Conn, controlURL string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.current = conn
	c.state.Connected = true
	c.state.LastConnect = nowUTC()
	c.state.LastSeen = nowUTC()
	c.state.LastError = ""
	c.state.Reconnects++
	c.state.ControlURL = controlURL
}

func (c *ControlClient) clearConnection(conn *ws.Conn) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.current == conn {
		c.current = nil
		c.state.Connected = false
	}
}

func activeMediaSessions(sessions []MediaSession) int {
	n := 0
	for _, session := range sessions {
		if session.Running {
			n++
		}
	}
	return n
}

func activeONVIFCollectors(sessions []ONVIFCollectorSession) int {
	n := 0
	for _, session := range sessions {
		if session.Running {
			n++
		}
	}
	return n
}

func sleepContext(ctx context.Context, duration time.Duration) {
	_ = sleepContextDone(ctx, duration)
}

func sleepContextDone(ctx context.Context, duration time.Duration) bool {
	timer := time.NewTimer(duration)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}

func hardwareInfo() map[string]string {
	return map[string]string{
		"target": "linux/arm64",
		"device": "nanopi-neo3-plus",
	}
}
