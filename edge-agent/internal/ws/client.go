package ws

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/sha1"
	"crypto/tls"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"
)

const (
	OpcodeText   = 1
	OpcodeBinary = 2
	OpcodeClose  = 8
	OpcodePing   = 9
	OpcodePong   = 10
)

const acceptGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

type Conn struct {
	conn net.Conn
	br   *bufio.Reader
	mu   sync.Mutex
}

func Dial(ctx context.Context, rawURL string, headers http.Header) (*Conn, error) {
	parsed, err := url.Parse(rawURL)
	if err != nil {
		return nil, err
	}
	if parsed.Scheme != "ws" && parsed.Scheme != "wss" {
		return nil, fmt.Errorf("unsupported websocket scheme %q", parsed.Scheme)
	}
	host := parsed.Host
	if !strings.Contains(host, ":") {
		if parsed.Scheme == "wss" {
			host += ":443"
		} else {
			host += ":80"
		}
	}

	dialer := &net.Dialer{}
	rawConn, err := dialer.DialContext(ctx, "tcp", host)
	if err != nil {
		return nil, err
	}
	if parsed.Scheme == "wss" {
		tlsConn := tls.Client(rawConn, &tls.Config{ServerName: parsed.Hostname(), MinVersion: tls.VersionTLS12})
		if err := tlsConn.HandshakeContext(ctx); err != nil {
			rawConn.Close()
			return nil, err
		}
		rawConn = tlsConn
	}

	keyBytes := make([]byte, 16)
	if _, err := rand.Read(keyBytes); err != nil {
		rawConn.Close()
		return nil, err
	}
	key := base64.StdEncoding.EncodeToString(keyBytes)
	req := &http.Request{
		Method: "GET",
		URL:    parsed,
		Host:   parsed.Host,
		Header: make(http.Header),
	}
	if req.URL.Path == "" {
		req.URL.Path = "/"
	}
	req.Header.Set("Upgrade", "websocket")
	req.Header.Set("Connection", "Upgrade")
	req.Header.Set("Sec-WebSocket-Key", key)
	req.Header.Set("Sec-WebSocket-Version", "13")
	req.Header.Set("User-Agent", "sesame-dvr-edge-agent")
	for name, values := range headers {
		for _, value := range values {
			req.Header.Add(name, value)
		}
	}
	if err := req.Write(rawConn); err != nil {
		rawConn.Close()
		return nil, err
	}
	br := bufio.NewReader(rawConn)
	resp, err := http.ReadResponse(br, req)
	if err != nil {
		rawConn.Close()
		return nil, err
	}
	if resp.StatusCode != http.StatusSwitchingProtocols {
		_ = resp.Body.Close()
		rawConn.Close()
		return nil, fmt.Errorf("websocket upgrade failed: %s", resp.Status)
	}
	if !strings.EqualFold(resp.Header.Get("Upgrade"), "websocket") {
		_ = resp.Body.Close()
		rawConn.Close()
		return nil, fmt.Errorf("websocket upgrade missing response header")
	}
	if resp.Header.Get("Sec-WebSocket-Accept") != expectedAccept(key) {
		_ = resp.Body.Close()
		rawConn.Close()
		return nil, fmt.Errorf("websocket accept mismatch")
	}
	return &Conn{conn: rawConn, br: br}, nil
}

func expectedAccept(key string) string {
	sum := sha1.Sum([]byte(key + acceptGUID))
	return base64.StdEncoding.EncodeToString(sum[:])
}

func (c *Conn) Close() error {
	_ = c.WriteFrame(OpcodeClose, []byte{})
	return c.conn.Close()
}

func (c *Conn) SetReadDeadline(t time.Time) error {
	return c.conn.SetReadDeadline(t)
}

func (c *Conn) WriteJSON(value any) error {
	data, err := json.Marshal(value)
	if err != nil {
		return err
	}
	return c.WriteFrame(OpcodeText, data)
}

func (c *Conn) WriteFrame(opcode int, payload []byte) error {
	c.mu.Lock()
	defer c.mu.Unlock()

	header := []byte{0x80 | byte(opcode)}
	length := len(payload)
	switch {
	case length <= 125:
		header = append(header, 0x80|byte(length))
	case length <= 65535:
		header = append(header, 0x80|126, byte(length>>8), byte(length))
	default:
		header = append(header, 0x80|127)
		tmp := make([]byte, 8)
		binary.BigEndian.PutUint64(tmp, uint64(length))
		header = append(header, tmp...)
	}

	mask := make([]byte, 4)
	if _, err := rand.Read(mask); err != nil {
		return err
	}
	header = append(header, mask...)
	masked := make([]byte, length)
	for i := range payload {
		masked[i] = payload[i] ^ mask[i%4]
	}
	if _, err := c.conn.Write(header); err != nil {
		return err
	}
	_, err := c.conn.Write(masked)
	return err
}

func (c *Conn) ReadMessage() (int, []byte, error) {
	var fragments []byte
	fragmentOpcode := 0
	for {
		opcode, payload, fin, err := c.readFrame()
		if err != nil {
			return 0, nil, err
		}
		switch opcode {
		case OpcodeText, OpcodeBinary:
			if fin {
				return opcode, payload, nil
			}
			fragmentOpcode = opcode
			fragments = append(fragments[:0], payload...)
		case 0:
			if fragmentOpcode == 0 {
				return 0, nil, errors.New("unexpected continuation frame")
			}
			fragments = append(fragments, payload...)
			if fin {
				return fragmentOpcode, fragments, nil
			}
		case OpcodePing:
			_ = c.WriteFrame(OpcodePong, payload)
		case OpcodePong:
			continue
		case OpcodeClose:
			return OpcodeClose, payload, io.EOF
		default:
			continue
		}
	}
}

func (c *Conn) readFrame() (int, []byte, bool, error) {
	first, err := c.br.ReadByte()
	if err != nil {
		return 0, nil, false, err
	}
	second, err := c.br.ReadByte()
	if err != nil {
		return 0, nil, false, err
	}
	fin := first&0x80 != 0
	opcode := int(first & 0x0f)
	masked := second&0x80 != 0
	length := uint64(second & 0x7f)
	switch length {
	case 126:
		tmp := make([]byte, 2)
		if _, err := io.ReadFull(c.br, tmp); err != nil {
			return 0, nil, false, err
		}
		length = uint64(binary.BigEndian.Uint16(tmp))
	case 127:
		tmp := make([]byte, 8)
		if _, err := io.ReadFull(c.br, tmp); err != nil {
			return 0, nil, false, err
		}
		length = binary.BigEndian.Uint64(tmp)
	}
	if length > 64*1024*1024 {
		return 0, nil, false, fmt.Errorf("websocket frame too large: %d", length)
	}
	var mask [4]byte
	if masked {
		if _, err := io.ReadFull(c.br, mask[:]); err != nil {
			return 0, nil, false, err
		}
	}
	payload := make([]byte, length)
	if _, err := io.ReadFull(c.br, payload); err != nil {
		return 0, nil, false, err
	}
	if masked {
		for i := range payload {
			payload[i] ^= mask[i%4]
		}
	}
	return opcode, payload, fin, nil
}
