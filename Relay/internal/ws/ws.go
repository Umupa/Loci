package ws

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/sha1"
	"crypto/tls"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode/utf8"

	"loci-relay/internal/pool"
)

const wsGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

// RFC 6455 opcodes.
const (
	OpContinuation byte = 0x0
	OpText         byte = 0x1
	OpBinary       byte = 0x2
	OpClose        byte = 0x8
	OpPing         byte = 0x9
	OpPong         byte = 0xA
)

// Standard and application WebSocket close codes.
const (
	CloseNormalClosure   = 1000
	CloseGoingAway       = 1001
	CloseProtocolError   = 1002
	CloseNoStatusRcvd    = 1005
	CloseAbnormalClosure = 1006
	CloseInvalidUTF8     = 1007
	CloseMessageTooBig   = 1009
	CloseInternalError   = 1011
	CloseServiceRestart  = 1012
)

var (
	ErrNotWebSocket  = errors.New("ws: not a websocket upgrade request")
	ErrMessageTooBig = errors.New("ws: message exceeds read limit")
	ErrProtocol      = errors.New("ws: protocol violation")
)

// CloseError reports the close code received from or sent to the peer.
type CloseError struct {
	Code   int
	Reason string
}

func (e *CloseError) Error() string {
	if e.Reason != "" {
		return fmt.Sprintf("ws: closed (%d: %s)", e.Code, e.Reason)
	}
	return fmt.Sprintf("ws: closed (%d)", e.Code)
}

// Options configure a WebSocket connection.
type Options struct {
	MaxMessageBytes int64
	ReadBufSize     int
	OnPing          func(payload []byte)
	OnPong          func(payload []byte)
}

// Conn is a low-overhead RFC 6455 WebSocket connection supporting pooled zero-alloc reads
// and scatter-gather writev writes. ReadMessage must be called from a single reader goroutine;
// write methods are serialized internally via writeMu (or used from a dedicated writer goroutine).
type Conn struct {
	raw        net.Conn
	isTCP      bool
	isClient   bool
	br         *bufio.Reader
	tlsBw      *bufio.Writer
	maxMsg     int64
	onPing     func([]byte)
	onPong     func([]byte)
	lastHeard  atomic.Int64
	closeSent  atomic.Bool
	closedRaw  atomic.Bool
	writeMu    sync.Mutex
	iovScratch net.Buffers
}

// IsUpgrade reports whether req is an HTTP/1.1 WebSocket upgrade request.
func IsUpgrade(req *http.Request) bool {
	return req.Method == http.MethodGet &&
		HeaderHasToken(req.Header, "Connection", "upgrade") &&
		strings.EqualFold(strings.TrimSpace(req.Header.Get("Upgrade")), "websocket")
}

// HeaderHasToken checks whether a comma-separated HTTP header contains token (case-insensitive).
func HeaderHasToken(h http.Header, key, token string) bool {
	for _, v := range h.Values(key) {
		for part := range strings.SplitSeq(v, ",") {
			if strings.EqualFold(strings.TrimSpace(part), token) {
				return true
			}
		}
	}
	return false
}

// TuneTCP enables TCP_NODELAY and TCP keepalive on raw TCP connections (including inside tls.Conn).
func TuneTCP(c net.Conn) *net.TCPConn {
	switch tc := c.(type) {
	case *net.TCPConn:
		_ = tc.SetNoDelay(true)
		_ = tc.SetKeepAlive(true)
		_ = tc.SetKeepAlivePeriod(30 * time.Second)
		return tc
	case *tls.Conn:
		if nc := tc.NetConn(); nc != nil {
			TuneTCP(nc)
		}
	}
	return nil
}

