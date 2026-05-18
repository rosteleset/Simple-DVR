package agent

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha1"
	"encoding/base64"
	"encoding/xml"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
)

type ONVIFTestResult struct {
	DeviceURL string              `json:"deviceUrl"`
	MediaURL  string              `json:"mediaUrl,omitempty"`
	EventsURL string              `json:"eventsUrl,omitempty"`
	Profiles  []ONVIFMediaProfile `json:"profiles,omitempty"`
}

type ONVIFMediaProfile struct {
	Token    string `json:"token,omitempty"`
	Name     string `json:"name,omitempty"`
	Encoding string `json:"encoding,omitempty"`
	Width    int    `json:"width,omitempty"`
	Height   int    `json:"height,omitempty"`
}

type ONVIFSnapshotURIResult struct {
	URI      string            `json:"uri"`
	MediaURL string            `json:"mediaUrl,omitempty"`
	Profile  ONVIFMediaProfile `json:"profile,omitempty"`
}

func TestONVIFCamera(ctx context.Context, camera CameraConfig) (ONVIFTestResult, error) {
	deviceURL := onvifDeviceURL(camera.ONVIF)
	if deviceURL == "" {
		return ONVIFTestResult{}, fmt.Errorf("ONVIF host is not configured")
	}
	client := &onvifSOAPClient{
		username: camera.ONVIF.Username,
		password: camera.ONVIF.Password,
		http: &http.Client{
			Timeout: 10 * time.Second,
		},
	}

	capabilitiesXML, err := client.call(ctx, deviceURL, "http://www.onvif.org/ver10/device/wsdl/GetCapabilities", `<tds:GetCapabilities><tds:Category>All</tds:Category></tds:GetCapabilities>`)
	if err != nil {
		return ONVIFTestResult{DeviceURL: deviceURL}, err
	}
	caps := parseONVIFCapabilities(capabilitiesXML)
	result := ONVIFTestResult{
		DeviceURL: deviceURL,
		MediaURL:  caps.MediaURL,
		EventsURL: caps.EventsURL,
	}
	if result.MediaURL == "" {
		return result, nil
	}
	profilesXML, err := client.call(ctx, result.MediaURL, "http://www.onvif.org/ver10/media/wsdl/GetProfiles", `<trt:GetProfiles/>`)
	if err != nil {
		return result, err
	}
	result.Profiles = parseONVIFProfiles(profilesXML)
	return result, nil
}

func GetONVIFSnapshotURI(ctx context.Context, camera CameraConfig) (ONVIFSnapshotURIResult, error) {
	deviceURL := onvifDeviceURL(camera.ONVIF)
	if deviceURL == "" {
		return ONVIFSnapshotURIResult{}, fmt.Errorf("ONVIF host is not configured")
	}
	client := &onvifSOAPClient{
		username: camera.ONVIF.Username,
		password: camera.ONVIF.Password,
		http:     &http.Client{Timeout: 5 * time.Second},
	}
	capabilitiesXML, err := client.call(ctx, deviceURL, "http://www.onvif.org/ver10/device/wsdl/GetCapabilities", `<tds:GetCapabilities><tds:Category>All</tds:Category></tds:GetCapabilities>`)
	if err != nil {
		return ONVIFSnapshotURIResult{}, err
	}
	caps := parseONVIFCapabilities(capabilitiesXML)
	if caps.MediaURL == "" {
		return ONVIFSnapshotURIResult{}, fmt.Errorf("ONVIF media endpoint not found")
	}
	profilesXML, err := client.call(ctx, caps.MediaURL, "http://www.onvif.org/ver10/media/wsdl/GetProfiles", `<trt:GetProfiles/>`)
	if err != nil {
		return ONVIFSnapshotURIResult{MediaURL: caps.MediaURL}, err
	}
	profiles := parseONVIFProfiles(profilesXML)
	profile := firstSnapshotProfile(profiles)
	if profile.Token == "" {
		return ONVIFSnapshotURIResult{MediaURL: caps.MediaURL}, fmt.Errorf("ONVIF media profile not found")
	}
	body := `<trt:GetSnapshotUri><trt:ProfileToken>` + xmlEscape(profile.Token) + `</trt:ProfileToken></trt:GetSnapshotUri>`
	snapshotXML, err := client.call(ctx, caps.MediaURL, "http://www.onvif.org/ver10/media/wsdl/GetSnapshotUri", body)
	if err != nil {
		return ONVIFSnapshotURIResult{MediaURL: caps.MediaURL, Profile: profile}, err
	}
	uri := parseONVIFSnapshotURI(snapshotXML)
	if uri == "" {
		return ONVIFSnapshotURIResult{MediaURL: caps.MediaURL, Profile: profile}, fmt.Errorf("ONVIF snapshot URI not found")
	}
	return ONVIFSnapshotURIResult{URI: uri, MediaURL: caps.MediaURL, Profile: profile}, nil
}

