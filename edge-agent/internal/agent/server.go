package agent

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
)

func (a *Agent) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/", a.handleIndex)
	mux.HandleFunc("/api/status", a.handleStatus)
	mux.HandleFunc("/api/setup", a.handleSetup)
	mux.HandleFunc("/api/login", a.handleLogin)
	mux.HandleFunc("/api/logout", a.handleLogout)
	mux.HandleFunc("/api/config", a.handleConfig)
	mux.HandleFunc("/api/enroll", a.handleEnroll)
	mux.HandleFunc("/api/logs", a.handleLogs)
	mux.HandleFunc("/api/diagnostics", a.handleDiagnostics)
	mux.HandleFunc("/api/onvif/scan", a.handleONVIFScan)
	mux.HandleFunc("/api/cameras", a.handleCameras)
	mux.HandleFunc("/api/cameras/", a.handleCameraAction)

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		mux.ServeHTTP(w, r)
	})
}

func (a *Agent) handleIndex(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path != "/" {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write([]byte(indexHTML))
}

func (a *Agent) handleStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	status := a.StatusSnapshot(true)
	status["authenticated"] = a.isAuthenticated(r)
	writeJSON(w, status)
}

func (a *Agent) handleSetup(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	cfg := a.Config()
	if cfg.AdminPasswordHash != "" && !a.isAuthenticated(r) {
		a.logs.Printf("local setup rejected remote=%s reason=already_configured", r.RemoteAddr)
		writeError(w, http.StatusForbidden, "already_configured")
		return
	}
	var body struct {
		Password string `json:"password"`
	}
	if err := readJSON(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	hash, err := hashPassword(body.Password)
	if err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	if err := a.SaveConfig(func(cfg *Config) error {
		cfg.AdminPasswordHash = hash
		return nil
	}); err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	token, err := a.issueSession()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	setSessionCookie(w, token)
	a.logs.Printf("local admin password configured remote=%s", r.RemoteAddr)
	writeJSON(w, map[string]any{"ok": true})
}

func (a *Agent) handleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	var body struct {
		Password string `json:"password"`
	}
	if err := readJSON(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	cfg := a.Config()
	if cfg.AdminPasswordHash == "" || !verifyPassword(cfg.AdminPasswordHash, body.Password) {
		a.logs.Printf("local login failed remote=%s reason=invalid_password", r.RemoteAddr)
		writeError(w, http.StatusForbidden, "invalid_password")
		return
	}
	token, err := a.issueSession()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err.Error())
		return
	}
	setSessionCookie(w, token)
	a.logs.Printf("local login succeeded remote=%s", r.RemoteAddr)
	writeJSON(w, map[string]any{"ok": true})
}

func (a *Agent) handleLogout(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	if cookie, err := r.Cookie("sea_session"); err == nil {
		a.clearSession(cookie.Value)
	}
	http.SetCookie(w, &http.Cookie{Name: "sea_session", Value: "", Path: "/", MaxAge: -1, HttpOnly: true, SameSite: http.SameSiteStrictMode})
	writeJSON(w, map[string]any{"ok": true})
}

