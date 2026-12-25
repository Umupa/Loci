package relay

import (
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"strconv"
)

const (
	// NewestProtocol is the alma-relay agent protocol version served by loci-relay.
	NewestProtocol = 3

	// DefaultStreamWindow is the per-stream credit window advertised in protocol 3 (16 MiB).
	// Raising this from alma-relay's 1 MiB default allows >100 MB/s single-stream throughput over 150ms WAN RTTs.
	DefaultStreamWindow = 16 << 20

	// UpgradeLociStream is the HTTP Upgrade protocol token for raw zero-masking TCP/TLS binary pipes.
	UpgradeLociStream = "loci-stream/1"
)

// Agent close codes expected by Loci's RelayAgent.swift (AgentFailure / AgentStop).
const (
	CloseDisplaced    = 4000
	CloseBadTokenHash = 4002
	CloseKeyRejected  = 4003
)

// BinaryKind tags protocol >= 2 binary frames on the /agent socket: [kind][idLen][id][payload].
const (
	BinaryResponseChunk byte = 1
	BinaryRequestBody   byte = 2
	BinarySocketBinary  byte = 3
	BinarySocketText    byte = 4
)

// Raw stream control prefix bytes sent by loci-relay to standby /stream/agent pipes.
const (
	StreamByteHeartbeat byte = 0x00
	StreamByteMatched   byte = 0x01
)

// SanitizeCloseCode implements alma-relay's client-facing close code rule (Relay.swift closeCodeSeen):
// only 1000 and application codes 3000..4999 pass through verbatim; everything else becomes 1000.
func SanitizeCloseCode(code int) int {
	if code == 1000 || (code >= 3000 && code <= 4999) {
		return code
	}
	return 1000
}

// IsValidTokenHash reports whether s is a 64-character lowercase hexadecimal SHA-256 digest.
func IsValidTokenHash(s string) bool {
	if len(s) != 64 {
		return false
	}
	for i := 0; i < 64; i++ {
		c := s[i]
		if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) {
			return false
		}
	}
	return true
}

// NormalizeTokenHash lowercases a 64-char hex string and reports whether it is valid hex.
func NormalizeTokenHash(s string) (string, bool) {
	if len(s) != 64 {
		return "", false
	}
	var buf [64]byte
	hasUpper := false
	for i := 0; i < 64; i++ {
		c := s[i]
		switch {
		case c >= '0' && c <= '9', c >= 'a' && c <= 'f':
			buf[i] = c
		case c >= 'A' && c <= 'F':
			buf[i] = c + ('a' - 'A')
			hasUpper = true
		default:
			return "", false
		}
	}
	if !hasUpper {
		return s, true
	}
	return string(buf[:]), true
}

// TokenHash computes the lowercase hex SHA-256 of a route token without keeping the token.
func TokenHash(token string) string {
	sum := sha256.Sum256([]byte(token))
	var out [64]byte
	hex.Encode(out[:], sum[:])
	return string(out[:])
}

// VerifyKey checks candidate against requiredKey in constant time.
// When requiredKey is empty, authentication is open and any candidate is accepted.
func VerifyKey(requiredKey, candidate string) bool {
	if requiredKey == "" {
		return true
	}
	if len(candidate) != len(requiredKey) {
		// Compare requiredKey against itself to burn proportional time without leaking length timing.
		_ = subtle.ConstantTimeCompare([]byte(requiredKey), []byte(requiredKey))
		return false
	}
	return subtle.ConstantTimeCompare([]byte(requiredKey), []byte(candidate)) == 1
}

// AgentJSONFrame represents JSON text frames exchanged on the /agent WebSocket.
type AgentJSONFrame struct {
	Type      string            `json:"t"`
	TokenHash string            `json:"tokenHash,omitempty"`
	Key       string            `json:"key,omitempty"`
	Proto     int               `json:"proto,omitempty"`
	Window    int               `json:"window,omitempty"`
	Name      string            `json:"name,omitempty"`
	ID        string            `json:"id,omitempty"`
	Path      string            `json:"path,omitempty"`
	Method    string            `json:"method,omitempty"`
	Status    int               `json:"status,omitempty"`
	Headers   map[string]string `json:"headers,omitempty"`
	Message   string            `json:"message,omitempty"`
	Text      *string           `json:"s,omitempty"`
	Base64    *string           `json:"b,omitempty"`
	Code      *int              `json:"code,omitempty"`
	Bytes     int               `json:"n,omitempty"`
}

