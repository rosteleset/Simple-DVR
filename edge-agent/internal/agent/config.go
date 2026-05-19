package agent

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type Config struct {
	AgentName          string         `json:"agentName"`
	Listen             string         `json:"listen"`
	ServerURL          string         `json:"serverUrl"`
	ControlURL         string         `json:"controlUrl,omitempty"`
	AgentID            string         `json:"agentId,omitempty"`
	AgentSecret        string         `json:"agentSecret,omitempty"`
	AdminPasswordHash  string         `json:"adminPasswordHash,omitempty"`
	MediaRunner        string         `json:"mediaRunner"`
	FFmpegPath         string         `json:"ffmpegPath"`
	SnapshotFFmpegPath string         `json:"snapshotFfmpegPath,omitempty"`
	MaxConcurrentMedia          int            `json:"maxConcurrentMedia"`
	MediaNoProgressTimeoutSec  int            `json:"mediaNoProgressTimeoutSec,omitempty"`
	Cameras                     []CameraConfig `json:"cameras"`
}

type CameraConfig struct {
	ID                      string      `json:"id"`
	Name                    string      `json:"name"`
	RTSPURL                 string      `json:"rtspUrl"`
	RTSPTransport           string      `json:"rtspTransport,omitempty"`
	SnapshotURL             string      `json:"snapshotUrl,omitempty"`
	Enabled                 bool        `json:"enabled"`
	ForwardingEnabled       bool        `json:"forwardingEnabled"`
	RTMPTimestampRewriteFPS float64     `json:"rtmpTimestampRewriteFps,omitempty"`
	ONVIF                   ONVIFConfig `json:"onvif"`
}

type ONVIFConfig struct {
	Enabled  bool   `json:"enabled"`
	Host     string `json:"host"`
	Port     int    `json:"port"`
	Path     string `json:"path"`
	Username string `json:"username"`
	Password string `json:"password,omitempty"`
}

type PublicConfig struct {
	AgentName          string               `json:"agentName"`
	Listen             string               `json:"listen"`
	ServerURL          string               `json:"serverUrl"`
	ControlURL         string               `json:"controlUrl,omitempty"`
	AgentID            string               `json:"agentId,omitempty"`
	Enrolled           bool                 `json:"enrolled"`
	AdminPasswordSet   bool                 `json:"adminPasswordSet"`
	MediaRunner        string               `json:"mediaRunner"`
	FFmpegPath         string               `json:"ffmpegPath"`
	SnapshotFFmpegPath string               `json:"snapshotFfmpegPath,omitempty"`
	MaxConcurrentMedia          int                  `json:"maxConcurrentMedia"`
	MediaNoProgressTimeoutSec  int                  `json:"mediaNoProgressTimeoutSec"`
	Cameras                     []PublicCameraConfig `json:"cameras"`
}

type PublicCameraConfig struct {
	ID                      string            `json:"id"`
	AgentCameraID           string            `json:"agentCameraId"`
	Name                    string            `json:"name"`
	SourceKind              string            `json:"sourceKind"`
	RTSPURL                 string            `json:"rtspUrl"`
	RTSPURLRedacted         string            `json:"rtspUrlRedacted"`
	RTSPTransport           string            `json:"rtspTransport"`
	SnapshotURL             string            `json:"snapshotUrl,omitempty"`
	SnapshotURLRedacted     string            `json:"snapshotUrlRedacted,omitempty"`
	Enabled                 bool              `json:"enabled"`
	ForwardingEnabled       bool              `json:"forwardingEnabled"`
	RTMPTimestampRewriteFPS float64           `json:"rtmpTimestampRewriteFps,omitempty"`
	ONVIF                   PublicONVIFConfig `json:"onvif"`
}

type PublicONVIFConfig struct {
	Enabled  bool   `json:"enabled"`
	Host     string `json:"host"`
	Port     int    `json:"port"`
	Path     string `json:"path"`
	Username string `json:"username"`
	Password string `json:"password,omitempty"`
}

