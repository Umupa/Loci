package relay_test

import (
	"bufio"
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"loci-relay/internal/relay"
	"loci-relay/internal/ws"
)

func startTestRelay(t testing.TB, cfg relay.Config) (*relay.Server, *httptest.Server, string) {
	t.Helper()
	if cfg.ConnectionsPerMinute == 0 {
		cfg.ConnectionsPerMinute = 100_000
	}
	if cfg.MaxPerAddress == 0 {
		cfg.MaxPerAddress = 4096
	}
	srv := relay.NewServer(cfg)
	ts := httptest.NewServer(srv)
	wsBase := "ws://" + ts.Listener.Addr().String()
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		srv.Shutdown(ctx)
		ts.Close()
	})
	return srv, ts, wsBase
}

func dialRegisteredAgent(t testing.TB, wsBase, token, key string, proto int) (*ws.Conn, relay.AgentJSONFrame) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	th := relay.TokenHash(token)
	pongReceived := make(chan struct{}, 1)
	c, _, err := ws.Dial(ctx, wsBase+"/agent?th="+th, nil, ws.Options{
		OnPong: func([]byte) {
			select {
			case pongReceived <- struct{}{}:
			default:
			}
		},
	})
	if err != nil {
		t.Fatalf("dial /agent: %v", err)
	}

	// Simulate Loci NetworkDialer.swift: send Ping and await Pong BEFORE sending register!
	if err := c.WriteControl(ws.OpPing, []byte("dial"), 2*time.Second); err != nil {
		c.CloseNow()
		t.Fatalf("ping /agent: %v", err)
	}

	regPayload, _ := json.Marshal(map[string]any{
		"t":         "register",
		"tokenHash": th,
		"proto":     proto,
		"name":      "Loci",
		"key":       key,
	})
	if err := c.WriteMessage(ws.OpText, regPayload, 2*time.Second); err != nil {
		c.CloseNow()
		t.Fatalf("send register: %v", err)
	}

	op, buf, err := c.ReadMessage()
	if err != nil {
		c.CloseNow()
		t.Fatalf("read registered: %v", err)
	}
	defer buf.Release()
	if op != ws.OpText {
		c.CloseNow()
		t.Fatalf("expected text frame, got opcode %d", op)
	}
	frame, ok := relay.ParseAgentJSON(buf.Data)
	if !ok {
		c.CloseNow()
		t.Fatalf("malformed agent JSON: %q", buf.Data)
	}
	select {
	case <-pongReceived:
	case <-time.After(time.Second):
		c.CloseNow()
		t.Fatal("NetworkDialer pre-register Ping was not answered with Pong")
	}
	return c, frame
}

