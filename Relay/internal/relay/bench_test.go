package relay_test

import (
	"bytes"
	"context"
	"encoding/binary"
	"io"
	"net/http"
	"slices"
	"testing"
	"time"

	"loci-relay/internal/relay"
	"loci-relay/internal/ws"
)

// BenchmarkV3WebSocketMediaStream512KiB measures real TCP loopback throughput (MB/s)
// through loci-relay's alma-relay v3 WebSocket bridge with 512 KiB media chunks.
func BenchmarkV3WebSocketMediaStream512KiB(b *testing.B) {
	benchmarkV3WebSocketMedia(b, 512*1024)
}

// BenchmarkV3WebSocketNoiseChunk64KiB measures real TCP loopback throughput (MB/s)
// through loci-relay's alma-relay v3 WebSocket bridge with 64 KiB Noise transport chunks.
func BenchmarkV3WebSocketNoiseChunk64KiB(b *testing.B) {
	benchmarkV3WebSocketMedia(b, 64*1024)
}

func benchmarkV3WebSocketMedia(b *testing.B, chunkSize int) {
	_, _, wsBase := startTestRelay(b, relay.Config{StreamWindow: 32 << 20})
	const token = "bench-v3-media-token"

	agent, _ := dialRegisteredAgent(b, wsBase, token, "", 3)
	defer agent.CloseNow()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	client, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", http.Header{"X-Loci-Lane": []string{"data"}}, ws.Options{})
	if err != nil {
		b.Fatal(err)
	}
	defer client.CloseNow()

	_, wopenBuf, err := agent.ReadMessage()
	if err != nil {
		b.Fatal(err)
	}
	wo, _ := relay.ParseAgentJSON(wopenBuf.Data)
	wopenBuf.Release()
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+wo.ID+`"}`), 2*time.Second)

	// Drain v3 acks asynchronously on agent so agent can stream continuously like RelayAgent.swift.
	agentDone := make(chan struct{})
	go func() {
		defer close(agentDone)
		for {
			_, ab, err := agent.ReadMessage()
			if err != nil {
				return
			}
			ab.Release()
		}
	}()

	var pref [16]byte
	pn := relay.EncodeBinaryPrefix(pref[:], relay.BinarySocketBinary, wo.ID)
	frame := make([]byte, pn+chunkSize)
	copy(frame, pref[:pn])
	for i := pn; i < len(frame); i++ {
		frame[i] = byte(i)
	}

	b.SetBytes(int64(chunkSize))
	b.ReportAllocs()
	b.ResetTimer()

	errCh := make(chan error, 1)
	go func() {
		for range b.N {
			if err := agent.WriteMessage(ws.OpBinary, frame, 10*time.Second); err != nil {
				errCh <- err
				return
			}
		}
		errCh <- nil
	}()

	for range b.N {
		_, cbuf, err := client.ReadMessage()
		if err != nil {
			b.Fatal(err)
		}
		if len(cbuf.Data) != chunkSize {
			cbuf.Release()
			b.Fatalf("short chunk %d != %d", len(cbuf.Data), chunkSize)
		}
		cbuf.Release()
	}
	if err := <-errCh; err != nil {
		b.Fatal(err)
	}
	b.StopTimer()
	_ = agent.CloseNow()
	<-agentDone
}

