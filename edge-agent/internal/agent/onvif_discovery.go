package agent

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/xml"
	"fmt"
	"net"
	"net/url"
	"strings"
	"time"
)

type ONVIFCandidate struct {
	EndpointRef string   `json:"endpointRef,omitempty"`
	XAddrs      []string `json:"xaddrs"`
	Types       []string `json:"types,omitempty"`
	Scopes      []string `json:"scopes,omitempty"`
	RemoteAddr  string   `json:"remoteAddr,omitempty"`
	Host        string   `json:"host,omitempty"`
	Port        string   `json:"port,omitempty"`
	Path        string   `json:"path,omitempty"`
}

type ONVIFDiscoverySnapshot struct {
	LastScanAt     string           `json:"lastScanAt,omitempty"`
	TimeoutSeconds int              `json:"timeoutSeconds,omitempty"`
	Candidates     []ONVIFCandidate `json:"candidates,omitempty"`
	Error          string           `json:"error,omitempty"`
}

func DiscoverONVIF(ctx context.Context, timeout time.Duration) ([]ONVIFCandidate, error) {
	if timeout <= 0 {
		timeout = 3 * time.Second
	}
	remote, err := net.ResolveUDPAddr("udp4", "239.255.255.250:3702")
	if err != nil {
		return nil, err
	}
	conn, err := net.ListenUDP("udp4", nil)
	if err != nil {
		return nil, err
	}
	defer conn.Close()

	if err := conn.SetDeadline(time.Now().Add(timeout)); err != nil {
		return nil, err
	}
	if _, err := conn.WriteToUDP([]byte(wsDiscoveryProbe()), remote); err != nil {
		return nil, err
	}

	done := make(chan struct{})
	go func() {
		select {
		case <-ctx.Done():
			_ = conn.Close()
		case <-done:
		}
	}()
	defer close(done)

	var out []ONVIFCandidate
	seen := map[string]bool{}
	buf := make([]byte, 64*1024)
	for {
		n, addr, err := conn.ReadFromUDP(buf)
		if err != nil {
			if ctx.Err() != nil {
				return out, ctx.Err()
			}
			if netErr, ok := err.(net.Error); ok && netErr.Timeout() {
				return out, nil
			}
			if len(out) > 0 {
				return out, nil
			}
			return out, err
		}
		candidates := parseONVIFDiscovery(buf[:n], addr.String())
		for _, candidate := range candidates {
			if !isONVIFCandidate(candidate) {
				continue
			}
			key := candidate.EndpointRef + "|" + strings.Join(candidate.XAddrs, " ")
			if key == "|" {
				key = candidate.RemoteAddr
			}
			if seen[key] {
				continue
			}
			seen[key] = true
			out = append(out, candidate)
		}
	}
}

func isONVIFCandidate(candidate ONVIFCandidate) bool {
	for _, value := range append(append([]string{}, candidate.Types...), candidate.Scopes...) {
		normalized := strings.ToLower(value)
		if strings.Contains(normalized, "onvif") || strings.Contains(normalized, "networkvideotransmitter") {
			return true
		}
	}
	for _, value := range candidate.XAddrs {
		normalized := strings.ToLower(value)
		if strings.Contains(normalized, "/onvif") {
			return true
		}
	}
	return false
}

func wsDiscoveryProbe() string {
	return fmt.Sprintf(`<?xml version="1.0" encoding="UTF-8"?>
<e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope"
  xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing"
  xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery"
  xmlns:dn="http://www.onvif.org/ver10/network/wsdl">
  <e:Header>
    <w:MessageID>uuid:%s</w:MessageID>
    <w:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To>
    <w:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</w:Action>
  </e:Header>
  <e:Body>
    <d:Probe>
      <d:Types>dn:NetworkVideoTransmitter</d:Types>
    </d:Probe>
  </e:Body>
</e:Envelope>`, randomUUID())
}

func randomUUID() string {
	var raw [16]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return fmt.Sprintf("%d", time.Now().UnixNano())
	}
	raw[6] = (raw[6] & 0x0f) | 0x40
	raw[8] = (raw[8] & 0x3f) | 0x80
	encoded := hex.EncodeToString(raw[:])
	return encoded[0:8] + "-" + encoded[8:12] + "-" + encoded[12:16] + "-" + encoded[16:20] + "-" + encoded[20:32]
}

func parseONVIFDiscovery(data []byte, remoteAddr string) []ONVIFCandidate {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	var current *ONVIFCandidate
	var out []ONVIFCandidate
	for {
		token, err := decoder.Token()
		if err != nil {
			break
		}
		start, ok := token.(xml.StartElement)
		if !ok {
			continue
		}
		switch start.Name.Local {
		case "ProbeMatch":
			if current != nil {
				out = append(out, enrichONVIFCandidate(*current))
			}
			current = &ONVIFCandidate{RemoteAddr: remoteAddr}
		case "Address":
			if current != nil && current.EndpointRef == "" {
				current.EndpointRef = strings.TrimSpace(readElementText(decoder, start))
			}
		case "XAddrs":
			if current != nil {
				current.XAddrs = splitFields(readElementText(decoder, start))
			}
		case "Types":
			if current != nil {
				current.Types = splitFields(readElementText(decoder, start))
			}
		case "Scopes":
			if current != nil {
				current.Scopes = splitFields(readElementText(decoder, start))
			}
		}
	}
	if current != nil {
		out = append(out, enrichONVIFCandidate(*current))
	}
	if len(out) == 0 {
		candidate := ONVIFCandidate{RemoteAddr: remoteAddr}
		if xaddrs := extractTagText(data, "XAddrs"); xaddrs != "" {
			candidate.XAddrs = splitFields(xaddrs)
			out = append(out, enrichONVIFCandidate(candidate))
		}
	}
	return out
}

func readElementText(decoder *xml.Decoder, start xml.StartElement) string {
	var value string
	if err := decoder.DecodeElement(&value, &start); err != nil {
		return ""
	}
	return value
}

func splitFields(value string) []string {
	fields := strings.Fields(strings.TrimSpace(value))
	out := make([]string, 0, len(fields))
	for _, field := range fields {
		if field != "" {
			out = append(out, field)
		}
	}
	return out
}

func enrichONVIFCandidate(candidate ONVIFCandidate) ONVIFCandidate {
	for _, raw := range candidate.XAddrs {
		parsed, err := url.Parse(raw)
		if err != nil || parsed.Host == "" {
			continue
		}
		candidate.Host = parsed.Hostname()
		candidate.Port = parsed.Port()
		if candidate.Port == "" {
			if parsed.Scheme == "https" {
				candidate.Port = "443"
			} else {
				candidate.Port = "80"
			}
		}
		candidate.Path = parsed.EscapedPath()
		if candidate.Path == "" {
			candidate.Path = "/onvif/device_service"
		}
		return candidate
	}
	return candidate
}

func extractTagText(data []byte, tag string) string {
	raw := string(data)
	open := "<" + tag + ">"
	close := "</" + tag + ">"
	start := strings.Index(raw, open)
	if start < 0 {
		return ""
	}
	start += len(open)
	end := strings.Index(raw[start:], close)
	if end < 0 {
		return ""
	}
	return raw[start : start+end]
}