func TestProtocolV3RegistrationAuthAndDisplacement(t *testing.T) {
	const secretKey = "lrk_test_secret_key_1234567890"
	_, ts, wsBase := startTestRelay(t, relay.Config{
		RegistrationKey: secretKey,
		StreamWindow:    16 << 20,
	})

	// 1. Offline token returns 502 Bad Gateway (required by NetworkDialer.swift -> SocketError.notOnRelay).
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	_, resp, err := ws.Dial(ctx, wsBase+"/c/unregistered-token/__loci__", nil, ws.Options{})
	if err == nil {
		t.Fatal("expected offline client dial to fail with 502")
	}
	if resp == nil || resp.StatusCode != http.StatusBadGateway {
		t.Fatalf("expected HTTP 502 Bad Gateway for offline Mac, got resp=%v err=%v", resp, err)
	}

	// 2. Wrong registration key is rejected with error frame + close code 4003 (AgentStop.keyRejected).
	badAgent, firstFrame := dialRegisteredAgent(t, wsBase, "mac-token-1", "wrong-key", 3)
	defer badAgent.CloseNow()
	if firstFrame.Type != "error" {
		t.Fatalf("expected error frame for bad key, got %+v", firstFrame)
	}
	_, buf, cerr := badAgent.ReadMessage()
	if cerr == nil {
		buf.Release()
		t.Fatal("expected close 4003")
	}
	var ce *ws.CloseError
	if !errors.As(cerr, &ce) || ce.Code != relay.CloseKeyRejected {
		t.Fatalf("expected close code 4003, got %v", cerr)
	}

	// 3. Malformed tokenHash is rejected with close code 4002 (AgentStop.badTokenHash).
	badTHConn, _, err := ws.Dial(ctx, wsBase+"/agent", nil, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer badTHConn.CloseNow()
	_ = badTHConn.WriteMessage(ws.OpText, []byte(`{"t":"register","tokenHash":"not-hex","proto":3,"key":"`+secretKey+`"}`), 2*time.Second)
	for {
		_, b, rerr := badTHConn.ReadMessage()
		if rerr != nil {
			if !errors.As(rerr, &ce) || ce.Code != relay.CloseBadTokenHash {
				t.Fatalf("expected close code 4002, got %v", rerr)
			}
			break
		}
		b.Release()
	}

	// 4. Valid v3 registration negotiates proto=3 and 16 MiB window.
	agent1, reg1 := dialRegisteredAgent(t, wsBase, "mac-token-1", secretKey, 3)
	defer agent1.CloseNow()
	if reg1.Type != "registered" || reg1.Proto != 3 || reg1.Window != 16<<20 {
		t.Fatalf("unexpected registered frame: %+v", reg1)
	}

	// Connect an active bridged client so we can verify displacement closes active bridges with 1012.
	client1, _, err := ws.Dial(ctx, wsBase+"/c/mac-token-1/__loci__", nil, ws.Options{})
	if err != nil {
		t.Fatalf("dial client1: %v", err)
	}
	defer client1.CloseNow()

	// Read wopen on agent1 and reply wopened.
	_, wopenBuf, err := agent1.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	wopen, _ := relay.ParseAgentJSON(wopenBuf.Data)
	wopenBuf.Release()
	if wopen.Type != "wopen" || wopen.Path != "/__loci__" {
		t.Fatalf("expected wopen /__loci__, got %+v", wopen)
	}
	_ = agent1.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+wopen.ID+`"}`), 2*time.Second)

	// 5. Second registration for the same token displaces agent1 with 4000 and closes client1 with 1012!
	agent2, reg2 := dialRegisteredAgent(t, wsBase, "mac-token-1", secretKey, 3)
	defer agent2.CloseNow()
	if reg2.Type != "registered" {
		t.Fatalf("agent2 register failed: %+v", reg2)
	}

	_, _, err1 := agent1.ReadMessage()
	if !errors.As(err1, &ce) || ce.Code != relay.CloseDisplaced {
		t.Fatalf("expected displaced agent1 to close with 4000, got %v", err1)
	}
	_, _, cerr1 := client1.ReadMessage()
	if !errors.As(cerr1, &ce) || ce.Code != ws.CloseServiceRestart {
		t.Fatalf("expected displaced client bridge to close with 1012, got %v", cerr1)
	}

	// 6. Verify /healthz exposes live stats without leaking token or key!
	hresp, err := http.Get(ts.URL + "/healthz")
	if err != nil {
		t.Fatal(err)
	}
	defer hresp.Body.Close()
	rawHealth, _ := io.ReadAll(hresp.Body)
	if bytes.Contains(rawHealth, []byte(secretKey)) || bytes.Contains(rawHealth, []byte("mac-token-1")) {
		t.Fatalf("/healthz leaked secret material: %s", rawHealth)
	}
	var report relay.HealthReport
	if err := json.Unmarshal(rawHealth, &report); err != nil || report.Status != "ok" || report.ActiveAgents != 1 {
		t.Fatalf("unexpected healthz report: %s (%v)", rawHealth, err)
	}
}