type onvifCapabilities struct {
	DeviceURL string
	MediaURL  string
	EventsURL string
}

type onvifSOAPClient struct {
	username string
	password string
	http     *http.Client
}

func (c *onvifSOAPClient) call(ctx context.Context, endpoint string, action string, body string) ([]byte, error) {
	return c.callWithHeader(ctx, endpoint, action, "", body)
}

func (c *onvifSOAPClient) callWithHeader(ctx context.Context, endpoint string, action string, extraHeader string, body string) ([]byte, error) {
	envelope := soapEnvelopeWithHeader(c.username, c.password, extraHeader, body)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, strings.NewReader(envelope))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", `application/soap+xml; charset=utf-8; action="`+action+`"`)
	req.Header.Set("User-Agent", "sesame-dvr-edge-agent")
	httpClient := c.http
	if httpClient == nil {
		httpClient = &http.Client{Timeout: 15 * time.Second}
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(resp.Body, 4*1024*1024))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("ONVIF SOAP %s failed: HTTP %d %s", actionName(action), resp.StatusCode, trimSOAPError(data))
	}
	if fault := parseSOAPFault(data); fault != "" {
		return nil, fmt.Errorf("ONVIF SOAP %s fault: %s", actionName(action), fault)
	}
	return data, nil
}

func onvifDeviceURL(cfg ONVIFConfig) string {
	if cfg.Host == "" {
		return ""
	}
	port := cfg.Port
	if port == 0 {
		port = 80
	}
	path := cfg.Path
	if path == "" {
		path = "/onvif/device_service"
	}
	if !strings.HasPrefix(path, "/") {
		path = "/" + path
	}
	return fmt.Sprintf("http://%s:%d%s", cfg.Host, port, path)
}

func soapEnvelope(username string, password string, body string) string {
	return soapEnvelopeWithHeader(username, password, "", body)
}

func soapEnvelopeWithHeader(username string, password string, extraHeader string, body string) string {
	return `<?xml version="1.0" encoding="UTF-8"?>` +
		`<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"` +
		` xmlns:tds="http://www.onvif.org/ver10/device/wsdl"` +
		` xmlns:trt="http://www.onvif.org/ver10/media/wsdl"` +
		` xmlns:tev="http://www.onvif.org/ver10/events/wsdl"` +
		` xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2"` +
		` xmlns:tns1="http://www.onvif.org/ver10/topics"` +
		` xmlns:wsa="http://www.w3.org/2005/08/addressing">` +
		`<s:Header>` + wsSecurityHeader(username, password) + extraHeader + `</s:Header>` +
		`<s:Body>` + body + `</s:Body>` +
		`</s:Envelope>`
}

func wsSecurityHeader(username string, password string) string {
	if username == "" {
		return ""
	}
	nonce := make([]byte, 16)
	_, _ = rand.Read(nonce)
	created := time.Now().UTC().Format(time.RFC3339)
	digest := sha1.New()
	digest.Write(nonce)
	digest.Write([]byte(created))
	digest.Write([]byte(password))
	passwordDigest := base64.StdEncoding.EncodeToString(digest.Sum(nil))
	nonceB64 := base64.StdEncoding.EncodeToString(nonce)
	return `<wsse:Security s:mustUnderstand="1"` +
		` xmlns:wsse="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd"` +
		` xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">` +
		`<wsse:UsernameToken>` +
		`<wsse:Username>` + xmlEscape(username) + `</wsse:Username>` +
		`<wsse:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">` + passwordDigest + `</wsse:Password>` +
		`<wsse:Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">` + nonceB64 + `</wsse:Nonce>` +
		`<wsu:Created>` + created + `</wsu:Created>` +
		`</wsse:UsernameToken>` +
		`</wsse:Security>`
}