// ParseAgentJSON parses a JSON text frame sent by an agent.
func ParseAgentJSON(data []byte) (AgentJSONFrame, bool) {
	var f AgentJSONFrame
	if err := json.Unmarshal(data, &f); err != nil || f.Type == "" {
		return AgentJSONFrame{}, false
	}
	return f, true
}

// ParseAgentBinary splits a protocol >= 2 binary frame [kind][idLen][id][payload] without copying payload.
func ParseAgentBinary(data []byte) (kind byte, id string, payload []byte, ok bool) {
	if len(data) < 2 {
		return 0, "", nil, false
	}
	idLen := int(data[1])
	if len(data) < 2+idLen || idLen == 0 {
		return 0, "", nil, false
	}
	return data[0], string(data[2 : 2+idLen]), data[2+idLen:], true
}

// EncodeBinaryPrefix writes [kind][idLen][id] into dst (must be >= 2+len(id), id <= 255 bytes) and returns prefix length.
func EncodeBinaryPrefix(dst []byte, kind byte, id string) int {
	n := len(id)
	if n > 255 {
		n = 255
	}
	dst[0] = kind
	dst[1] = byte(n)
	copy(dst[2:2+n], id[:n])
	return 2 + n
}

// FormatAck appends `{"t":"ack","id":"<id>","n":<bytes>}` without reflection or heap allocations when dst has capacity.
// Stream IDs generated by loci-relay are alphanumeric ("1", "2", ...), requiring no JSON escaping.
func FormatAck(dst []byte, id string, n int) []byte {
	dst = append(dst, `{"t":"ack","id":"`...)
	dst = append(dst, id...)
	dst = append(dst, `","n":`...)
	dst = strconv.AppendInt(dst, int64(n), 10)
	dst = append(dst, '}')
	return dst
}

// FormatRegistered builds `{"t":"registered","proto":<p>}` or `{"t":"registered","proto":<p>,"window":<w>}`.
func FormatRegistered(proto, window int) []byte {
	b := make([]byte, 0, 64)
	b = append(b, `{"t":"registered","proto":`...)
	b = strconv.AppendInt(b, int64(proto), 10)
	if proto >= 3 && window > 0 {
		b = append(b, `,"window":`...)
		b = strconv.AppendInt(b, int64(window), 10)
	}
	b = append(b, '}')
	return b
}

// FormatError builds `{"t":"error","message":...}`.
func FormatError(msg string) []byte {
	b, _ := json.Marshal(struct {
		T       string `json:"t"`
		Message string `json:"message"`
	}{T: "error", Message: msg})
	return b
}

// FormatWOpen builds `{"t":"wopen","id":"...","path":"..."}`.
func FormatWOpen(id, path string) []byte {
	b, _ := json.Marshal(struct {
		T    string `json:"t"`
		ID   string `json:"id"`
		Path string `json:"path"`
	}{T: "wopen", ID: id, Path: path})
	return b
}

// FormatWClose builds `{"t":"wclose","id":"...","code":...}`.
func FormatWClose(id string, code int) []byte {
	b := make([]byte, 0, 48)
	b = append(b, `{"t":"wclose","id":"`...)
	b = append(b, id...)
	b = append(b, `","code":`...)
	b = strconv.AppendInt(b, int64(code), 10)
	b = append(b, '}')
	return b
}

// FormatWMsgProto1 encodes a protocol-1 JSON wmsg fallback frame.
func FormatWMsgProto1(id string, isText bool, payload []byte) []byte {
	if isText {
		s := string(payload)
		b, _ := json.Marshal(struct {
			T  string `json:"t"`
			ID string `json:"id"`
			S  string `json:"s"`
		}{T: "wmsg", ID: id, S: s})
		return b
	}
	enc := base64.StdEncoding.EncodeToString(payload)
	b, _ := json.Marshal(struct {
		T  string `json:"t"`
		ID string `json:"id"`
		B  string `json:"b"`
	}{T: "wmsg", ID: id, B: enc})
	return b
}

// FormatHTTPRequest builds `{"t":"hreq","id":"...","method":"...","path":"...","headers":{}}`.
func FormatHTTPRequest(id, method, path string) []byte {
	b, _ := json.Marshal(struct {
		T       string            `json:"t"`
		ID      string            `json:"id"`
		Method  string            `json:"method"`
		Path    string            `json:"path"`
		Headers map[string]string `json:"headers"`
	}{T: "hreq", ID: id, Method: method, Path: path, Headers: map[string]string{}})
	return b
}