func TestEndToEndBridgingCloseSanitizationAndHTTP403(t *testing.T) {
	_, ts, wsBase := startTestRelay(t, relay.Config{StreamWindow: 1 << 20})
	const token = "loci-studio-route-token"

	agent, _ := dialRegisteredAgent(t, wsBase, token, "", 3)
	defer agent.CloseNow()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	// 1. Non-/__loci__ path rejected by agent with werr -> client sees close 1011.
	badClient, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__other__", nil, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer badClient.CloseNow()
	_, b, err := agent.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	wo, _ := relay.ParseAgentJSON(b.Data)
	b.Release()
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"werr","id":"`+wo.ID+`","message":"not served"}`), 2*time.Second)
	var ce *ws.CloseError
	if _, _, err := badClient.ReadMessage(); !errors.As(err, &ce) || ce.Code != ws.CloseInternalError {
		t.Fatalf("expected werr to close client with 1011, got %v", err)
	}

	// 2. Client sends pre-wopened handshake frame + query/header lane hints; query stripped from wopen.path!
	hdrs := http.Header{"X-Loci-Lane": []string{"control"}}
	client, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__?lane=control", hdrs, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer client.CloseNow()

	// Send Noise hello BEFORE agent sends wopened!
	hello := []byte("noise-ik-hello-before-wopened")
	if err := client.WriteMessage(ws.OpBinary, hello, 2*time.Second); err != nil {
		t.Fatal(err)
	}

	_, b2, err := agent.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	wo2, _ := relay.ParseAgentJSON(b2.Data)
	b2.Release()
	if wo2.Path != "/__loci__" {
		t.Fatalf("expected query string stripped from wopen.path, got %q", wo2.Path)
	}
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+wo2.ID+`"}`), 2*time.Second)

	// Agent receives queued binary frame [0x03][idLen][id][payload].
	op, binBuf, err := agent.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	kind, streamID, payload, ok := relay.ParseAgentBinary(binBuf.Data)
	if op != ws.OpBinary || !ok || kind != relay.BinarySocketBinary || streamID != wo2.ID || !bytes.Equal(payload, hello) {
		binBuf.Release()
		t.Fatalf("unexpected binary frame at agent: op=%d ok=%v kind=%d id=%q payload=%q", op, ok, kind, streamID, payload)
	}
	binBuf.Release()

	// Agent replies with binary frame -> client receives exact payload, agent receives v3 ack!
	reply := bytes.Repeat([]byte{0x42}, 32*1024)
	var pref [16]byte
	pn := relay.EncodeBinaryPrefix(pref[:], relay.BinarySocketBinary, wo2.ID)
	outFrame := append(pref[:pn], reply...)
	if err := agent.WriteMessage(ws.OpBinary, outFrame, 2*time.Second); err != nil {
		t.Fatal(err)
	}

	cop, cbuf, err := client.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	if cop != ws.OpBinary || !bytes.Equal(cbuf.Data, reply) {
		cbuf.Release()
		t.Fatalf("client received mismatched payload len=%d", len(cbuf.Data))
	}
	cbuf.Release()

	// Read v3 ack on agent.
	_, ackBuf, err := agent.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	ackFrame, _ := relay.ParseAgentJSON(ackBuf.Data)
	ackBuf.Release()
	if ackFrame.Type != "ack" || ackFrame.ID != wo2.ID || ackFrame.Bytes != len(reply) {
		t.Fatalf("expected ack for %d bytes, got %+v", len(reply), ackFrame)
	}

	// 3. Close code sanitization: 4100 (Greeting.hungUp) passes through verbatim; 1002 maps to 1000.
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wclose","id":"`+wo2.ID+`","code":4100}`), 2*time.Second)
	if _, _, err := client.ReadMessage(); !errors.As(err, &ce) || ce.Code != 4100 {
		t.Fatalf("expected 4100 preserved verbatim, got %v", err)
	}

	clientOld, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", nil, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer clientOld.CloseNow()
	_, b3, _ := agent.ReadMessage()
	wo3, _ := relay.ParseAgentJSON(b3.Data)
	b3.Release()
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+wo3.ID+`"}`), 2*time.Second)
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wclose","id":"`+wo3.ID+`","code":1002}`), 2*time.Second)
	if _, _, err := clientOld.ReadMessage(); !errors.As(err, &ce) || ce.Code != 1000 {
		t.Fatalf("expected 1002 sanitized to 1000 (IP-S18 olderMac detection), got %v", err)
	}

	// 4. Plain HTTP GET to /c/<token>/... forwards hreq and returns 403 from agent.
	go func() {
		_, hb, err := agent.ReadMessage()
		if err != nil {
			return
		}
		hf, _ := relay.ParseAgentJSON(hb.Data)
		hb.Release()
		if hf.Type == "hreq" {
			_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"hres","id":"`+hf.ID+`","status":403,"headers":{}}`), 2*time.Second)
			_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"hend","id":"`+hf.ID+`"}`), 2*time.Second)
		}
	}()
	plainResp, err := http.Get(ts.URL + "/c/" + token + "/")
	if err != nil {
		t.Fatal(err)
	}
	plainResp.Body.Close()
	if plainResp.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 Forbidden on plain HTTP request, got %d", plainResp.StatusCode)
	}
}