func parseONVIFCapabilities(data []byte) onvifCapabilities {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	stack := []string{}
	var caps onvifCapabilities
	for {
		token, err := decoder.Token()
		if err != nil {
			break
		}
		switch item := token.(type) {
		case xml.StartElement:
			stack = append(stack, item.Name.Local)
			if item.Name.Local == "XAddr" {
				text := strings.TrimSpace(readElementText(decoder, item))
				parent := parentElement(stack)
				switch parent {
				case "Device":
					caps.DeviceURL = text
				case "Media":
					caps.MediaURL = text
				case "Events":
					caps.EventsURL = text
				}
				stack = popStack(stack)
			}
		case xml.EndElement:
			stack = popStack(stack)
		}
	}
	return caps
}

func parseONVIFProfiles(data []byte) []ONVIFMediaProfile {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	var profiles []ONVIFMediaProfile
	var current *ONVIFMediaProfile
	stack := []string{}
	for {
		token, err := decoder.Token()
		if err != nil {
			break
		}
		switch item := token.(type) {
		case xml.StartElement:
			stack = append(stack, item.Name.Local)
			if item.Name.Local == "Profiles" {
				profile := ONVIFMediaProfile{}
				for _, attr := range item.Attr {
					if attr.Name.Local == "token" {
						profile.Token = attr.Value
						break
					}
				}
				current = &profile
				continue
			}
			if current == nil {
				continue
			}
			switch item.Name.Local {
			case "Name":
				if parentElement(stack) == "Profiles" {
					current.Name = strings.TrimSpace(readElementText(decoder, item))
					stack = popStack(stack)
				}
			case "Encoding":
				if hasParent(stack, "VideoEncoderConfiguration") {
					current.Encoding = strings.TrimSpace(readElementText(decoder, item))
					stack = popStack(stack)
				}
			case "Width":
				if hasParent(stack, "Resolution") {
					current.Width = parseInt(strings.TrimSpace(readElementText(decoder, item)))
					stack = popStack(stack)
				}
			case "Height":
				if hasParent(stack, "Resolution") {
					current.Height = parseInt(strings.TrimSpace(readElementText(decoder, item)))
					stack = popStack(stack)
				}
			}
		case xml.EndElement:
			if item.Name.Local == "Profiles" && current != nil {
				profiles = append(profiles, *current)
				current = nil
			}
			stack = popStack(stack)
		}
	}
	return profiles
}

func firstSnapshotProfile(profiles []ONVIFMediaProfile) ONVIFMediaProfile {
	for _, profile := range profiles {
		if profile.Token != "" {
			return profile
		}
	}
	return ONVIFMediaProfile{}
}

func parseONVIFSnapshotURI(data []byte) string {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	for {
		token, err := decoder.Token()
		if err != nil {
			return ""
		}
		if start, ok := token.(xml.StartElement); ok && start.Name.Local == "Uri" {
			return strings.TrimSpace(readElementText(decoder, start))
		}
	}
}

func parentElement(stack []string) string {
	if len(stack) < 2 {
		return ""
	}
	return stack[len(stack)-2]
}

func hasParent(stack []string, name string) bool {
	for i := len(stack) - 2; i >= 0; i-- {
		if stack[i] == name {
			return true
		}
	}
	return false
}

func popStack(stack []string) []string {
	if len(stack) == 0 {
		return stack
	}
	return stack[:len(stack)-1]
}

func parseInt(raw string) int {
	value, _ := strconv.Atoi(raw)
	return value
}

func parseSOAPFault(data []byte) string {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	var inFault bool
	var parts []string
	for {
		token, err := decoder.Token()
		if err != nil {
			break
		}
		switch item := token.(type) {
		case xml.StartElement:
			if item.Name.Local == "Fault" {
				inFault = true
			}
			if inFault && (item.Name.Local == "Text" || item.Name.Local == "Reason" || item.Name.Local == "Subcode" || item.Name.Local == "Value") {
				text := strings.TrimSpace(readElementText(decoder, item))
				if text != "" {
					parts = append(parts, text)
				}
			}
		case xml.EndElement:
			if item.Name.Local == "Fault" {
				inFault = false
			}
		}
	}
	return strings.Join(parts, " ")
}

func trimSOAPError(data []byte) string {
	if fault := parseSOAPFault(data); fault != "" {
		return fault
	}
	text := strings.TrimSpace(string(data))
	if len(text) > 200 {
		text = text[:200]
	}
	return text
}

func actionName(action string) string {
	idx := strings.LastIndex(action, "/")
	if idx >= 0 && idx < len(action)-1 {
		return action[idx+1:]
	}
	return action
}

func xmlEscape(value string) string {
	var b strings.Builder
	_ = xml.EscapeText(&b, []byte(value))
	return b.String()
}