func (a *Agent) handleConfig(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, a.Config().Public())
	case http.MethodPut:
		var body struct {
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
		if err := readJSON(r, &body); err != nil {
			writeError(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := a.SaveConfig(func(cfg *Config) error {
			if body.AgentName != nil {
				cfg.AgentName = *body.AgentName
			}
			if body.Listen != nil {
				cfg.Listen = *body.Listen
			}
			if body.ServerURL != nil {
				cfg.ServerURL = strings.TrimRight(*body.ServerURL, "/")
			}
			if body.ControlURL != nil {
				cfg.ControlURL = *body.ControlURL
			}
			if body.MediaRunner != nil {
				cfg.MediaRunner = *body.MediaRunner
			}
			if body.FFmpegPath != nil {
				cfg.FFmpegPath = *body.FFmpegPath
			}
			if body.SnapshotFFmpegPath != nil {
				cfg.SnapshotFFmpegPath = *body.SnapshotFFmpegPath
			}
			if body.MaxConcurrentMedia != nil {
				cfg.MaxConcurrentMedia = *body.MaxConcurrentMedia
			}
			if body.MediaNoProgressTimeoutSec != nil {
				cfg.MediaNoProgressTimeoutSec = *body.MediaNoProgressTimeoutSec
			}
			return nil
		}); err != nil {
			writeError(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, a.Config().Public())
	default:
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
	}
}

func (a *Agent) handleEnroll(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	var body EnrollRequest
	if err := readJSON(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	result, err := a.Enroll(ctx, body)
	if err != nil {
		a.logs.Printf("agent enrollment failed remote=%s server=%s error=%s", r.RemoteAddr, body.ServerURL, err)
		writeError(w, http.StatusBadGateway, err.Error())
		return
	}
	writeJSON(w, result)
}

func (a *Agent) handleLogs(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	if r.Method != http.MethodGet {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	writeJSON(w, map[string]any{"lines": a.logs.Lines(300)})
}

func (a *Agent) handleDiagnostics(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	if r.Method != http.MethodGet {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	w.Header().Set("Content-Disposition", `attachment; filename="sesame-edge-agent-diagnostics.json"`)
	writeJSON(w, a.Diagnostics())
}

func (a *Agent) handleONVIFScan(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
		return
	}
	var body struct {
		TimeoutSec int `json:"timeoutSec"`
	}
	if err := readJSON(r, &body); err != nil && err != io.EOF {
		writeError(w, http.StatusBadRequest, err.Error())
		return
	}
	timeout := time.Duration(body.TimeoutSec) * time.Second
	if timeout <= 0 || timeout > 15*time.Second {
		timeout = 3 * time.Second
	}
	ctx, cancel := context.WithTimeout(r.Context(), timeout+time.Second)
	defer cancel()
	candidates, err := DiscoverONVIF(ctx, timeout)
	a.UpdateONVIFDiscovery(candidates, timeout, err)
	if err != nil {
		writeError(w, http.StatusBadGateway, err.Error())
		return
	}
	a.logs.Printf("onvif scan completed candidates=%d timeout=%s", len(candidates), timeout)
	writeJSON(w, map[string]any{"candidates": candidates})
}

func (a *Agent) handleCameras(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, a.Config().Public().Cameras)
	case http.MethodPost:
		var camera CameraConfig
		if err := readJSON(r, &camera); err != nil {
			writeError(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := a.UpsertCamera(camera); err != nil {
			writeError(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, a.Config().Public().Cameras)
	default:
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
	}
}

func (a *Agent) handleCameraAction(w http.ResponseWriter, r *http.Request) {
	if !a.requireAuth(w, r) {
		return
	}
	parts := strings.Split(strings.TrimPrefix(r.URL.Path, "/api/cameras/"), "/")
	if len(parts) == 0 || parts[0] == "" {
		writeError(w, http.StatusNotFound, "camera_not_found")
		return
	}
	cameraID := parts[0]
	if len(parts) == 1 {
		if r.Method != http.MethodDelete {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		if err := a.DeleteCamera(cameraID); err != nil {
			writeError(w, http.StatusNotFound, err.Error())
			return
		}
		writeJSON(w, map[string]any{"ok": true})
		return
	}

	camera, ok := a.FindCamera(cameraID)
	if !ok {
		writeError(w, http.StatusNotFound, "camera_not_found")
		return
	}
	action := parts[1]
	switch action {
	case "test":
		if r.Method != http.MethodPost {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		err := validateRTSPReachable(camera.RTSPURL, 5*time.Second)
		if err != nil {
			writeError(w, http.StatusBadGateway, err.Error())
			return
		}
		writeJSON(w, map[string]any{"ok": true})
	case "test_onvif":
		if r.Method != http.MethodPost {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
		defer cancel()
		result, err := TestONVIFCamera(ctx, camera)
		if err != nil {
			writeError(w, http.StatusBadGateway, err.Error())
			return
		}
		writeJSON(w, map[string]any{"ok": true, "result": result})
	case "snapshot", "snapshot.jpg":
		if r.Method != http.MethodGet {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		timeout := snapshotTimeoutFromQuery(r)
		ctx, cancel := context.WithTimeout(r.Context(), timeout)
		defer cancel()
		result, err := a.snapshots.Get(ctx, camera, SnapshotOptions{
			Fresh:   booleanQuery(r, "fresh"),
			Timeout: timeout,
		})
		if err != nil {
			writeError(w, http.StatusBadGateway, err.Error())
			return
		}
		w.Header().Set("Content-Type", result.ContentType)
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Sesame-Snapshot-Source", result.Source)
		if result.CacheHit {
			w.Header().Set("X-Sesame-Snapshot-Cache", "hit")
		} else {
			w.Header().Set("X-Sesame-Snapshot-Cache", "miss")
		}
		_, _ = w.Write(result.Data)
	case "start":
		if r.Method != http.MethodPost {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		var body struct {
			PublishURL   string `json:"publishUrl"`
			Transport    string `json:"transport"`
			StreamName   string `json:"streamName"`
			PublishToken string `json:"publishToken"`
			RTMPBaseURL  string `json:"rtmpBaseUrl"`
			SRTBaseURL   string `json:"srtBaseUrl"`
		}
		if err := readJSON(r, &body); err != nil {
			writeError(w, http.StatusBadRequest, err.Error())
			return
		}
		publishURL, err := buildPublishURL(a.Config(), body.Transport, body.PublishURL, body.RTMPBaseURL, body.SRTBaseURL, body.StreamName, body.PublishToken)
		if err != nil {
			writeError(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := a.media.Start(camera, body.Transport, publishURL); err != nil {
			writeError(w, http.StatusBadGateway, err.Error())
			return
		}
		writeJSON(w, map[string]any{"ok": true, "publishUrl": redactURL(publishURL)})
	case "stop":
		if r.Method != http.MethodPost {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		a.media.Stop(camera.ID, "local_ui")
		writeJSON(w, map[string]any{"ok": true})
	case "start_onvif":
		if r.Method != http.MethodPost {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		if err := a.onvif.Start(camera); err != nil {
			writeError(w, http.StatusBadGateway, err.Error())
			return
		}
		writeJSON(w, map[string]any{"ok": true})
	case "stop_onvif":
		if r.Method != http.MethodPost {
			writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		a.onvif.Stop(camera.ID, "local_ui")
		writeJSON(w, map[string]any{"ok": true})
	default:
		writeError(w, http.StatusNotFound, "unknown_camera_action")
	}
}

func snapshotTimeoutFromQuery(r *http.Request) time.Duration {
	timeoutMs, _ := strconv.Atoi(r.URL.Query().Get("timeoutMs"))
	if timeoutMs <= 0 {
		timeoutMs = int(defaultSnapshotTimeout / time.Millisecond)
	}
	if timeoutMs < 100 {
		timeoutMs = 100
	}
	if timeoutMs > 5000 {
		timeoutMs = 5000
	}
	return time.Duration(timeoutMs) * time.Millisecond
}

func booleanQuery(r *http.Request, name string) bool {
	switch strings.ToLower(strings.TrimSpace(r.URL.Query().Get(name))) {
	case "1", "true", "yes", "on":
		return true
	default:
		return false
	}
}

func (a *Agent) requireAuth(w http.ResponseWriter, r *http.Request) bool {
	if a.Config().AdminPasswordHash == "" {
		return true
	}
	if a.isAuthenticated(r) {
		return true
	}
	writeError(w, http.StatusUnauthorized, "login_required")
	return false
}

func (a *Agent) isAuthenticated(r *http.Request) bool {
	if a.Config().AdminPasswordHash == "" {
		return true
	}
	cookie, err := r.Cookie("sea_session")
	if err != nil {
		return false
	}
	return a.verifySession(cookie.Value)
}

func setSessionCookie(w http.ResponseWriter, token string) {
	http.SetCookie(w, &http.Cookie{
		Name:     "sea_session",
		Value:    token,
		Path:     "/",
		MaxAge:   86400,
		HttpOnly: true,
		SameSite: http.SameSiteStrictMode,
	})
}

func readJSON(r *http.Request, out any) error {
	defer r.Body.Close()
	decoder := json.NewDecoder(io.LimitReader(r.Body, 2*1024*1024))
	return decoder.Decode(out)
}

func writeJSON(w http.ResponseWriter, value any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	_ = json.NewEncoder(w).Encode(value)
}

func writeError(w http.ResponseWriter, status int, message string) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]any{"error": message})
}

const indexHTML = `<!doctype html>
<html lang="ru">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>SesameDVR Edge Agent</title>
  <style>
    :root { color-scheme: light; font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
    * { box-sizing: border-box; }
    body { margin: 0; background: #f7f5f0; color: #171717; }
    header { display: flex; align-items: center; justify-content: space-between; padding: 18px 28px; background: #fff; border-bottom: 1px solid #e7ded2; position: sticky; top: 0; z-index: 2; }
    main { max-width: 1440px; margin: 0 auto; padding: 24px; display: grid; gap: 18px; }
    h1, h2, h3 { margin: 0; }
    .card { background: #fff; border: 1px solid #e2d7ca; border-radius: 8px; padding: 18px; box-shadow: 0 10px 30px rgb(0 0 0 / 4%); }
    .grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; }
    .row { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; }
    .section-head { display: flex; gap: 12px; align-items: center; justify-content: space-between; }
    .status-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 18px; margin-top: 14px; align-items: start; }
    .status-panel { min-width: 0; display: grid; gap: 8px; align-content: start; }
    .status-panel h3 { font-size: 15px; }
    .status-panel.onvif, .status-panel.resources { grid-column: 1 / -1; }
    label { display: grid; gap: 6px; font-weight: 700; color: #727782; }
    input, select { font: inherit; padding: 11px 12px; border: 1px solid #ded4c8; border-radius: 6px; min-width: 0; background: #fff; }
    button { font: inherit; font-weight: 800; padding: 10px 14px; border: 1px solid #d7cabd; border-radius: 6px; background: #fff; cursor: pointer; white-space: nowrap; }
    button.primary { background: #c79845; border-color: #c79845; color: #fff; }
    button.danger { color: #c9473d; border-color: #efb8b3; }
    code, pre { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; }
    pre { margin: 0; overflow: auto; white-space: pre-wrap; background: #171717; color: #f7f7f7; padding: 14px; border-radius: 6px; max-height: 320px; }
    .table-wrap { max-width: 100%; overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; }
    th, td { text-align: left; padding: 10px; border-bottom: 1px solid #eee5da; vertical-align: top; }
    th { color: #727782; font-size: 13px; text-transform: uppercase; letter-spacing: 0; }
    td { overflow-wrap: anywhere; }
    .compact-table th, .compact-table td { padding: 8px 10px; }
    .nowrap { white-space: nowrap; }
    .url-cell { min-width: 300px; max-width: 520px; overflow-wrap: anywhere; }
    .actions-cell { width: 1%; min-width: 260px; }
    .actions { display: flex; flex-wrap: wrap; gap: 8px; justify-content: flex-end; align-items: center; }
    .actions button { padding: 8px 10px; }
    .muted { color: #727782; }
    .metric { display: grid; gap: 2px; }
    .data-list { display: grid; gap: 10px; margin-top: 8px; }
    .data-card { border: 1px solid #eee5da; border-radius: 8px; padding: 12px; display: grid; gap: 10px; min-width: 0; background: #fff; }
    .data-card-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; min-width: 0; }
    .title-stack { min-width: 0; display: grid; gap: 2px; }
    .title-stack strong { font-size: 18px; line-height: 1.2; overflow-wrap: anywhere; }
    .summary-line { color: #727782; overflow-wrap: anywhere; }
    .kv-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: 10px 16px; align-items: start; }
    .kv { display: grid; gap: 3px; min-width: 0; }
    .kv-label { color: #727782; font-size: 12px; font-weight: 800; text-transform: uppercase; letter-spacing: 0; }
    .kv-value { min-width: 0; overflow-wrap: anywhere; }
    .kv-value.mono { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; }
    .full-span { grid-column: 1 / -1; }
    .camera-list { display: grid; gap: 12px; margin-top: 12px; }
    .camera-card { border: 1px solid #eee5da; border-radius: 8px; padding: 14px; display: grid; gap: 12px; }
    .camera-actions { display: flex; flex-wrap: wrap; gap: 8px; justify-content: flex-end; }
    .pill { display: inline-flex; align-items: center; padding: 4px 10px; border-radius: 999px; background: #eef8f0; color: #247042; font-weight: 800; }
    .pill.warn { background: #fff4dc; color: #8a6518; }
    .snapshot-preview { display: grid; gap: 10px; margin-top: 12px; }
    .snapshot-preview img { display: block; width: min(100%, 720px); max-height: 420px; object-fit: contain; background: #111; border: 1px solid #e2d7ca; border-radius: 6px; }
    .error { color: #c9473d; font-weight: 800; }
    @media (max-width: 980px) {
      .grid, .status-grid { grid-template-columns: 1fr; }
      .status-panel.onvif, .status-panel.resources { grid-column: auto; }
      .data-card-head { display: grid; }
      .camera-actions { justify-content: flex-start; }
    }
    @media (max-width: 820px) { main { padding: 14px; } header { position: static; padding: 14px; } .card { padding: 14px; } .actions { justify-content: flex-start; } }
  </style>
</head>
<body>
  <header>
    <div>
      <h1>SesameDVR Edge Agent</h1>
      <div class="muted" id="subtitle">загрузка...</div>
    </div>
    <button onclick="logout()">Выйти</button>
  </header>
  <main>
    <section class="card" id="authCard" hidden>
      <h2>Локальный доступ</h2>
      <p class="muted" id="authText"></p>
      <div class="row">
        <input id="password" type="password" placeholder="Пароль администратора">
        <button class="primary" onclick="submitPassword()">Продолжить</button>
      </div>
      <p class="error" id="authError"></p>
    </section>

    <section class="card" id="statusCard" hidden>
      <div class="section-head">
        <h2>Статус</h2>
        <button onclick="refresh()">Обновить</button>
      </div>
      <div class="status-grid">
        <div class="status-panel"><h3>Управление</h3><div id="controlStatus"></div></div>
        <div class="status-panel media"><h3>Медиа</h3><div id="mediaStatus"></div></div>
        <div class="status-panel onvif"><h3>События ONVIF</h3><div id="onvifStatus"></div></div>
        <div class="status-panel resources"><h3>Ресурсы</h3><div id="resourceStatus"></div></div>
      </div>
    </section>

    <section class="card" id="configCard" hidden>
      <h2>Подключение к SesameDVR</h2>
      <div class="grid" style="margin-top: 12px">
        <label>Имя агента <input id="agentName"></label>
        <label>Локальный адрес <input id="listen"></label>
        <label>SesameDVR URL <input id="serverUrl"></label>
        <label>Media backend <input id="mediaRunner"></label>
        <label>Путь к FFmpeg <input id="ffmpegPath"></label>
        <label>Путь к FFmpeg для snapshot <input id="snapshotFfmpegPath" placeholder="по умолчанию как FFmpeg path"></label>
        <label>Максимум media-сессий <input id="maxConcurrentMedia" type="number" min="1" max="16"></label>
        <label>Рестарт без прогресса, сек <input id="mediaNoProgressTimeoutSec" type="number" min="0" max="3600"></label>
        <label>Пароль регистрации <input id="enrollmentPassword" type="password"></label>
      </div>
      <div class="row" style="margin-top: 14px">
        <button onclick="saveConfig()">Сохранить</button>
        <button class="primary" onclick="enroll()">Зарегистрировать агент</button>
      </div>
      <p class="muted" id="enrollStatus"></p>
    </section>

    <section class="card" id="camerasCard" hidden>
      <div class="section-head">
        <h2>Камеры</h2>
        <div class="row">
          <button onclick="scanOnvif()">Сканировать ONVIF</button>
          <button onclick="showCameraForm()">Добавить</button>
        </div>
      </div>
      <div id="cameraList" style="margin-top: 12px"></div>
      <div id="snapshotPreview" class="snapshot-preview"></div>
      <div id="onvifScan" style="margin-top: 12px"></div>
      <div id="cameraForm" hidden style="margin-top: 18px">
        <h3>Камера</h3>
        <div class="grid" style="margin-top: 12px">
          <label>ID <input id="camId"></label>
          <label>Название <input id="camName"></label>
          <label>RTSP URL <input id="camRtsp"></label>
          <label>RTSP транспорт
            <select id="camRtspTransport">
              <option value="tcp">TCP</option>
              <option value="udp">UDP</option>
            </select>
          </label>
          <label>Snapshot URL <input id="camSnapshotUrl" placeholder="http://camera/snapshot.jpg"></label>
          <label>RTMP timestamp rewrite FPS <input id="camRtmpTimestampRewriteFps" type="number" min="0" max="120" step="0.001" placeholder="0 = выключено"></label>
          <label>ONVIF host <input id="camOnvifHost"></label>
          <label>ONVIF порт <input id="camOnvifPort" type="number" min="1" max="65535"></label>
          <label>ONVIF path <input id="camOnvifPath"></label>
          <label>ONVIF login <input id="camOnvifUser"></label>
          <label>ONVIF пароль <input id="camOnvifPass" type="password"></label>
        </div>
        <div class="row" style="margin-top: 14px">
          <label><input id="camEnabled" type="checkbox" checked> Включена</label>
          <label><input id="camForwarding" type="checkbox" checked> Передавать медиа</label>
          <label><input id="camOnvifEnabled" type="checkbox"> События ONVIF</label>
        </div>
        <div class="row" style="margin-top: 14px">
          <button class="primary" onclick="saveCamera()">Сохранить камеру</button>
          <button onclick="hideCameraForm()">Отмена</button>
        </div>
      </div>
    </section>

    <section class="card" id="logsCard" hidden>
      <div class="section-head">
        <h2>Журнал</h2>
        <div class="row">
          <button onclick="downloadDiagnostics()">Диагностика</button>
          <button onclick="loadLogs()">Обновить</button>
        </div>
      </div>
      <pre id="logs" style="margin-top: 12px"></pre>
    </section>
  </main>
<script>
let statusSnapshot = null;
let configFormDirty = false;
let snapshotPreviewUrl = null;
const configFieldIds = ['agentName', 'listen', 'serverUrl', 'mediaRunner', 'ffmpegPath', 'snapshotFfmpegPath', 'maxConcurrentMedia', 'mediaNoProgressTimeoutSec', 'enrollmentPassword'];
const LOG_ISO_TIMESTAMP_RE = /\b\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})\b/g;

async function api(path, options = {}) {
  const response = await fetch(path, {
    ...options,
    headers: {'Content-Type': 'application/json', ...(options.headers || {})}
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(data.error || response.statusText);
  return data;
}

async function refresh() {
  statusSnapshot = await api('/api/status');
  render();
}

function render() {
  const cfg = statusSnapshot.config || {};
  document.getElementById('subtitle').textContent = cfg.agentName + ' · ' + (cfg.enrolled ? 'зарегистрирован' : 'не зарегистрирован');
  const needsAuth = cfg.adminPasswordSet && !statusSnapshot.authenticated;
  const needsSetup = statusSnapshot.setupNeeded;
  document.getElementById('authCard').hidden = !(needsAuth || needsSetup);
  document.getElementById('statusCard').hidden = needsAuth;
  document.getElementById('configCard').hidden = needsAuth;
  document.getElementById('camerasCard').hidden = needsAuth;
  document.getElementById('logsCard').hidden = needsAuth;
  document.getElementById('authText').textContent = needsSetup ? 'Задайте первый локальный пароль администратора.' : 'Введите локальный пароль администратора.';
  if (needsAuth) return;

  if (!configFormDirty) {
    setValue('agentName', cfg.agentName || '');
    setValue('listen', cfg.listen || '');
    setValue('serverUrl', cfg.serverUrl || '');
    setValue('mediaRunner', cfg.mediaRunner || 'ffmpeg_process');
    setValue('ffmpegPath', cfg.ffmpegPath || 'ffmpeg');
    setValue('snapshotFfmpegPath', cfg.snapshotFfmpegPath || '');
    setValue('maxConcurrentMedia', cfg.maxConcurrentMedia || 2);
    setValue('mediaNoProgressTimeoutSec', cfg.mediaNoProgressTimeoutSec ?? 30);
  }

  const control = statusSnapshot.control || {};
  document.getElementById('controlStatus').innerHTML = renderControlStatus(control);
  const media = statusSnapshot.media || [];
  document.getElementById('mediaStatus').innerHTML = renderMediaStatus(media);
  document.getElementById('onvifStatus').innerHTML = renderOnvifStatus(statusSnapshot.onvif || [], statusSnapshot.onvifEventSpool || {}, statusSnapshot.onvifDiscovery || {});
  document.getElementById('resourceStatus').innerHTML = renderResources(statusSnapshot.resources || {});
  renderCameras(cfg.cameras || []);
}

function renderControlStatus(control) {
  const commands = control.commands || [];
  let html = '<span class="pill ' + (control.connected ? '' : 'warn') + '">' + (control.connected ? 'подключён' : 'нет связи') + '</span>' +
    '<div class="muted">' + esc(localizeLogTimestamps(control.lastError || control.controlUrl || '')) + '</div>';
  if (commands.length) {
    html += '<div class="data-list">' +
      commands.slice(0, 6).map(cmd => {
        const commandTime = cmd.completedAt || cmd.finishedAt || cmd.startedAt || cmd.queuedAt || cmd.issuedAt || '';
        const error = localizeLogTimestamps(cmd.error || '');
        return '<div class="data-card">' +
          '<div class="data-card-head">' +
            '<div class="title-stack"><strong><code>' + esc(cmd.name || cmd.commandId) + '</code></strong><span class="summary-line">' + esc(formatIsoDateTime(commandTime) || '-') + '</span></div>' +
            '<span class="pill ' + (cmd.status === 'completed' ? '' : 'warn') + '">' + esc(statusText(cmd.status || '')) + '</span>' +
          '</div>' +
          (error ? '<div class="kv"><span class="kv-label">Ошибка</span><span class="kv-value">' + esc(error) + '</span></div>' : '') +
        '</div>';
      }).join('') +
      '</div>';
  }
  return html;
}

function renderMediaStatus(media) {
  const summary = media.filter(x => x.running).length + ' активно / ' + media.length + ' всего';
  if (!media.length) return summary;
  return '<div>' + summary + '</div><div class="data-list">' +
    media.map(item => {
      const stats = item.stats || {};
      const state = item.running ? (stats.connected ? 'connected' : (item.nextRetry ? 'retry' : 'starting')) : 'stopped';
      const codec = [stats.videoCodec, stats.audioCodec].filter(Boolean).join(' / ');
      const bitrateValue = stats.inputBitrateKbps || stats.outputBitrateKbps || 0;
      const bitrate = bitrateValue ? bitrateValue.toFixed(1) + ' Kbps' : '-';
      const bytes = stats.inputBytes || stats.outputBytes || 0;
      const packets = stats.packetsTotal ? (stats.packetsTotal + ' (' + (stats.videoPackets || 0) + 'v/' + (stats.audioPackets || 0) + 'a)') : (stats.videoFrames ? stats.videoFrames + ' кадров' : '-');
      const lastPacket = formatIsoDateTime(stats.lastPacketAt || stats.lastProgressAt);
      const lastKeyframe = stats.lastKeyframeAt ? formatIsoDateTime(stats.lastKeyframeAt) : '';
      return '<div class="data-card">' +
        '<div class="data-card-head">' +
          '<div class="title-stack"><strong><code>' + esc(item.cameraName || item.cameraId) + '</code></strong><span class="summary-line">' + esc(item.backend || '-') + (codec ? ' · ' + esc(codec) : '') + '</span></div>' +
          '<span class="pill ' + (state === 'connected' ? '' : 'warn') + '">' + esc(mediaStateText(state)) + '</span>' +
        '</div>' +
        '<div class="kv-grid">' +
          kv('Транспорт', (item.transport || '').toUpperCase() || '-') +
          kv('Битрейт', bitrate + ' · ' + formatBytes(bytes)) +
          kv('Пакеты', packets) +
          kv('Последние данные', lastPacket || '-') +
          kv('Keyframe', lastKeyframe || '-') +
          kv('Рестарты', String(item.restarts || 0)) +
        '</div>' +
      '</div>';
    }).join('') + '</div>';
}

function renderOnvifStatus(items, spool, discovery) {
  const summary = items.filter(x => x.running).length + ' активно / ' + items.length + ' всего';
  const spoolText = spool && spool.queuedEvents ? '<div class="muted">spool ' + (spool.queuedEvents || 0) + ' в очереди / ' + (spool.droppedEvents || 0) + ' потеряно</div>' : '';
  const discoveryText = discovery && discovery.lastScanAt ? '<div class="muted">поиск: ' + (discovery.candidates || []).length + ' кандидатов · ' + esc(formatIsoDateTime(discovery.lastScanAt)) + '</div>' : '';
  if (!items.length) return summary + spoolText + discoveryText;
  return '<div>' + summary + '</div><div class="data-list">' +
    items.map(item => {
      const state = item.running ? (item.nextRetry ? 'retry' : 'running') : 'stopped';
      const mode = item.mode || '';
      const eventText = (item.eventsSent || 0) + ' отправлено / ' + (item.eventsReceived || 0) + ' получено';
      const error = localizeLogTimestamps(item.lastError || item.fallbackReason || '');
      return '<div class="data-card">' +
        '<div class="data-card-head">' +
          '<div class="title-stack"><strong><code>' + esc(item.cameraName || item.cameraId) + '</code></strong><span class="summary-line">' + esc(mode || '-') + '</span></div>' +
          '<span class="pill ' + ((item.state || state) === 'running' ? '' : 'warn') + '">' + esc(statusText(item.state || state)) + '</span>' +
        '</div>' +
        '<div class="kv-grid">' +
          kv('Опросы', String(item.pulls || 0)) +
          kv('События', eventText) +
          (error ? kv('Ошибка', error, 'full-span') : '') +
        '</div>' +
      '</div>';
    }).join('') + '</div>' + spoolText + discoveryText;
}

function renderResources(resources) {
  const cpu = resources.cpu || {};
  const memory = resources.memory || {};
  const process = resources.process || {};
  const disks = resources.disks || [];
  const warnings = resources.warnings || [];
  const rows = [
    ['CPU', pct(cpu.systemPercent) + ' system · ' + pct(cpu.processPercent) + ' agent · load ' + number(cpu.load1)],
    ['RAM', pct(memory.usedPercent) + ' · ' + formatBytes(memory.usedBytes || 0) + ' / ' + formatBytes(memory.totalBytes || 0)],
    ['Процесс', formatBytes(process.rssBytes || 0) + ' RSS · ' + (process.threads || 0) + ' threads · ' + (process.goroutines || 0) + ' goroutines']
  ];
  const diskRows = disks.map(disk => ['Диск ' + disk.path, pct(disk.usedPercent) + ' · ' + formatBytes(disk.usedBytes || 0) + ' / ' + formatBytes(disk.totalBytes || 0)]);
  const warningHtml = warnings.length ? '<div class="error">' + warnings.map(esc).join(', ') + '</div>' : '';
  return warningHtml + '<div class="table-wrap"><table class="compact-table" style="margin-top:8px"><tbody>' +
    rows.concat(diskRows).map(row => '<tr><th>' + esc(row[0]) + '</th><td>' + esc(row[1]) + '</td></tr>').join('') +
    '</tbody></table></div>';
}

function setValue(id, value) {
  const el = document.getElementById(id);
  if (document.activeElement !== el) el.value = value;
}

async function submitPassword() {
  const password = document.getElementById('password').value;
  try {
    if (statusSnapshot.setupNeeded) await api('/api/setup', {method: 'POST', body: JSON.stringify({password})});
    else await api('/api/login', {method: 'POST', body: JSON.stringify({password})});
    document.getElementById('authError').textContent = '';
    await refresh();
  } catch (err) {
    document.getElementById('authError').textContent = err.message;
  }
}

async function logout() {
  await api('/api/logout', {method: 'POST'}).catch(() => {});
  await refresh();
}

async function saveConfig() {
  await api('/api/config', {method: 'PUT', body: JSON.stringify({
    agentName: value('agentName'),
    listen: value('listen'),
    serverUrl: value('serverUrl'),
    mediaRunner: value('mediaRunner'),
    ffmpegPath: value('ffmpegPath'),
    snapshotFfmpegPath: value('snapshotFfmpegPath'),
    maxConcurrentMedia: Number(value('maxConcurrentMedia') || 2),
    mediaNoProgressTimeoutSec: Number(value('mediaNoProgressTimeoutSec') || 0)
  })});
  configFormDirty = false;
  await refresh();
}

async function enroll() {
  const status = document.getElementById('enrollStatus');
  status.textContent = 'Регистрация...';
  try {
    const data = await api('/api/enroll', {method: 'POST', body: JSON.stringify({
      serverUrl: value('serverUrl'),
      agentName: value('agentName'),
      password: value('enrollmentPassword')
    })});
    status.textContent = 'Агент зарегистрирован: ' + data.agentId;
    configFormDirty = false;
    setValue('enrollmentPassword', '');
    await refresh();
  } catch (err) {
    status.textContent = err.message;
  }
}

function wireConfigFormDraftGuard() {
  configFieldIds.forEach(id => {
    const el = document.getElementById(id);
    if (!el) return;
    el.addEventListener('input', () => { configFormDirty = true; });
    el.addEventListener('change', () => { configFormDirty = true; });
  });
}

function renderCameras(cameras) {
  const root = document.getElementById('cameraList');
  if (!cameras.length) {
    root.innerHTML = '<p class="muted">Камер пока нет.</p>';
    return;
  }
  root.innerHTML = '<div class="camera-list">' +
    cameras.map(c => {
      const id = escAttr(c.id);
      return '<div class="camera-card">' +
        '<div class="data-card-head">' +
          '<div class="title-stack"><strong><code>' + esc(c.id) + '</code> · ' + esc(c.name || '') + '</strong><span class="summary-line">' + esc(c.rtspUrl || '') + '</span></div>' +
          '<div class="camera-actions">' +
            '<button onclick="testCamera(\'' + id + '\')">RTSP</button>' +
            '<button onclick="testOnvif(\'' + id + '\')">ONVIF</button>' +
            '<button onclick="testSnapshot(\'' + id + '\')">Snapshot</button>' +
            '<button onclick="startOnvifEvents(\'' + id + '\')">Старт событий</button>' +
            '<button onclick="stopOnvifEvents(\'' + id + '\')">Стоп событий</button>' +
            '<button onclick="editCamera(\'' + id + '\')">Изменить</button>' +
            '<button class="danger" onclick="deleteCamera(\'' + id + '\')">Удалить</button>' +
          '</div>' +
        '</div>' +
        '<div class="kv-grid">' +
          kv('Транспорт', (c.rtspTransport || 'tcp').toUpperCase()) +
          kv('Timestamp', c.rtmpTimestampRewriteFps ? c.rtmpTimestampRewriteFps + ' fps' : '-') +
          kv('ONVIF', c.onvif.host || '-') +
        '</div>' +
      '</div>';
    }).join('') + '</div>';
}

function showCameraForm() {
  document.getElementById('cameraForm').hidden = false;
  if (!value('camRtspTransport')) setValue('camRtspTransport', 'tcp');
  if (!value('camOnvifPort')) setValue('camOnvifPort', 80);
  if (!value('camOnvifPath')) setValue('camOnvifPath', '/onvif/device_service');
}

function hideCameraForm() {
  document.getElementById('cameraForm').hidden = true;
}

function editCamera(id) {
  const camera = (statusSnapshot.config.cameras || []).find(c => c.id === id);
  if (!camera) return;
  showCameraForm();
  setValue('camId', camera.id);
  setValue('camName', camera.name);
  setValue('camRtsp', '');
  setValue('camRtspTransport', camera.rtspTransport || 'tcp');
  setValue('camSnapshotUrl', '');
  setValue('camRtmpTimestampRewriteFps', camera.rtmpTimestampRewriteFps || '');
  setValue('camOnvifHost', camera.onvif.host || '');
  setValue('camOnvifPort', camera.onvif.port || 80);
  setValue('camOnvifPath', camera.onvif.path || '/onvif/device_service');
  setValue('camOnvifUser', camera.onvif.username || '');
  setValue('camOnvifPass', '');
  document.getElementById('camEnabled').checked = !!camera.enabled;
  document.getElementById('camForwarding').checked = !!camera.forwardingEnabled;
  document.getElementById('camOnvifEnabled').checked = !!camera.onvif.enabled;
}

async function saveCamera() {
  await api('/api/cameras', {method: 'POST', body: JSON.stringify({
    id: value('camId'),
    name: value('camName'),
    rtspUrl: value('camRtsp'),
    rtspTransport: value('camRtspTransport') || 'tcp',
    snapshotUrl: value('camSnapshotUrl'),
    rtmpTimestampRewriteFps: Number(value('camRtmpTimestampRewriteFps') || 0),
    enabled: document.getElementById('camEnabled').checked,
    forwardingEnabled: document.getElementById('camForwarding').checked,
    onvif: {
      enabled: document.getElementById('camOnvifEnabled').checked,
      host: value('camOnvifHost'),
      port: Number(value('camOnvifPort') || 80),
      path: value('camOnvifPath') || '/onvif/device_service',
      username: value('camOnvifUser'),
      password: value('camOnvifPass')
    }
  })});
  hideCameraForm();
  await refresh();
}

async function testCamera(id) {
  try {
    await api('/api/cameras/' + encodeURIComponent(id) + '/test', {method: 'POST'});
    alert('RTSP endpoint доступен');
  } catch (err) {
    alert(err.message);
  }
}

async function testOnvif(id) {
  try {
    const data = await api('/api/cameras/' + encodeURIComponent(id) + '/test_onvif', {method: 'POST'});
    const result = data.result || {};
    const profiles = result.profiles || [];
    alert('ONVIF доступен\\nMedia: ' + (result.mediaUrl || '-') + '\\nEvents: ' + (result.eventsUrl || '-') + '\\nProfiles: ' + profiles.length);
  } catch (err) {
    alert(err.message);
  }
}

async function testSnapshot(id) {
  const root = document.getElementById('snapshotPreview');
  root.innerHTML = '<p class="muted">Загрузка snapshot для ' + esc(id) + '...</p>';
  try {
    const response = await fetch('/api/cameras/' + encodeURIComponent(id) + '/snapshot.jpg?fresh=true&timeoutMs=3000');
    if (!response.ok) {
      const data = await response.json().catch(() => ({}));
      throw new Error(data.error || response.statusText);
    }
    const blob = await response.blob();
    if (snapshotPreviewUrl) URL.revokeObjectURL(snapshotPreviewUrl);
    snapshotPreviewUrl = URL.createObjectURL(blob);
    const source = response.headers.get('X-Sesame-Snapshot-Source') || '-';
    const cache = response.headers.get('X-Sesame-Snapshot-Cache') || '-';
    root.innerHTML = '<div class="row" style="justify-content: space-between">' +
      '<div><b>Snapshot</b><div class="muted">' + esc(id) + ' · source ' + esc(source) + ' · cache ' + esc(cache) + ' · ' + esc(formatBytes(blob.size)) + ' · ' + esc(formatIsoDateTime(new Date().toISOString())) + '</div></div>' +
      '<button onclick="clearSnapshotPreview()">Закрыть</button>' +
      '</div><img alt="Snapshot ' + escAttr(id) + '" src="' + escAttr(snapshotPreviewUrl) + '">';
  } catch (err) {
    root.innerHTML = '<p class="error">' + esc(err.message) + '</p>';
  }
}

function clearSnapshotPreview() {
  if (snapshotPreviewUrl) URL.revokeObjectURL(snapshotPreviewUrl);
  snapshotPreviewUrl = null;
  document.getElementById('snapshotPreview').innerHTML = '';
}

async function startOnvifEvents(id) {
  try {
    await api('/api/cameras/' + encodeURIComponent(id) + '/start_onvif', {method: 'POST'});
    await refresh();
  } catch (err) {
    alert(err.message);
  }
}

async function stopOnvifEvents(id) {
  try {
    await api('/api/cameras/' + encodeURIComponent(id) + '/stop_onvif', {method: 'POST'});
    await refresh();
  } catch (err) {
    alert(err.message);
  }
}

async function deleteCamera(id) {
  if (!confirm('Удалить камеру ' + id + '?')) return;
  await api('/api/cameras/' + encodeURIComponent(id), {method: 'DELETE'});
  await refresh();
}

async function scanOnvif() {
  const root = document.getElementById('onvifScan');
  root.innerHTML = '<p class="muted">Сканирование ONVIF...</p>';
  try {
    const data = await api('/api/onvif/scan', {method: 'POST', body: JSON.stringify({timeoutSec: 3})});
    const candidates = data.candidates || [];
    if (!candidates.length) {
      root.innerHTML = '<p class="muted">ONVIF устройства не найдены.</p>';
      return;
    }
    root.innerHTML = '<div class="table-wrap"><table class="compact-table"><thead><tr><th>Host</th><th>Endpoint</th><th>Scopes</th><th></th></tr></thead><tbody>' +
      candidates.map((item, index) => '<tr><td class="nowrap">' + esc((item.host || '') + (item.port ? ':' + item.port : '')) + '</td><td class="url-cell">' + esc((item.xaddrs || []).join(' ')) + '</td><td>' + esc((item.scopes || []).join(' ')) + '</td><td class="actions-cell"><div class="actions"><button onclick="useOnvifCandidate(' + index + ')">Использовать</button></div></td></tr>').join('') +
      '</tbody></table></div>';
    window.__onvifCandidates = candidates;
  } catch (err) {
    root.innerHTML = '<p class="error">' + esc(err.message) + '</p>';
  }
}

function useOnvifCandidate(index) {
  const item = (window.__onvifCandidates || [])[index];
  if (!item) return;
  showCameraForm();
  setValue('camOnvifHost', item.host || '');
  setValue('camOnvifPort', item.port || 80);
  setValue('camOnvifPath', item.path || '/onvif/device_service');
  setValue('camOnvifUser', value('camOnvifUser'));
  document.getElementById('camOnvifEnabled').checked = true;
}

function downloadDiagnostics() {
  window.location.href = '/api/diagnostics';
}

async function loadLogs() {
  const data = await api('/api/logs');
  document.getElementById('logs').textContent = (data.lines || []).map(localizeLogTimestamps).join('\n');
}

function value(id) { return document.getElementById(id).value; }
function currentLocale() {
  return navigator.languages && navigator.languages.length ? navigator.languages : navigator.language || undefined;
}
function formatLogDateTime(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return date.toLocaleString(currentLocale(), {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit'
  });
}
function formatIsoDateTime(value) {
  return value ? (formatLogDateTime(value) || String(value)) : '';
}
function localizeLogTimestamps(value) {
  return String(value || '').replace(LOG_ISO_TIMESTAMP_RE, timestamp => formatLogDateTime(timestamp) || timestamp);
}
function kv(label, value, extraClass = '') {
  const className = extraClass ? 'kv ' + extraClass : 'kv';
  return '<div class="' + className + '"><span class="kv-label">' + esc(label) + '</span><span class="kv-value">' + esc(value || '-') + '</span></div>';
}
function statusText(value) {
  const map = {
    completed: 'завершено',
    pending: 'ожидает',
    running: 'выполняется',
    polling: 'опрос',
    polling_error: 'ошибка опроса',
    retry: 'повтор',
    stopped: 'остановлено'
  };
  return map[value] || value;
}
function mediaStateText(value) {
  const map = {
    connected: 'подключён',
    retry: 'повтор',
    starting: 'запуск',
    stopped: 'остановлен'
  };
  return map[value] || value;
}
function formatBytes(bytes) {
  if (!bytes) return '-';
  const units = ['B', 'KB', 'MB', 'GB'];
  let value = Number(bytes);
  let index = 0;
  while (value >= 1024 && index < units.length - 1) { value /= 1024; index++; }
  return value.toFixed(index ? 1 : 0) + ' ' + units[index];
}
function pct(value) {
  if (!Number.isFinite(Number(value))) return '-';
  return Number(value).toFixed(1) + '%';
}
function number(value) {
  if (!Number.isFinite(Number(value))) return '-';
  return Number(value).toFixed(2);
}
function esc(s) { return String(s || '').replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch])); }
function escAttr(s) { return esc(s).replace(/\\/g, '\\\\'); }

wireConfigFormDraftGuard();
refresh().then(loadLogs).catch(err => {
  document.getElementById('subtitle').textContent = err.message;
});
setInterval(() => refresh().catch(() => {}), 5000);
</script>
</body>
</html>`