func TestControlLanePreemptsBulkMediaFloodWithoutHeadOfLineStall(t *testing.T) {
	_, _, wsBase := startTestRelay(t, relay.Config{StreamWindow: 16 << 20})
	const token = "priority-lane-mac"

	agent, _ := dialRegisteredAgent(t, wsBase, token, "", 3)
	defer agent.CloseNow()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	// Open 1 control lane client + 4 bulk data lane clients.
	ctrlClient, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", http.Header{"X-Loci-Lane": []string{"control"}}, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer ctrlClient.CloseNow()

	const numBulk = 4
	bulkClients := make([]*ws.Conn, numBulk)
	for i := range numBulk {
		c, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", http.Header{"X-Loci-Lane": []string{"data"}}, ws.Options{})
		if err != nil {
			t.Fatal(err)
		}
		defer c.CloseNow()
		bulkClients[i] = c
	}

	// Agent accepts all 5 streams and echoes control RPCs immediately while receiving 256 KiB media uploads.
	streamReady := make(chan struct{})
	var ctrlStreamID atomic.Value
	go func() {
		opened := 0
		for {
			op, buf, err := agent.ReadMessage()
			if err != nil {
				return
			}
			if op == ws.OpText {
				f, ok := relay.ParseAgentJSON(buf.Data)
				buf.Release()
				if ok && f.Type == "wopen" {
					if opened == 0 {
						ctrlStreamID.Store(f.ID)
					}
					_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+f.ID+`"}`), 2*time.Second)
					opened++
					if opened == 1+numBulk {
						close(streamReady)
					}
				}
				continue
			}
			kind, id, payload, ok := relay.ParseAgentBinary(buf.Data)
			if ok && kind == relay.BinarySocketBinary && len(payload) <= 256 {
				// Control RPC echo!
				var pref [16]byte
				pn := relay.EncodeBinaryPrefix(pref[:], relay.BinarySocketBinary, id)
				echo := make([]byte, pn+len(payload))
				copy(echo, pref[:pn])
				copy(echo[pn:], payload)
				_ = agent.WriteMessage(ws.OpBinary, echo, 2*time.Second)
			}
			buf.Release()
		}
	}()

	<-streamReady

	// Flood 4 bulk streams concurrently with 256 KiB chunks (total 32 MiB) while measuring 50 control RPC RTTs!
	stopFlood := make(chan struct{})
	var floodWG sync.WaitGroup
	chunk := bytes.Repeat([]byte{0xCD}, 256*1024)
	for i := range numBulk {
		floodWG.Add(1)
		go func(c *ws.Conn) {
			defer floodWG.Done()
			for range 32 {
				select {
				case <-stopFlood:
					return
				default:
				}
				if err := c.WriteMessage(ws.OpBinary, chunk, 5*time.Second); err != nil {
					return
				}
			}
		}(bulkClients[i])
	}

	const rpcCount = 50
	rtts := make([]time.Duration, 0, rpcCount)
	for i := range rpcCount {
		msg := fmt.Appendf(nil, "rpc-call-%03d", i)
		start := time.Now()
		if err := ctrlClient.WriteMessage(ws.OpBinary, msg, 2*time.Second); err != nil {
			t.Fatal(err)
		}
		_, rbuf, err := ctrlClient.ReadMessage()
		if err != nil {
			t.Fatal(err)
		}
		if !bytes.Equal(rbuf.Data, msg) {
			rbuf.Release()
			t.Fatalf("RPC echo mismatch: got %q want %q", rbuf.Data, msg)
		}
		rbuf.Release()
		rtts = append(rtts, time.Since(start))
	}
	close(stopFlood)
	floodWG.Wait()

	slices.Sort(rtts)
	p50 := rtts[len(rtts)/2]
	p99 := rtts[(len(rtts)*99)/100]
	t.Logf("Control RPC latency under 4x 256KiB bulk media flood: p50=%v, p99=%v", p50, p99)
	if p50 > 25*time.Millisecond {
		t.Fatalf("control lane p50 latency too high under bulk flood: %v", p50)
	}
}