func defaultConfig() Config {
	return Config{
		AgentName:          "sesame-edge-agent",
		Listen:             "0.0.0.0:8080",
		MediaRunner:        MediaRunnerFFmpegProcess,
		FFmpegPath:         "ffmpeg",
		MaxConcurrentMedia: 2,
		MediaNoProgressTimeoutSec: 30,
		Cameras:            []CameraConfig{},
	}
}

func loadConfig(path string) (Config, error) {
	cfg := defaultConfig()
	data, err := os.ReadFile(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return cfg, nil
		}
		return cfg, err
	}
	if len(strings.TrimSpace(string(data))) == 0 {
		return cfg, nil
	}
	if err := json.Unmarshal(data, &cfg); err != nil {
		return cfg, err
	}
	normalizeConfig(&cfg)
	return cfg, nil
}

func saveConfig(path string, cfg Config) error {
	normalizeConfig(&cfg)
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	data, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, append(data, '\n'), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func normalizeConfig(cfg *Config) {
	if cfg.Listen == "" {
		cfg.Listen = "0.0.0.0:8080"
	}
	if cfg.MediaRunner == "" {
		cfg.MediaRunner = MediaRunnerFFmpegProcess
	}
	cfg.MediaRunner = normalizeMediaRunner(cfg.MediaRunner)
	if cfg.FFmpegPath == "" {
		cfg.FFmpegPath = "ffmpeg"
	}
	if cfg.MaxConcurrentMedia <= 0 {
		cfg.MaxConcurrentMedia = 2
	}
	if cfg.MediaNoProgressTimeoutSec < 0 {
		cfg.MediaNoProgressTimeoutSec = 0
	} else if cfg.MediaNoProgressTimeoutSec > 3600 {
		cfg.MediaNoProgressTimeoutSec = 3600
	}
	for i := range cfg.Cameras {
		if cfg.Cameras[i].ID == "" {
			cfg.Cameras[i].ID = stableCameraID(cfg.Cameras[i].Name, cfg.Cameras[i].RTSPURL)
		}
		if cfg.Cameras[i].Name == "" {
			cfg.Cameras[i].Name = cfg.Cameras[i].ID
		}
		if cfg.Cameras[i].ONVIF.Port == 0 {
			cfg.Cameras[i].ONVIF.Port = 80
		}
		if cfg.Cameras[i].ONVIF.Path == "" {
			cfg.Cameras[i].ONVIF.Path = "/onvif/device_service"
		}
		if cfg.Cameras[i].RTMPTimestampRewriteFPS < 0 {
			cfg.Cameras[i].RTMPTimestampRewriteFPS = 0
		}
		if cfg.Cameras[i].RTMPTimestampRewriteFPS > 120 {
			cfg.Cameras[i].RTMPTimestampRewriteFPS = 120
		}
		cfg.Cameras[i].RTSPTransport = normalizeRTSPTransport(cfg.Cameras[i].RTSPTransport)
	}
}

func (cfg Config) Public() PublicConfig {
	cameras := make([]PublicCameraConfig, 0, len(cfg.Cameras))
	for _, camera := range cfg.Cameras {
		cameras = append(cameras, camera.Public())
	}
	return PublicConfig{
		AgentName:          cfg.AgentName,
		Listen:             cfg.Listen,
		ServerURL:          cfg.ServerURL,
		ControlURL:         cfg.ControlURL,
		AgentID:            cfg.AgentID,
		Enrolled:           cfg.AgentID != "" && cfg.AgentSecret != "",
		AdminPasswordSet:   cfg.AdminPasswordHash != "",
		MediaRunner:        cfg.MediaRunner,
		FFmpegPath:         cfg.FFmpegPath,
		SnapshotFFmpegPath: cfg.SnapshotFFmpegPath,
		MaxConcurrentMedia:         cfg.MaxConcurrentMedia,
		MediaNoProgressTimeoutSec: cfg.MediaNoProgressTimeoutSec,
		Cameras:                   cameras,
	}
}

func (camera CameraConfig) Public() PublicCameraConfig {
	return PublicCameraConfig{
		ID:                      camera.ID,
		AgentCameraID:           camera.ID,
		Name:                    camera.Name,
		SourceKind:              "rtsp",
		RTSPURL:                 redactURL(camera.RTSPURL),
		RTSPURLRedacted:         redactURL(camera.RTSPURL),
		RTSPTransport:           normalizeRTSPTransport(camera.RTSPTransport),
		SnapshotURL:             redactURL(camera.SnapshotURL),
		SnapshotURLRedacted:     redactURL(camera.SnapshotURL),
		Enabled:                 camera.Enabled,
		ForwardingEnabled:       camera.ForwardingEnabled,
		RTMPTimestampRewriteFPS: camera.RTMPTimestampRewriteFPS,
		ONVIF: PublicONVIFConfig{
			Enabled:  camera.ONVIF.Enabled,
			Host:     camera.ONVIF.Host,
			Port:     camera.ONVIF.Port,
			Path:     camera.ONVIF.Path,
			Username: camera.ONVIF.Username,
			Password: redactedSecret(camera.ONVIF.Password),
		},
	}
}

func normalizeRTSPTransport(value string) string {
	switch strings.ToLower(strings.TrimSpace(value)) {
	case "udp":
		return "udp"
	default:
		return "tcp"
	}
}

func stableCameraID(name string, source string) string {
	raw := strings.TrimSpace(name)
	if raw == "" {
		raw = source
	}
	sum := sha256.Sum256([]byte(raw))
	return "cam-" + hex.EncodeToString(sum[:])[:12]
}

func redactURL(raw string) string {
	if raw == "" {
		return ""
	}
	parsed, err := url.Parse(raw)
	if err != nil {
		return "<redacted>"
	}
	if parsed.User != nil {
		username := parsed.User.Username()
		if username == "" {
			parsed.User = url.UserPassword("redacted", "redacted")
		} else {
			parsed.User = url.UserPassword(username, "redacted")
		}
	}
	query := parsed.Query()
	for _, key := range []string{"token", "publishToken", "publish_token", "passphrase", "password", "secret"} {
		if query.Has(key) {
			query.Set(key, "<redacted>")
		}
	}
	parsed.RawQuery = query.Encode()
	return parsed.String()
}

func redactedSecret(value string) string {
	if value == "" {
		return ""
	}
	return "<redacted>"
}

func randomToken(bytes int) (string, error) {
	buf := make([]byte, bytes)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(buf), nil
}

func hashPassword(password string) (string, error) {
	if len(password) < 8 {
		return "", fmt.Errorf("password must be at least 8 characters")
	}
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		return "", err
	}
	iterations := 120000
	hash := derivePassword(password, salt, iterations)
	return fmt.Sprintf("v1$%d$%s$%s", iterations, base64.RawStdEncoding.EncodeToString(salt), base64.RawStdEncoding.EncodeToString(hash)), nil
}

func verifyPassword(encoded string, password string) bool {
	parts := strings.Split(encoded, "$")
	if len(parts) != 4 || parts[0] != "v1" {
		return false
	}
	iterations, err := strconv.Atoi(parts[1])
	if err != nil || iterations < 1 {
		return false
	}
	salt, err := base64.RawStdEncoding.DecodeString(parts[2])
	if err != nil {
		return false
	}
	expected, err := base64.RawStdEncoding.DecodeString(parts[3])
	if err != nil {
		return false
	}
	actual := derivePassword(password, salt, iterations)
	if len(actual) != len(expected) {
		return false
	}
	var diff byte
	for i := range actual {
		diff |= actual[i] ^ expected[i]
	}
	return diff == 0
}

func derivePassword(password string, salt []byte, iterations int) []byte {
	sum := sha256.Sum256(append(append([]byte{}, salt...), []byte(password)...))
	out := sum[:]
	for i := 1; i < iterations; i++ {
		h := sha256.New()
		h.Write(out)
		h.Write(salt)
		h.Write([]byte(password))
		out = h.Sum(nil)
	}
	return out
}

func nowUTC() string {
	return time.Now().UTC().Format(time.RFC3339)
}