// BenchmarkRawLociStreamSplice512KiB measures zero-masking raw TCP pipe throughput (MB/s & GB/s)
// over `Upgrade: loci-stream/1`.
func BenchmarkRawLociStreamSplice512KiB(b *testing.B) {
	const token = "bench-raw-stream-token"
	th := relay.TokenHash(token)

	_, ts, _ := startTestRelay(b, relay.Config{})
	addr := ts.Listener.Addr().String()

	hostConn, hostBR, _, _, err := dialRawLociStream(addr, "/stream/agent?th="+th, "")
	if err != nil {
		b.Fatal(err)
	}
	defer hostConn.Close()

	ready := make(chan error, 1)
	go func() {
		for {
			c, err := hostBR.ReadByte()
			if err != nil {
				ready <- err
				return
			}
			if c == relay.StreamByteHeartbeat {
				continue
			}
			break
		}
		var lb [2]byte
		if _, err := io.ReadFull(hostBR, lb[:]); err != nil {
			ready <- err
			return
		}
		skip := make([]byte, binary.BigEndian.Uint16(lb[:]))
		_, err := io.ReadFull(hostBR, skip)
		ready <- err
	}()

	clientConn, clientBR, _, _, err := dialRawLociStream(addr, "/stream/c/"+token+"/__loci__", "")
	if err != nil {
		b.Fatal(err)
	}
	defer clientConn.Close()
	if err := <-ready; err != nil {
		b.Fatal(err)
	}

	const chunkSize = 512 * 1024
	sendBuf := bytes.Repeat([]byte{0x7E}, chunkSize)
	recvBuf := make([]byte, chunkSize)

	b.SetBytes(chunkSize)
	b.ReportAllocs()
	b.ResetTimer()

	errCh := make(chan error, 1)
	go func() {
		for range b.N {
			if _, err := hostConn.Write(sendBuf); err != nil {
				errCh <- err
				return
			}
		}
		errCh <- nil
	}()

	for range b.N {
		if _, err := io.ReadFull(clientBR, recvBuf); err != nil {
			b.Fatal(err)
		}
	}
	if err := <-errCh; err != nil {
		b.Fatal(err)
	}
	b.StopTimer()
}

// BenchmarkForwardingRoundTripLatency measures end-to-end Client -> Relay -> Agent -> Relay -> Client
// RPC round-trip latency and reports p50 and p99 microseconds.
func BenchmarkForwardingRoundTripLatency(b *testing.B) {
	_, _, wsBase := startTestRelay(b, relay.Config{StreamWindow: 16 << 20})
	const token = "bench-rtt-token"

	agent, _ := dialRegisteredAgent(b, wsBase, token, "", 3)
	defer agent.CloseNow()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	client, _, err := ws.Dial(ctx, wsBase+"/c/"+token+"/__loci__", http.Header{"X-Loci-Lane": []string{"control"}}, ws.Options{})
	if err != nil {
		b.Fatal(err)
	}
	defer client.CloseNow()

	_, wopenBuf, err := agent.ReadMessage()
	if err != nil {
		b.Fatal(err)
	}
	wo, _ := relay.ParseAgentJSON(wopenBuf.Data)
	wopenBuf.Release()
	_ = agent.WriteMessage(ws.OpText, []byte(`{"t":"wopened","id":"`+wo.ID+`"}`), 2*time.Second)

	go func() {
		var pref [16]byte
		for {
			op, buf, err := agent.ReadMessage()
			if err != nil {
				return
			}
			if op == ws.OpBinary {
				kind, id, payload, ok := relay.ParseAgentBinary(buf.Data)
				if ok && kind == relay.BinarySocketBinary {
					pn := relay.EncodeBinaryPrefix(pref[:], relay.BinarySocketBinary, id)
					echo := make([]byte, pn+len(payload))
					copy(echo, pref[:pn])
					copy(echo[pn:], payload)
					_ = agent.WriteMessage(ws.OpBinary, echo, 2*time.Second)
				}
			}
			buf.Release()
		}
	}()

	payload := bytes.Repeat([]byte{0x55}, 128)
	samples := make([]time.Duration, 0, b.N)

	b.ResetTimer()
	for range b.N {
		t0 := time.Now()
		if err := client.WriteMessage(ws.OpBinary, payload, 2*time.Second); err != nil {
			b.Fatal(err)
		}
		_, rbuf, err := client.ReadMessage()
		if err != nil {
			b.Fatal(err)
		}
		rbuf.Release()
		samples = append(samples, time.Since(t0))
	}
	b.StopTimer()

	if len(samples) > 0 {
		slices.Sort(samples)
		p50 := samples[len(samples)/2]
		p99 := samples[(len(samples)*99)/100]
		b.ReportMetric(float64(p50.Microseconds()), "p50_rtt_us")
		b.ReportMetric(float64(p99.Microseconds()), "p99_rtt_us")
		// One-way relay hop is ~1/2 of full client->relay->agent->relay->client round trip.
		b.ReportMetric(float64(p50.Microseconds())/2.0, "p50_hop_us")
		b.ReportMetric(float64(p99.Microseconds())/2.0, "p99_hop_us")
	}
}