func dialRawLociStream(addr, reqPath, key string) (net.Conn, *bufio.Reader, int, http.Header, error) {
	conn, err := net.DialTimeout("tcp", addr, 3*time.Second)
	if err != nil {
		return nil, nil, 0, nil, err
	}
	ws.TuneTCP(conn)
	var b strings.Builder
	b.WriteString("GET ")
	b.WriteString(reqPath)
	b.WriteString(" HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: loci-stream/1\r\n")
	if key != "" {
		b.WriteString("X-Relay-Key: ")
		b.WriteString(key)
		b.WriteString("\r\n")
	}
	b.WriteString("\r\n")
	if _, err := io.WriteString(conn, b.String()); err != nil {
		conn.Close()
		return nil, nil, 0, nil, err
	}
	br := bufio.NewReaderSize(conn, 64*1024)
	resp, err := http.ReadResponse(br, &http.Request{Method: http.MethodGet})
	if err != nil {
		conn.Close()
		return nil, nil, 0, nil, err
	}
	if resp.StatusCode != http.StatusSwitchingProtocols {
		resp.Body.Close()
		conn.Close()
		return nil, nil, resp.StatusCode, resp.Header, fmt.Errorf("status %d", resp.StatusCode)
	}
	return conn, br, resp.StatusCode, resp.Header, nil
}

func TestRawBinaryLociStreamSpliceAndFallback(t *testing.T) {
	const key = "lrk_stream_secret"
	const token = "loci-raw-stream-token"
	th := relay.TokenHash(token)

	_, ts, wsBase := startTestRelay(t, relay.Config{
		RegistrationKey:   key,
		KeepaliveInterval: 40 * time.Millisecond,
	})
	addr := ts.Listener.Addr().String()

	// 1. Offline host -> 502 Bad Gateway.
	_, _, code, _, err := dialRawLociStream(addr, "/stream/c/"+token+"/__loci__", "")
	if err == nil || code != http.StatusBadGateway {
		t.Fatalf("expected 502 when host offline, got code=%d err=%v", code, err)
	}

	// 2. Host registered ONLY on /agent (v3 WebSocket) -> 426 with X-Loci-Fallback: websocket!
	v3Agent, _ := dialRegisteredAgent(t, wsBase, token, key, 3)
	defer v3Agent.CloseNow()
	_, _, code, hdr, err := dialRawLociStream(addr, "/stream/c/"+token+"/__loci__", "")
	if err == nil || code != http.StatusUpgradeRequired || hdr.Get("X-Loci-Fallback") != "websocket" {
		t.Fatalf("expected 426 X-Loci-Fallback=websocket, got code=%d hdr=%v err=%v", code, hdr, err)
	}

	// 3. Park a pre-warmed /stream/agent socket, let it receive at least one 0x00 heartbeat, then stream 8 MiB!
	hostConn, hostBR, code, _, err := dialRawLociStream(addr, "/stream/agent?th="+th, key)
	if err != nil || code != http.StatusSwitchingProtocols {
		t.Fatalf("park /stream/agent failed: code=%d err=%v", code, err)
	}
	defer hostConn.Close()

	// Wait past keepalive interval so at least one 0x00 heartbeat arrives before match!
	time.Sleep(65 * time.Millisecond)

	const payloadSize = 8 << 20 // 8 MiB
	wantData := make([]byte, payloadSize)
	_, _ = rand.Read(wantData)
	wantHash := sha256.Sum256(wantData)

	hostErr := make(chan error, 1)
	go func() {
		// Consume 0x00 heartbeats until 0x01 match byte arrives.
		for {
			b, err := hostBR.ReadByte()
			if err != nil {
				hostErr <- err
				return
			}
			if b == relay.StreamByteHeartbeat {
				continue
			}
			if b != relay.StreamByteMatched {
				hostErr <- fmt.Errorf("unexpected stream byte 0x%02x", b)
				return
			}
			break
		}
		var lenBuf [2]byte
		if _, err := io.ReadFull(hostBR, lenBuf[:]); err != nil {
			hostErr <- err
			return
		}
		pBytes := make([]byte, binary.BigEndian.Uint16(lenBuf[:]))
		if _, err := io.ReadFull(hostBR, pBytes); err != nil {
			hostErr <- err
			return
		}
		if string(pBytes) != "/__loci__" {
			hostErr <- fmt.Errorf("unexpected matched path %q", pBytes)
			return
		}

		// Read request greeting from client and stream back 8 MiB raw binary media!
		greet := make([]byte, 12)
		if _, err := io.ReadFull(hostBR, greet); err != nil {
			hostErr <- err
			return
		}
		if string(greet) != "READ_8MB_NOW" {
			hostErr <- fmt.Errorf("unexpected client greeting %q", greet)
			return
		}
		_, err := hostConn.Write(wantData)
		hostErr <- err
	}()

	clientConn, clientBR, code, _, err := dialRawLociStream(addr, "/stream/c/"+token+"/__loci__", "")
	if err != nil || code != http.StatusSwitchingProtocols {
		t.Fatalf("client dial /stream/c/ failed: code=%d err=%v", code, err)
	}
	defer clientConn.Close()

	if _, err := clientConn.Write([]byte("READ_8MB_NOW")); err != nil {
		t.Fatal(err)
	}
	received := make([]byte, payloadSize)
	if _, err := io.ReadFull(clientBR, received); err != nil {
		t.Fatalf("client ReadFull 8 MiB: %v", err)
	}
	if err := <-hostErr; err != nil {
		t.Fatalf("host goroutine error: %v", err)
	}
	if sha256.Sum256(received) != wantHash {
		t.Fatal("SHA-256 mismatch across raw loci-stream/1 splice!")
	}
}

