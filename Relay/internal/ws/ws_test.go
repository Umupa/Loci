package ws_test

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"loci-relay/internal/ws"
)

func TestMaskBytesMatchesNaiveByteLoop(t *testing.T) {
	mask := [4]byte{0xA5, 0x3C, 0x91, 0xF0}
	for _, size := range []int{0, 1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 33, 63, 64, 127, 513, 4099} {
		orig := make([]byte, size)
		_, _ = rand.Read(orig)

		fast := bytes.Clone(orig)
		ws.MaskBytes(fast, mask)

		want := bytes.Clone(orig)
		for i := range want {
			want[i] ^= mask[i&3]
		}
		if !bytes.Equal(fast, want) {
			t.Fatalf("size %d: fast mask output disagrees with reference", size)
		}

		// Second application unmasks back to original.
		ws.MaskBytes(fast, mask)
		if !bytes.Equal(fast, orig) {
			t.Fatalf("size %d: round-trip unmask mismatch", size)
		}
	}
}

func TestFragmentedMessageWithInterleavedPing(t *testing.T) {
	pongCh := make(chan string, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		c, err := ws.Accept(w, r, ws.Options{MaxMessageBytes: 1 << 20})
		if err != nil {
			return
		}
		defer c.CloseNow()
		op, buf, err := c.ReadMessage()
		if err != nil {
			t.Errorf("server ReadMessage: %v", err)
			return
		}
		defer buf.Release()
		_ = c.WriteMessage(op, buf.Data, 5*time.Second)
	}))
	defer srv.Close()

	// Manually craft a 3-fragment masked client message with an interleaved Ping frame!
	raw, err := net.Dial("tcp", srv.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer raw.Close()

	req := "GET / HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
	if _, err := raw.Write([]byte(req)); err != nil {
		t.Fatal(err)
	}
	respBuf := make([]byte, 256)
	n, err := raw.Read(respBuf)
	if err != nil || !bytes.Contains(respBuf[:n], []byte("101 Switching Protocols")) {
		t.Fatalf("handshake failed: %v %q", err, respBuf[:n])
	}

	writeRawMaskedFrame := func(fin bool, op byte, payload []byte) {
		mask := [4]byte{1, 2, 3, 4}
		b0 := op
		if fin {
			b0 |= 0x80
		}
		var hdr []byte
		if len(payload) <= 125 {
			hdr = []byte{b0, 0x80 | byte(len(payload))}
		} else {
			hdr = []byte{b0, 0x80 | 126, 0, 0}
			binary.BigEndian.PutUint16(hdr[2:4], uint16(len(payload)))
		}
		hdr = append(hdr, mask[:]...)
		cp := bytes.Clone(payload)
		ws.MaskBytes(cp, mask)
		_, _ = raw.Write(append(hdr, cp...))
	}

	writeRawMaskedFrame(false, ws.OpBinary, []byte("hello "))
	writeRawMaskedFrame(true, ws.OpPing, []byte("hb42"))
	writeRawMaskedFrame(false, ws.OpContinuation, []byte("fragmented "))
	writeRawMaskedFrame(true, ws.OpContinuation, []byte("world!"))

	// Read Pong + echoed assembled binary message.
	gotBinary := false
	for !gotBinary {
		var h [2]byte
		if _, err := raw.Read(h[:]); err != nil {
			t.Fatal(err)
		}
		op := h[0] & 0x0F
		ln := int(h[1] & 0x7F)
		body := make([]byte, ln)
		if _, err := raw.Read(body); err != nil {
			t.Fatal(err)
		}
		switch op {
		case ws.OpPong:
			pongCh <- string(body)
		case ws.OpBinary:
			if string(body) != "hello fragmented world!" {
				t.Fatalf("unexpected assembled payload %q", body)
			}
			gotBinary = true
		}
	}

	select {
	case p := <-pongCh:
		if p != "hb42" {
			t.Fatalf("expected pong payload hb42, got %q", p)
		}
	default:
		t.Fatal("expected interleaved pong frame before/with assembled message")
	}
}

func TestOversizedFrameClosesWith1009(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		c, err := ws.Accept(w, r, ws.Options{MaxMessageBytes: 1024})
		if err != nil {
			return
		}
		defer c.CloseNow()
		_, buf, err := c.ReadMessage()
		if err == nil {
			buf.Release()
		}
	}))
	defer srv.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	client, _, err := ws.Dial(ctx, "ws://"+srv.Listener.Addr().String(), nil, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer client.CloseNow()

	big := make([]byte, 4096)
	_ = client.WriteMessage(ws.OpBinary, big, 2*time.Second)

	_, buf, err := client.ReadMessage()
	if err == nil {
		buf.Release()
		t.Fatal("expected CloseError 1009, got nil")
	}
	var ce *ws.CloseError
	if !errors.As(err, &ce) || ce.Code != ws.CloseMessageTooBig {
		t.Fatalf("expected CloseError 1009, got %v", err)
	}
}

func BenchmarkMaskBytes64KiB(b *testing.B) {
	data := make([]byte, 64*1024)
	mask := [4]byte{0x12, 0x34, 0x56, 0x78}
	b.SetBytes(int64(len(data)))
	b.ReportAllocs()
	for b.Loop() {
		ws.MaskBytes(data, mask)
	}
}