// Accept upgrades an HTTP request to a WebSocket connection without permessage-deflate.
func Accept(w http.ResponseWriter, req *http.Request, opts Options) (*Conn, error) {
	if !IsUpgrade(req) {
		http.Error(w, "Upgrade Required", http.StatusUpgradeRequired)
		return nil, ErrNotWebSocket
	}
	if strings.TrimSpace(req.Header.Get("Sec-WebSocket-Version")) != "13" {
		w.Header().Set("Sec-WebSocket-Version", "13")
		http.Error(w, "Unsupported WebSocket Version", http.StatusBadRequest)
		return nil, ErrNotWebSocket
	}
	key := strings.TrimSpace(req.Header.Get("Sec-WebSocket-Key"))
	if key == "" {
		http.Error(w, "Missing Sec-WebSocket-Key", http.StatusBadRequest)
		return nil, ErrNotWebSocket
	}
	hj, ok := w.(http.Hijacker)
	if !ok {
		http.Error(w, "Hijacking Unsupported", http.StatusInternalServerError)
		return nil, errors.New("ws: response writer does not support hijacking")
	}
	raw, brw, err := hj.Hijack()
	if err != nil {
		return nil, err
	}
	tcpConn := TuneTCP(raw)
	_ = raw.SetDeadline(time.Time{})

	acceptKey := computeAcceptKey(key)
	var resp [192]byte
	b := resp[:0]
	b = append(b, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: "...)
	b = append(b, acceptKey...)
	b = append(b, "\r\n\r\n"...)
	if _, err := raw.Write(b); err != nil {
		_ = raw.Close()
		return nil, err
	}

	return newConn(raw, brw.Reader, tcpConn != nil, false, opts), nil
}

// Dial opens a client WebSocket connection (ws:// or wss://). Used by tests, health probes, and benchmarks.
func Dial(ctx context.Context, rawURL string, headers http.Header, opts Options) (*Conn, *http.Response, error) {
	u, err := url.Parse(rawURL)
	if err != nil {
		return nil, nil, err
	}
	var isTLS bool
	switch u.Scheme {
	case "ws", "http":
		isTLS = false
	case "wss", "https":
		isTLS = true
	default:
		return nil, nil, fmt.Errorf("ws: unsupported scheme %q", u.Scheme)
	}
	host := u.Host
	if !strings.Contains(host, ":") {
		if isTLS {
			host += ":443"
		} else {
			host += ":80"
		}
	}

	var d net.Dialer
	raw, err := d.DialContext(ctx, "tcp", host)
	if err != nil {
		return nil, nil, err
	}
	tcpConn := TuneTCP(raw)
	if isTLS {
		serverName := u.Hostname()
		tlsConn := tls.Client(raw, &tls.Config{
			ServerName: serverName,
			MinVersion: tls.VersionTLS12,
		})
		if err := tlsConn.HandshakeContext(ctx); err != nil {
			_ = raw.Close()
			return nil, nil, err
		}
		raw = tlsConn
		tcpConn = nil
	}

	var nonce [16]byte
	if _, err := rand.Read(nonce[:]); err != nil {
		_ = raw.Close()
		return nil, nil, err
	}
	secKey := base64.StdEncoding.EncodeToString(nonce[:])

	reqURI := u.RequestURI()
	if reqURI == "" {
		reqURI = "/"
	}
	var reqBuf strings.Builder
	reqBuf.Grow(256)
	reqBuf.WriteString("GET ")
	reqBuf.WriteString(reqURI)
	reqBuf.WriteString(" HTTP/1.1\r\nHost: ")
	reqBuf.WriteString(u.Host)
	reqBuf.WriteString("\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: ")
	reqBuf.WriteString(secKey)
	reqBuf.WriteString("\r\n")
	for k, vals := range headers {
		for _, v := range vals {
			reqBuf.WriteString(k)
			reqBuf.WriteString(": ")
			reqBuf.WriteString(v)
			reqBuf.WriteString("\r\n")
		}
	}
	reqBuf.WriteString("\r\n")

	if deadline, ok := ctx.Deadline(); ok {
		_ = raw.SetDeadline(deadline)
	}
	if _, err := io.WriteString(raw, reqBuf.String()); err != nil {
		_ = raw.Close()
		return nil, nil, err
	}
	brSize := opts.ReadBufSize
	if brSize <= 0 {
		brSize = 64 * 1024
	}
	br := bufio.NewReaderSize(raw, brSize)
	resp, err := http.ReadResponse(br, &http.Request{Method: http.MethodGet, URL: u})
	_ = raw.SetDeadline(time.Time{})
	if err != nil {
		_ = raw.Close()
		return nil, nil, err
	}
	if resp.StatusCode != http.StatusSwitchingProtocols {
		_ = resp.Body.Close()
		_ = raw.Close()
		return nil, resp, fmt.Errorf("ws: unexpected status %d", resp.StatusCode)
	}
	if resp.Header.Get("Sec-WebSocket-Accept") != computeAcceptKey(secKey) {
		_ = raw.Close()
		return nil, resp, errors.New("ws: invalid Sec-WebSocket-Accept")
	}
	return newConn(raw, br, tcpConn != nil, true, opts), resp, nil
}

func newConn(raw net.Conn, existingBR *bufio.Reader, isTCP, isClient bool, opts Options) *Conn {
	maxMsg := opts.MaxMessageBytes
	if maxMsg <= 0 {
		maxMsg = 32 << 20 // 32 MiB default matching Loci NetworkDialer.swift
	}
	readBuf := opts.ReadBufSize
	if readBuf <= 0 {
		readBuf = 64 * 1024
	}
	br := existingBR
	if br == nil || br.Size() < readBuf {
		if existingBR != nil && existingBR.Buffered() > 0 {
			// Preserve any bytes already buffered during HTTP upgrade.
			br = existingBR
		} else {
			br = bufio.NewReaderSize(raw, readBuf)
		}
	}
	var tlsBw *bufio.Writer
	if !isTCP {
		tlsBw = bufio.NewWriterSize(raw, 64*1024)
	}
	c := &Conn{
		raw:        raw,
		isTCP:      isTCP,
		isClient:   isClient,
		br:         br,
		tlsBw:      tlsBw,
		maxMsg:     maxMsg,
		onPing:     opts.OnPing,
		onPong:     opts.OnPong,
		iovScratch: make(net.Buffers, 0, 64),
	}
	c.lastHeard.Store(time.Now().UnixNano())
	return c
}

func computeAcceptKey(key string) string {
	h := sha1.New()
	_, _ = io.WriteString(h, key)
	_, _ = io.WriteString(h, wsGUID)
	var sum [sha1.Size]byte
	return base64.StdEncoding.EncodeToString(h.Sum(sum[:0]))
}

// LastHeardUnixNano returns the timestamp of the last frame (data, ping, or pong) read from the peer.
func (c *Conn) LastHeardUnixNano() int64 {
	return c.lastHeard.Load()
}

// MaskBytes applies RFC 6455 4-byte XOR masking in-place at 32 bytes per loop iteration.
func MaskBytes(b []byte, mask [4]byte) {
	if len(b) == 0 {
		return
	}
	m32 := binary.LittleEndian.Uint32(mask[:])
	if m32 == 0 {
		return
	}
	m64 := uint64(m32)<<32 | uint64(m32)
	i := 0
	for ; i+32 <= len(b); i += 32 {
		binary.LittleEndian.PutUint64(b[i:], binary.LittleEndian.Uint64(b[i:])^m64)
		binary.LittleEndian.PutUint64(b[i+8:], binary.LittleEndian.Uint64(b[i+8:])^m64)
		binary.LittleEndian.PutUint64(b[i+16:], binary.LittleEndian.Uint64(b[i+16:])^m64)
		binary.LittleEndian.PutUint64(b[i+24:], binary.LittleEndian.Uint64(b[i+24:])^m64)
	}
	for ; i+8 <= len(b); i += 8 {
		binary.LittleEndian.PutUint64(b[i:], binary.LittleEndian.Uint64(b[i:])^m64)
	}
	for ; i < len(b); i++ {
		b[i] ^= mask[i&3]
	}
}

// ReadMessage reads the next complete data message (OpText or OpBinary) into a pooled Buffer.
// Interleaved Ping, Pong, and Close control frames are processed transparently per RFC 6455 §5.4.
// Callers MUST call buf.Release() once done with the returned Buffer.
func (c *Conn) ReadMessage() (opcode byte, buf pool.Buffer, err error) {
	var (
		fragOp   byte
		fragData []byte
		hdr      [10]byte
	)

	for {
		if _, err := io.ReadFull(c.br, hdr[:2]); err != nil {
			return 0, pool.Buffer{}, err
		}
		c.lastHeard.Store(time.Now().UnixNano())

		b0, b1 := hdr[0], hdr[1]
		fin := (b0 & 0x80) != 0
		rsv := b0 & 0x70
		op := b0 & 0x0F
		masked := (b1 & 0x80) != 0
		length := int64(b1 & 0x7F)

		if rsv != 0 {
			_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
			return 0, pool.Buffer{}, ErrProtocol
		}
		// RFC 6455 §5.1: clients MUST mask frames sent to servers; servers MUST NOT mask frames sent to clients.
		if !c.isClient && !masked {
			_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
			return 0, pool.Buffer{}, ErrProtocol
		}
		if c.isClient && masked {
			_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
			return 0, pool.Buffer{}, ErrProtocol
		}

		isControl := (op & 0x08) != 0
		if isControl && (!fin || length > 125) {
			_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
			return 0, pool.Buffer{}, ErrProtocol
		}

		switch length {
		case 126:
			if _, err := io.ReadFull(c.br, hdr[:2]); err != nil {
				return 0, pool.Buffer{}, err
			}
			length = int64(binary.BigEndian.Uint16(hdr[:2]))
		case 127:
			if _, err := io.ReadFull(c.br, hdr[:8]); err != nil {
				return 0, pool.Buffer{}, err
			}
			u := binary.BigEndian.Uint64(hdr[:8])
			if u > uint64(c.maxMsg) || (u&(1<<63)) != 0 {
				_ = c.WriteClose(CloseMessageTooBig, nil, 2*time.Second)
				return 0, pool.Buffer{}, ErrMessageTooBig
			}
			length = int64(u)
		}

		if length > c.maxMsg || int64(len(fragData))+length > c.maxMsg {
			_ = c.WriteClose(CloseMessageTooBig, nil, 2*time.Second)
			return 0, pool.Buffer{}, ErrMessageTooBig
		}

		var maskKey [4]byte
		if masked {
			if _, err := io.ReadFull(c.br, maskKey[:]); err != nil {
				return 0, pool.Buffer{}, err
			}
		}

		if isControl {
			var ctrlBuf [125]byte
			payload := ctrlBuf[:length]
			if length > 0 {
				if _, err := io.ReadFull(c.br, payload); err != nil {
					return 0, pool.Buffer{}, err
				}
				if masked {
					MaskBytes(payload, maskKey)
				}
			}
			switch op {
			case OpPing:
				if c.onPing != nil {
					cp := make([]byte, len(payload))
					copy(cp, payload)
					c.onPing(cp)
				} else {
					_ = c.WriteControl(OpPong, payload, 5*time.Second)
				}
			case OpPong:
				if c.onPong != nil {
					c.onPong(payload)
				}
			case OpClose:
				code := CloseNoStatusRcvd
				var reason string
				if len(payload) == 1 {
					_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
					return 0, pool.Buffer{}, ErrProtocol
				}
				if len(payload) >= 2 {
					code = int(binary.BigEndian.Uint16(payload[:2]))
					if !validWireCloseCode(code) || !utf8.Valid(payload[2:]) {
						_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
						return 0, pool.Buffer{}, ErrProtocol
					}
					reason = string(payload[2:])
				}
				replyCode := code
				if replyCode == CloseNoStatusRcvd {
					replyCode = CloseNormalClosure
				}
				_ = c.WriteClose(replyCode, nil, 2*time.Second)
				return 0, pool.Buffer{}, &CloseError{Code: code, Reason: reason}
			default:
				_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
				return 0, pool.Buffer{}, ErrProtocol
			}
			continue
		}

		switch op {
		case OpText, OpBinary:
			if fragOp != 0 {
				_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
				return 0, pool.Buffer{}, ErrProtocol
			}
			// Zero-alloc single-frame fast path.
			if fin {
				b := pool.Get(int(length))
				if length > 0 {
					if _, err := io.ReadFull(c.br, b.Data); err != nil {
						b.Release()
						return 0, pool.Buffer{}, err
					}
					if masked {
						MaskBytes(b.Data, maskKey)
					}
				}
				return op, b, nil
			}
			fragOp = op
			fragData = make([]byte, int(length))
			if length > 0 {
				if _, err := io.ReadFull(c.br, fragData); err != nil {
					return 0, pool.Buffer{}, err
				}
				if masked {
					MaskBytes(fragData, maskKey)
				}
			}
		case OpContinuation:
			if fragOp == 0 {
				_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
				return 0, pool.Buffer{}, ErrProtocol
			}
			off := len(fragData)
			fragData = append(fragData, make([]byte, int(length))...)
			chunk := fragData[off:]
			if length > 0 {
				if _, err := io.ReadFull(c.br, chunk); err != nil {
					return 0, pool.Buffer{}, err
				}
				if masked {
					MaskBytes(chunk, maskKey)
				}
			}
			if fin {
				b := pool.CopyOf(fragData)
				return fragOp, b, nil
			}
		default:
			_ = c.WriteClose(CloseProtocolError, nil, 2*time.Second)
			return 0, pool.Buffer{}, ErrProtocol
		}
	}
}

func validWireCloseCode(code int) bool {
	switch {
	case code >= 3000 && code <= 4999:
		return true
	case code >= 1000 && code <= 1003:
		return true
	case code >= 1007 && code <= 1014:
		return true
	default:
		return false
	}
}

// EncodeHeader formats an RFC 6455 frame header into dst (must be >= 14 bytes) and returns the header length.
func EncodeHeader(dst []byte, opcode byte, payloadLen int, masked bool, maskKey [4]byte) int {
	dst[0] = 0x80 | (opcode & 0x0F)
	maskBit := byte(0)
	if masked {
		maskBit = 0x80
	}
	var n int
	switch {
	case payloadLen <= 125:
		dst[1] = maskBit | byte(payloadLen)
		n = 2
	case payloadLen <= 65535:
		dst[1] = maskBit | 126
		binary.BigEndian.PutUint16(dst[2:4], uint16(payloadLen))
		n = 4
	default:
		dst[1] = maskBit | 127
		binary.BigEndian.PutUint64(dst[2:10], uint64(payloadLen))
		n = 10
	}
	if masked {
		copy(dst[n:n+4], maskKey[:])
		n += 4
	}
	return n
}

// FrameItem describes one outbound WebSocket frame (with an optional prefix before payload for zero-copy AgentFrame wrapping).
type FrameItem struct {
	Opcode  byte
	Prefix  []byte
	Payload []byte
}

// WriteBatch writes one or more frames in a single coalesced writev syscall (on TCP) or single TLS flush.
func (c *Conn) WriteBatch(items []FrameItem, timeout time.Duration) error {
	if len(items) == 0 {
		return nil
	}
	c.writeMu.Lock()
	defer c.writeMu.Unlock()

	if timeout > 0 {
		_ = c.raw.SetWriteDeadline(time.Now().Add(timeout))
	} else {
		_ = c.raw.SetWriteDeadline(time.Time{})
	}

	if c.isClient {
		for _, it := range items {
			if err := c.writeClientMaskedLocked(it); err != nil {
				return err
			}
		}
		if c.tlsBw != nil {
			return c.tlsBw.Flush()
		}
		return nil
	}

	// Server path (MASK=0): zero payload copy scatter-gather I/O.
	var hdrs [32][10]byte
	if c.isTCP && len(items) <= len(hdrs) {
		iov := c.iovScratch[:0]
		for i, it := range items {
			total := len(it.Prefix) + len(it.Payload)
			hn := EncodeHeader(hdrs[i][:], it.Opcode, total, false, [4]byte{})
			iov = append(iov, hdrs[i][:hn])
			if len(it.Prefix) > 0 {
				iov = append(iov, it.Prefix)
			}
			if len(it.Payload) > 0 {
				iov = append(iov, it.Payload)
			}
		}
		_, err := iov.WriteTo(c.raw)
		clear(iov)
		c.iovScratch = iov[:0]
		return err
	}

	var hdr [10]byte
	w := io.Writer(c.raw)
	if c.tlsBw != nil {
		w = c.tlsBw
	}
	for _, it := range items {
		total := len(it.Prefix) + len(it.Payload)
		hn := EncodeHeader(hdr[:], it.Opcode, total, false, [4]byte{})
		if _, err := w.Write(hdr[:hn]); err != nil {
			return err
		}
		if len(it.Prefix) > 0 {
			if _, err := w.Write(it.Prefix); err != nil {
				return err
			}
		}
		if len(it.Payload) > 0 {
			if _, err := w.Write(it.Payload); err != nil {
				return err
			}
		}
	}
	if c.tlsBw != nil {
		return c.tlsBw.Flush()
	}
	return nil
}

func (c *Conn) writeClientMaskedLocked(it FrameItem) error {
	total := len(it.Prefix) + len(it.Payload)
	var maskKey [4]byte
	_, _ = rand.Read(maskKey[:])
	var hdr [14]byte
	hn := EncodeHeader(hdr[:], it.Opcode, total, true, maskKey)

	buf := pool.Get(total)
	defer buf.Release()
	n := copy(buf.Data, it.Prefix)
	copy(buf.Data[n:], it.Payload)
	MaskBytes(buf.Data, maskKey)

	if c.isTCP {
		iov := net.Buffers{hdr[:hn], buf.Data}
		_, err := iov.WriteTo(c.raw)
		return err
	}
	if _, err := c.tlsBw.Write(hdr[:hn]); err != nil {
		return err
	}
	_, err := c.tlsBw.Write(buf.Data)
	return err
}

// WriteMessage writes a single WebSocket data message.
func (c *Conn) WriteMessage(opcode byte, payload []byte, timeout time.Duration) error {
	var items [1]FrameItem
	items[0] = FrameItem{Opcode: opcode, Payload: payload}
	return c.WriteBatch(items[:], timeout)
}

// WriteControl sends a Ping, Pong, or Close control frame.
func (c *Conn) WriteControl(opcode byte, payload []byte, timeout time.Duration) error {
	if len(payload) > 125 {
		payload = payload[:125]
	}
	var items [1]FrameItem
	items[0] = FrameItem{Opcode: opcode, Payload: payload}
	return c.WriteBatch(items[:], timeout)
}

// WriteClose sends an RFC 6455 Close frame at most once with a 2-byte big-endian close code.
func (c *Conn) WriteClose(code int, reason []byte, timeout time.Duration) error {
	if !c.closeSent.CompareAndSwap(false, true) {
		return nil
	}
	var payload [125]byte
	n := 0
	if code > 0 && code != CloseNoStatusRcvd {
		binary.BigEndian.PutUint16(payload[:2], uint16(code))
		n = 2
		if len(reason) > 0 {
			n += copy(payload[2:], reason)
		}
	}
	return c.WriteControl(OpClose, payload[:n], timeout)
}

// CloseNow forcefully closes the underlying network socket immediately.
func (c *Conn) CloseNow() error {
	if !c.closedRaw.CompareAndSwap(false, true) {
		return nil
	}
	return c.raw.Close()
}