func TestHighConcurrencyMultiShardRaceSafety(t *testing.T) {
	srv, _, wsBase := startTestRelay(t, relay.Config{StreamWindow: 4 << 20})

	const numHosts = 12
	const clientsPerHost = 3
	var agentWG sync.WaitGroup
	var clientWG sync.WaitGroup
	agents := make([]*ws.Conn, 0, numHosts)

	for h := range numHosts {
		token := fmt.Sprintf("concurrent-mac-token-%03d", h)
		agent, _ := dialRegisteredAgent(t, wsBase, token, "", 3)
		agents = append(agents, agent)

		agentWG.Add(1)
		go func(a *ws.Conn) {
			defer agentWG.Done()
			for {
				op, buf, err := a.ReadMessage()
				if err != nil {
					return
				}
				if op == ws.OpText {
					f, ok := relay.ParseAgentJSON(buf.Data)
					buf.Release()
					if ok && f.Type == "wopen" {
						_ = a.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+f.ID+`"}`), 2*time.Second)
					}
					continue
				}
				kind, id, payload, ok := relay.ParseAgentBinary(buf.Data)
				if ok && kind == relay.BinarySocketBinary {
					var pref [16]byte
					pn := relay.EncodeBinaryPrefix(pref[:], relay.BinarySocketBinary, id)
					out := make([]byte, pn+len(payload))
					copy(out, pref[:pn])
					copy(out[pn:], payload)
					_ = a.WriteMessage(ws.OpBinary, out, 2*time.Second)
				}
				buf.Release()
			}
		}(agent)

		for c := range clientsPerHost {
			clientWG.Add(1)
			go func(tok string, cid int) {
				defer clientWG.Done()
				ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
				defer cancel()
				cl, _, err := ws.Dial(ctx, wsBase+"/c/"+tok+"/__loci__", nil, ws.Options{})
				if err != nil {
					t.Errorf("dial %s: %v", tok, err)
					return
				}
				defer cl.CloseNow()
				payload := bytes.Repeat([]byte{byte(cid + 1)}, 16*1024)
				for range 8 {
					if err := cl.WriteMessage(ws.OpBinary, payload, 2*time.Second); err != nil {
						t.Errorf("write: %v", err)
						return
					}
					_, rbuf, err := cl.ReadMessage()
					if err != nil {
						t.Errorf("read: %v", err)
						return
					}
					if !bytes.Equal(rbuf.Data, payload) {
						t.Errorf("echo mismatch")
					}
					rbuf.Release()
				}
				_ = cl.WriteClose(1000, nil, time.Second)
			}(token, c)
		}
	}

	clientWG.Wait()
	for _, a := range agents {
		_ = a.WriteClose(1000, nil, time.Second)
		_ = a.CloseNow()
	}
	agentWG.Wait()

	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		st := srv.Stats()
		if st.ActiveAgents == 0 && st.ActiveStreams == 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	st := srv.Stats()
	if st.ActiveAgents != 0 || st.ActiveStreams != 0 {
		t.Fatalf("expected 0 active agents/streams after teardown, got agents=%d streams=%d", st.ActiveAgents, st.ActiveStreams)
	}
}

func TestStalledClientDoesNotBlockSiblingStreamsOnSameAgent(t *testing.T) {
	// Small 64 KiB window; stalled client stops reading completely while agent sends 4 MiB to it,
	// verifying sibling client continues exchanging messages without head-of-line stall on the relay.
	_, _, wsBase := startTestRelay(t, relay.Config{StreamWindow: 64 * 1024})
	const token = "backpressure-isolation-mac"

	agent, _ := dialRegisteredAgent(t, wsBase, token, "", 3)
	defer agent.CloseNow()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	stalled, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", nil, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer stalled.CloseNow()

	_, b1, err := agent.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	woStalled, _ := relay.ParseAgentJSON(b1.Data)
	b1.Release()
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+woStalled.ID+`"}`), 2*time.Second)

	active, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", nil, ws.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer active.CloseNow()

	_, b2, err := agent.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	woActive, _ := relay.ParseAgentJSON(b2.Data)
	b2.Release()
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+woActive.ID+`"}`), 2*time.Second)

	// Send 1.5 MiB into stalled stream (without stalled client ever calling ReadMessage!)
	// while echoing 20 text messages on active stream!
	var pref [16]byte
	pnStalled := relay.EncodeBinaryPrefix(pref[:], relay.BinarySocketBinary, woStalled.ID)
	bigFrame := make([]byte, pnStalled+64*1024)
	copy(bigFrame, pref[:pnStalled])
	for range 24 {
		if err := agent.WriteMessage(ws.OpBinary, bigFrame, 2*time.Second); err != nil {
			t.Fatalf("agent write to stalled stream blocked or failed: %v", err)
		}
	}

	// Agent background loop echoes active stream frames and drains any acks.
	go func() {
		var p [16]byte
		for {
			op, buf, err := agent.ReadMessage()
			if err != nil {
				return
			}
			if op == ws.OpBinary {
				kind, id, payload, ok := relay.ParseAgentBinary(buf.Data)
				if ok && id == woActive.ID {
					pn := relay.EncodeBinaryPrefix(p[:], kind, id)
					out := make([]byte, pn+len(payload))
					copy(out, p[:pn])
					copy(out[pn:], payload)
					_ = agent.WriteMessage(ws.OpBinary, out, 2*time.Second)
				}
			}
			buf.Release()
		}
	}()

	for i := range 20 {
		msg := fmt.Appendf(nil, "healthy-msg-%d", i)
		if err := active.WriteMessage(ws.OpText, msg, 2*time.Second); err != nil {
			t.Fatalf("active write %d: %v", i, err)
		}
		op, rbuf, err := active.ReadMessage()
		if err != nil {
			t.Fatalf("active read %d: %v", i, err)
		}
		if op != ws.OpText || !bytes.Equal(rbuf.Data, msg) {
			rbuf.Release()
			t.Fatalf("active echo mismatch: got %q want %q", rbuf.Data, msg)
		}
		rbuf.Release()
	}
}
