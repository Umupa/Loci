package relay

import (
	"bufio"
	"context"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"loci-relay/internal/pool"
	"loci-relay/internal/ws"
)

const (
	defaultMaxMessageBytes = 32 << 20 // 32 MiB matching Loci NetworkDialer
	defaultMaxConnections  = 8192
	defaultMaxPerAddress   = 256
	defaultRatePerMinute   = 600
	defaultMaxStandbyPipes = 16
	defaultRegisterTimeout = 10 * time.Second
	defaultWriteTimeout    = 30 * time.Second
	defaultKeepalive       = 25 * time.Second

	maxPreOpenFrames = 64
	maxPreOpenBytes  = 512 << 10
	ctrlPriorityMax  = 16 // max consecutive high-priority frames before yielding 1 bulk slot
)

// Config configures a loci-relay Server. Zero fields use production defaults.
type Config struct {
	Version              string
	RegistrationKey      string
	StreamWindow         int
	MaxProtocol          int
	MaxMessageBytes      int64
	MaxConnections       int
	MaxPerAddress        int
	ConnectionsPerMinute int
	MaxStandbyPerHost    int
	RegisterTimeout      time.Duration
	WriteTimeout         time.Duration
	KeepaliveInterval    time.Duration
	ClientAddress        func(*http.Request) string
}

// HealthReport is serialized by GET /healthz. It never includes keys, tokens, hashes, or client IPs.
type HealthReport struct {
	Status             string   `json:"status"`
	Version            string   `json:"version"`
	Proto              int      `json:"proto"`
	Window             int      `json:"window"`
	Features           []string `json:"features"`
	ActiveAgents       int64    `json:"activeAgents"`
	ActiveStreams      int64    `json:"activeStreams"`
	ActiveDirectPipes  int64    `json:"activeDirectPipes"`
	StandbyDirectPipes int64    `json:"standbyDirectPipes"`
	BytesForwarded     uint64   `json:"bytesForwarded"`
	FramesForwarded    uint64   `json:"framesForwarded"`
	ControlFrames      uint64   `json:"controlFrames"`
	BulkFrames         uint64   `json:"bulkFrames"`
	AcksSent           uint64   `json:"acksSent"`
	PoolBorrows        uint64   `json:"poolBorrows"`
	PoolOversized      uint64   `json:"poolOversized"`
	UptimeSeconds      int64    `json:"uptimeSeconds"`
}

// Server implements alma-relay v1..v3 with two-lane priority scheduling plus raw binary loci-stream/1 splicing.
type Server struct {
	cfg       Config
	startedAt time.Time
	routes    *routingTable
	guard     *connGuard

	stopped            atomic.Bool
	totalConns         atomic.Int64
	activeAgents       atomic.Int64
	activeStreams      atomic.Int64
	activeDirectPipes  atomic.Int64
	standbyDirectPipes atomic.Int64
	bytesForwarded     atomic.Uint64
	framesForwarded    atomic.Uint64
	controlFrames      atomic.Uint64
	bulkFrames         atomic.Uint64
	acksSent           atomic.Uint64
	wg                 sync.WaitGroup
}

// NewServer constructs a loci-relay Server with defaults filled in.
func NewServer(cfg Config) *Server {
	if cfg.Version == "" {
		cfg.Version = "1.0.0"
	}
	if cfg.StreamWindow <= 0 {
		cfg.StreamWindow = DefaultStreamWindow
	}
	if cfg.MaxProtocol <= 0 || cfg.MaxProtocol > NewestProtocol {
		cfg.MaxProtocol = NewestProtocol
	}
	if cfg.MaxMessageBytes <= 0 {
		cfg.MaxMessageBytes = defaultMaxMessageBytes
	}
	if cfg.MaxConnections <= 0 {
		cfg.MaxConnections = defaultMaxConnections
	}
	if cfg.MaxPerAddress <= 0 {
		cfg.MaxPerAddress = defaultMaxPerAddress
	}
	if cfg.ConnectionsPerMinute <= 0 {
		cfg.ConnectionsPerMinute = defaultRatePerMinute
	}
	if cfg.MaxStandbyPerHost <= 0 {
		cfg.MaxStandbyPerHost = defaultMaxStandbyPipes
	}
	if cfg.RegisterTimeout <= 0 {
		cfg.RegisterTimeout = defaultRegisterTimeout
	}
	if cfg.WriteTimeout <= 0 {
		cfg.WriteTimeout = defaultWriteTimeout
	}
	if cfg.KeepaliveInterval <= 0 {
		cfg.KeepaliveInterval = defaultKeepalive
	}
	if cfg.ClientAddress == nil {
		cfg.ClientAddress = defaultClientAddress
	}
	return &Server{
		cfg:       cfg,
		startedAt: time.Now(),
		routes:    newRoutingTable(),
		guard:     newConnGuard(),
	}
}

func defaultClientAddress(req *http.Request) string {
	host, _, err := net.SplitHostPort(req.RemoteAddr)
	if err != nil {
		return req.RemoteAddr
	}
	return host
}

// Stats snapshots live server counters without exposing user tokens or keys.
func (s *Server) Stats() HealthReport {
	borrows, oversized := pool.Stats()
	return HealthReport{
		Status:             "ok",
		Version:            s.cfg.Version,
		Proto:              s.cfg.MaxProtocol,
		Window:             s.cfg.StreamWindow,
		Features:           []string{"alma-v3", "priority-lanes", UpgradeLociStream},
		ActiveAgents:       s.activeAgents.Load(),
		ActiveStreams:      s.activeStreams.Load(),
		ActiveDirectPipes:  s.activeDirectPipes.Load(),
		StandbyDirectPipes: s.standbyDirectPipes.Load(),
		BytesForwarded:     s.bytesForwarded.Load(),
		FramesForwarded:    s.framesForwarded.Load(),
		ControlFrames:      s.controlFrames.Load(),
		BulkFrames:         s.bulkFrames.Load(),
		AcksSent:           s.acksSent.Load(),
		PoolBorrows:        borrows,
		PoolOversized:      oversized,
		UptimeSeconds:      int64(time.Since(s.startedAt).Seconds()),
	}
}

// Shutdown closes all active agents, bridges, and direct pipes cleanly with 1001 Going Away.
func (s *Server) Shutdown(ctx context.Context) {
	s.stopped.Store(true)
	agents, pipes := s.routes.closeAll()
	for _, a := range agents {
		a.closeWith(ws.CloseGoingAway, ws.CloseGoingAway)
	}
	for _, p := range pipes {
		p.closeRaw()
	}
	done := make(chan struct{})
	go func() {
		s.wg.Wait()
		close(done)
	}()
	select {
	case <-done:
	case <-ctx.Done():
	}
}

// ServeHTTP dispatches /healthz, /ping, /agent, /c/<token>/..., /stream/agent, and /stream/c/<token>/...
func (s *Server) ServeHTTP(w http.ResponseWriter, req *http.Request) {
	path := req.URL.Path
	switch {
	case path == "/healthz" || path == "/v1":
		s.serveHealth(w, req)
	case path == "/ping" || path == "/v1/ping":
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.WriteHeader(http.StatusNoContent)
	case path == "/agent":
		s.handleAgent(w, req)
	case strings.HasPrefix(path, "/c/"):
		s.handleClient(w, req)
	case path == "/stream/agent":
		s.handleStreamAgent(w, req)
	case strings.HasPrefix(path, "/stream/c/"):
		s.handleStreamClient(w, req)
	default:
		http.NotFound(w, req)
	}
}

func (s *Server) serveHealth(w http.ResponseWriter, req *http.Request) {
	if req.Method != http.MethodGet && req.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	if req.Method == http.MethodHead {
		w.WriteHeader(http.StatusOK)
		return
	}
	body, _ := json.Marshal(s.Stats())
	_, _ = w.Write(body)
}

func (s *Server) acquireSlot(w http.ResponseWriter, req *http.Request) (addr string, ok bool) {
	if s.stopped.Load() {
		w.Header().Set("Retry-After", "5")
		http.Error(w, "Service Unavailable", http.StatusServiceUnavailable)
		return "", false
	}
	if int(s.totalConns.Add(1)) > s.cfg.MaxConnections {
		s.totalConns.Add(-1)
		w.Header().Set("Retry-After", "5")
		http.Error(w, "Service Unavailable", http.StatusServiceUnavailable)
		return "", false
	}
	addr = s.cfg.ClientAddress(req)
	if !s.guard.acquire(addr, s.cfg.MaxPerAddress, s.cfg.ConnectionsPerMinute) {
		s.totalConns.Add(-1)
		w.Header().Set("Retry-After", "5")
		http.Error(w, "Too Many Requests", http.StatusTooManyRequests)
		return "", false
	}
	return addr, true
}

func (s *Server) releaseSlot(addr string) {
	s.guard.release(addr)
	s.totalConns.Add(-1)
}

// outItem holds one frame queued to an agent or client writer goroutine.
// Ownership of buf belongs to the queue and is released immediately after WriteBatch.
type outItem struct {
	opcode  byte
	prefix  [16]byte
	prefLen uint8
	payload []byte
	buf     pool.Buffer
}

type agentSession struct {
	srv       *Server
	conn      *ws.Conn
	tokenHash string
	proto     int
	window    int

	urgentPong chan []byte
	ctrlOut    chan outItem
	bulkOut    chan outItem
	dead       chan struct{}
	writerDone chan struct{}
	closeOnce  sync.Once
	closeCode  atomic.Int32

	nextStream atomic.Uint64

	mu       sync.RWMutex
	ended    bool
	bridges  map[string]*streamBridge
	httpReqs map[string]*httpExchange
}

type httpExchange struct {
	resCh chan httpResult
}

type httpResult struct {
	status int
	body   []byte
}

func extractHeaderKey(h http.Header) string {
	if k := strings.TrimSpace(h.Get("X-Relay-Key")); k != "" {
		return k
	}
	if auth := strings.TrimSpace(h.Get("Authorization")); strings.HasPrefix(auth, "Bearer ") {
		return strings.TrimSpace(strings.TrimPrefix(auth, "Bearer "))
	}
	return ""
}

func (s *Server) handleAgent(w http.ResponseWriter, req *http.Request) {
	if !ws.IsUpgrade(req) {
		w.WriteHeader(http.StatusUpgradeRequired)
		return
	}
	addr, ok := s.acquireSlot(w, req)
	if !ok {
		return
	}
	defer s.releaseSlot(addr)

	queryTH := strings.TrimSpace(req.URL.Query().Get("th"))
	headerKey := extractHeaderKey(req.Header)

	a := &agentSession{
		srv:        s,
		urgentPong: make(chan []byte, 16),
		ctrlOut:    make(chan outItem, 1024),
		bulkOut:    make(chan outItem, 512),
		dead:       make(chan struct{}),
		writerDone: make(chan struct{}),
		bridges:    make(map[string]*streamBridge),
		httpReqs:   make(map[string]*httpExchange),
	}

	wsConn, err := ws.Accept(w, req, ws.Options{
		MaxMessageBytes: s.cfg.MaxMessageBytes,
		ReadBufSize:     pool.TierMedium,
		OnPing: func(payload []byte) {
			select {
			case a.urgentPong <- payload:
			case <-a.dead:
			default:
			}
		},
	})
	if err != nil {
		return
	}
	a.conn = wsConn

	s.wg.Add(1)
	defer s.wg.Done()

	go a.writeLoop()

	// Wait for the initial {"t":"register",...} frame while answering any NetworkDialer Ping frames via writeLoop.
	regTimer := time.AfterFunc(s.cfg.RegisterTimeout, func() {
		a.closeWith(ws.CloseProtocolError, ws.CloseServiceRestart)
		_ = wsConn.CloseNow()
	})
	op, firstBuf, err := wsConn.ReadMessage()
	regTimer.Stop()
	if err != nil {
		a.closeWith(ws.CloseNormalClosure, ws.CloseServiceRestart)
		<-a.writerDone
		return
	}
	if op != ws.OpText {
		firstBuf.Release()
		a.closeWith(ws.CloseProtocolError, ws.CloseServiceRestart)
		<-a.writerDone
		return
	}
	regFrame, ok := ParseAgentJSON(firstBuf.Data)
	firstBuf.Release()
	if !ok || regFrame.Type != "register" {
		a.closeWith(ws.CloseProtocolError, ws.CloseServiceRestart)
		<-a.writerDone
		return
	}

	normTH, validTH := NormalizeTokenHash(regFrame.TokenHash)
	if !validTH {
		a.sendControlBytes(ws.OpText, FormatError("bad tokenHash"))
		a.closeWith(CloseBadTokenHash, ws.CloseServiceRestart)
		<-a.writerDone
		return
	}
	if queryTH != "" {
		if normQ, okQ := NormalizeTokenHash(queryTH); !okQ || normQ != normTH {
			a.sendControlBytes(ws.OpText, FormatError("tokenHash mismatch"))
			a.closeWith(CloseBadTokenHash, ws.CloseServiceRestart)
			<-a.writerDone
			return
		}
	}

	candidateKey := regFrame.Key
	if candidateKey == "" {
		candidateKey = headerKey
	}
	if !VerifyKey(s.cfg.RegistrationKey, candidateKey) {
		a.sendControlBytes(ws.OpText, FormatError("bad key"))
		a.closeWith(CloseKeyRejected, ws.CloseServiceRestart)
		<-a.writerDone
		return
	}

	offered := regFrame.Proto
	if offered <= 0 {
		offered = 1
	}
	negotiated := min(offered, s.cfg.MaxProtocol)
	a.tokenHash = normTH
	a.proto = negotiated
	if negotiated >= 3 {
		a.window = s.cfg.StreamWindow
	}

	// Register synchronously BEFORE sending {"t":"registered"} so an immediate client dial never races 502.
	displaced := s.routes.registerAgent(normTH, a)
	s.activeAgents.Add(1)
	defer func() {
		s.routes.unregisterAgent(normTH, a)
		s.activeAgents.Add(-1)
	}()

	if displaced != nil && displaced != a {
		displaced.closeWith(CloseDisplaced, ws.CloseServiceRestart)
	}

	a.sendControlBytes(ws.OpText, FormatRegistered(a.proto, a.window))

	stopKA := make(chan struct{})
	go a.keepaliveLoop(stopKA)
	defer close(stopKA)

	a.readLoop()
	a.closeWith(ws.CloseAbnormalClosure, ws.CloseServiceRestart)
	<-a.writerDone
}

func (a *agentSession) keepaliveLoop(stop <-chan struct{}) {
	interval := a.srv.cfg.KeepaliveInterval
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	maxSilence := int64(interval * 3)
	for {
		select {
		case <-stop:
			return
		case <-a.dead:
			return
		case <-ticker.C:
			if time.Now().UnixNano()-a.conn.LastHeardUnixNano() > maxSilence {
				a.closeWith(ws.CloseGoingAway, ws.CloseServiceRestart)
				_ = a.conn.CloseNow()
				return
			}
			_ = a.conn.WriteControl(ws.OpPing, nil, a.srv.cfg.WriteTimeout)
		}
	}
}

func (a *agentSession) sendControlBytes(opcode byte, raw []byte) bool {
	buf := pool.CopyOf(raw)
	return a.enqueue(true, outItem{
		opcode:  opcode,
		payload: buf.Data,
		buf:     buf,
	})
}

func (a *agentSession) enqueue(highPrio bool, it outItem) bool {
	select {
	case <-a.dead:
		it.buf.Release()
		return false
	default:
	}
	ch := a.bulkOut
	if highPrio {
		ch = a.ctrlOut
	}
	select {
	case <-a.dead:
		it.buf.Release()
		return false
	case ch <- it:
		if highPrio {
			a.srv.controlFrames.Add(1)
		} else {
			a.srv.bulkFrames.Add(1)
		}
		return true
	}
}

// writeLoop implements strict two-lane priority scheduling with bounded fairness:
// urgent pongs go first, up to ctrlPriorityMax control frames preempt bulk frames,
// and adjacent ready frames are coalesced into a single writev batch.
func (a *agentSession) writeLoop() {
	defer func() {
		a.drainAndRelease()
		_ = a.conn.CloseNow()
		close(a.writerDone)
	}()

	var (
		batch   [24]ws.FrameItem
		toFree  [24]pool.Buffer
		ctrlRun int
		writeTO = a.srv.cfg.WriteTimeout
	)

	flush := func(n int) bool {
		if n == 0 {
			return true
		}
		err := a.conn.WriteBatch(batch[:n], writeTO)
		for i := range n {
			toFree[i].Release()
			batch[i] = ws.FrameItem{}
		}
		return err == nil
	}

	for {
		// 1. Always check urgent pongs first without blocking.
		select {
		case p := <-a.urgentPong:
			if err := a.conn.WriteControl(ws.OpPong, p, writeTO); err != nil {
				return
			}
			continue
		default:
		}

		// 2. Non-blocking check for high-priority control frames (unless yielding 1 slot after ctrlPriorityMax).
		var first outItem
		gotFirst := false
		if ctrlRun < ctrlPriorityMax {
			select {
			case first = <-a.ctrlOut:
				gotFirst = true
				ctrlRun++
			default:
			}
		} else {
			select {
			case first = <-a.bulkOut:
				gotFirst = true
				ctrlRun = 0
			default:
				ctrlRun = 0
			}
		}

		// 3. Blocking wait across all lanes when nothing was immediately ready.
		if !gotFirst {
			select {
			case <-a.dead:
				a.flushBeforeClose(writeTO)
				code := int(a.closeCode.Load())
				if code > 0 {
					_ = a.conn.WriteClose(code, nil, 2*time.Second)
				}
				return
			case p := <-a.urgentPong:
				if err := a.conn.WriteControl(ws.OpPong, p, writeTO); err != nil {
					return
				}
				continue
			case first = <-a.ctrlOut:
				ctrlRun = 1
			case first = <-a.bulkOut:
				ctrlRun = 0
			}
		}

		batch[0] = ws.FrameItem{
			Opcode:  first.opcode,
			Prefix:  first.prefix[:first.prefLen],
			Payload: first.payload,
		}
		toFree[0] = first.buf
		batchBytes := int(first.prefLen) + len(first.payload)
		count := 1

		// Opportunistically coalesce already-queued control frames (and bulk if under 128 KiB) into one writev.
		for count < len(batch) && batchBytes < 128*1024 {
			if ctrlRun < ctrlPriorityMax {
				select {
				case next := <-a.ctrlOut:
					ctrlRun++
					batch[count] = ws.FrameItem{
						Opcode:  next.opcode,
						Prefix:  next.prefix[:next.prefLen],
						Payload: next.payload,
					}
					toFree[count] = next.buf
					batchBytes += int(next.prefLen) + len(next.payload)
					count++
					continue
				default:
				}
			}
			// Only coalesce another bulk frame if no control frames are waiting.
			if len(a.ctrlOut) == 0 {
				select {
				case next := <-a.bulkOut:
					ctrlRun = 0
					batch[count] = ws.FrameItem{
						Opcode:  next.opcode,
						Prefix:  next.prefix[:next.prefLen],
						Payload: next.payload,
					}
					toFree[count] = next.buf
					batchBytes += int(next.prefLen) + len(next.payload)
					count++
					continue
				default:
				}
			}
			break
		}

		if !flush(count) {
			return
		}
	}
}

func (a *agentSession) flushBeforeClose(writeTO time.Duration) {
	// Flush remaining control frames (such as {"t":"error",...} before close code 4002/4003).
	for n := len(a.ctrlOut); n > 0; n-- {
		select {
		case it := <-a.ctrlOut:
			item := [1]ws.FrameItem{{
				Opcode:  it.opcode,
				Prefix:  it.prefix[:it.prefLen],
				Payload: it.payload,
			}}
			_ = a.conn.WriteBatch(item[:], writeTO)
			it.buf.Release()
		default:
			return
		}
	}
}

func (a *agentSession) drainAndRelease() {
	for {
		select {
		case it := <-a.ctrlOut:
			it.buf.Release()
		case it := <-a.bulkOut:
			it.buf.Release()
		default:
			return
		}
	}
}

func (a *agentSession) readLoop() {
	for {
		op, buf, err := a.conn.ReadMessage()
		if err != nil {
			return
		}
		switch op {
		case ws.OpBinary:
			a.handleBinaryFromAgent(buf)
		case ws.OpText:
			a.handleTextFromAgent(buf)
		default:
			buf.Release()
		}
	}
}

func (a *agentSession) handleBinaryFromAgent(buf pool.Buffer) {
	kind, id, payload, ok := ParseAgentBinary(buf.Data)
	if !ok {
		buf.Release()
		return
	}
	switch kind {
	case BinarySocketBinary, BinarySocketText:
		b := a.lookupBridge(id)
		if b == nil {
			buf.Release()
			return
		}
		wsOp := ws.OpBinary
		if kind == BinarySocketText {
			wsOp = ws.OpText
		}
		a.srv.bytesForwarded.Add(uint64(len(payload)))
		a.srv.framesForwarded.Add(1)
		// Zero-copy transfer: payload slices directly into buf.Data; bridge writer releases buf after writev!
		if !b.enqueueToClient(outItem{
			opcode:  wsOp,
			payload: payload,
			buf:     buf,
		}) {
			// Rogue peer exceeded per-stream safety buffer cap.
			b.closeClient(ws.CloseInternalError, true)
		}
	case BinaryResponseChunk:
		ex := a.lookupHTTP(id)
		if ex != nil {
			cp := make([]byte, len(payload))
			copy(cp, payload)
			select {
			case ex.resCh <- httpResult{status: 0, body: cp}:
			default:
			}
		}
		buf.Release()
	default:
		buf.Release()
	}
}

func (a *agentSession) handleTextFromAgent(buf pool.Buffer) {
	frame, ok := ParseAgentJSON(buf.Data)
	buf.Release()
	if !ok || frame.ID == "" {
		return
	}
	switch frame.Type {
	case "wopened":
		if b := a.lookupBridge(frame.ID); b != nil {
			b.markOpened()
		}
	case "werr":
		if b := a.removeBridge(frame.ID); b != nil {
			b.closeClient(ws.CloseInternalError, false)
		}
	case "wclose":
		if b := a.removeBridge(frame.ID); b != nil {
			code := 1000
			if frame.Code != nil {
				code = SanitizeCloseCode(*frame.Code)
			}
			b.closeClient(code, false)
		}
	case "wmsg":
		b := a.lookupBridge(frame.ID)
		if b == nil {
			return
		}
		var (
			wsOp byte
			raw  []byte
		)
		if frame.Text != nil {
			wsOp = ws.OpText
			raw = []byte(*frame.Text)
		} else if frame.Base64 != nil {
			decoded, err := base64.StdEncoding.DecodeString(*frame.Base64)
			if err != nil {
				return
			}
			wsOp = ws.OpBinary
			raw = decoded
		} else {
			return
		}
		a.srv.bytesForwarded.Add(uint64(len(raw)))
		a.srv.framesForwarded.Add(1)
		cp := pool.CopyOf(raw)
		if !b.enqueueToClient(outItem{opcode: wsOp, payload: cp.Data, buf: cp}) {
			b.closeClient(ws.CloseInternalError, true)
		}
	case "hres":
		if ex := a.lookupHTTP(frame.ID); ex != nil {
			status := frame.Status
			if status <= 0 {
				status = http.StatusBadGateway
			}
			select {
			case ex.resCh <- httpResult{status: status}:
			default:
			}
		}
	case "hend":
		if ex := a.removeHTTP(frame.ID); ex != nil {
			close(ex.resCh)
		}
	}
}

func (a *agentSession) lookupBridge(id string) *streamBridge {
	a.mu.RLock()
	b := a.bridges[id]
	a.mu.RUnlock()
	return b
}

func (a *agentSession) addBridge(b *streamBridge) bool {
	a.mu.Lock()
	if a.ended {
		a.mu.Unlock()
		return false
	}
	a.bridges[b.id] = b
	a.mu.Unlock()
	return true
}

func (a *agentSession) removeBridge(id string) *streamBridge {
	a.mu.Lock()
	b := a.bridges[id]
	delete(a.bridges, id)
	a.mu.Unlock()
	return b
}

func (a *agentSession) lookupHTTP(id string) *httpExchange {
	a.mu.RLock()
	ex := a.httpReqs[id]
	a.mu.RUnlock()
	return ex
}

func (a *agentSession) removeHTTP(id string) *httpExchange {
	a.mu.Lock()
	ex := a.httpReqs[id]
	delete(a.httpReqs, id)
	a.mu.Unlock()
	return ex
}

func (a *agentSession) closeWith(agentCode int, clientBridgeCode int) {
	a.closeOnce.Do(func() {
		a.closeCode.Store(int32(agentCode))
		close(a.dead)

		a.mu.Lock()
		a.ended = true
		bridges := make([]*streamBridge, 0, len(a.bridges))
		for id, b := range a.bridges {
			bridges = append(bridges, b)
			delete(a.bridges, id)
		}
		httpReqs := make([]*httpExchange, 0, len(a.httpReqs))
		for id, ex := range a.httpReqs {
			httpReqs = append(httpReqs, ex)
			delete(a.httpReqs, id)
		}
		a.mu.Unlock()

		for _, b := range bridges {
			b.closeClient(clientBridgeCode, false)
		}
		for _, ex := range httpReqs {
			close(ex.resCh)
		}
	})
}

// streamBridge pairs one client WebSocket on /c/<token>/... to a stream id inside an agentSession.
// Its outbound queue never blocks the agent reader goroutine, isolating slow clients strictly to their own socket.
type streamBridge struct {
	id           string
	agent        *agentSession
	clientConn   *ws.Conn
	forceControl bool
	forceBulk    bool
	maxBufBytes  int

	urgentPong chan []byte
	dead       chan struct{}
	writerDone chan struct{}
	closeOnce  sync.Once
	closeCode  atomic.Int32

	// Pre-wopened client->agent FIFO guard.
	openMu       sync.Mutex
	opened       bool
	openClosed   bool
	preOpen      []outItem
	preOpenBytes int

	// Non-blocking byte-budgeted agent->client ring queue.
	qMu     sync.Mutex
	qItems  []outItem
	qBytes  int
	qClosed bool
	qWake   chan struct{}
}

func parseClientRoute(urlPath string) (token string, subPath string, ok bool) {
	rest, found := strings.CutPrefix(urlPath, "/c/")
	if !found || rest == "" {
		return "", "", false
	}
	idx := strings.IndexByte(rest, '/')
	if idx < 0 {
		return rest, "/", true
	}
	if idx == 0 {
		return "", "", false
	}
	return rest[:idx], rest[idx:], true
}

func parseStreamClientRoute(urlPath string) (token string, subPath string, ok bool) {
	rest, found := strings.CutPrefix(urlPath, "/stream/c/")
	if !found || rest == "" {
		return "", "", false
	}
	idx := strings.IndexByte(rest, '/')
	if idx < 0 {
		return rest, "/", true
	}
	if idx == 0 {
		return "", "", false
	}
	return rest[:idx], rest[idx:], true
}

func classifyLane(req *http.Request) (forceControl, forceBulk bool) {
	lane := strings.ToLower(strings.TrimSpace(req.Header.Get("X-Loci-Lane")))
	if lane == "" {
		lane = strings.ToLower(strings.TrimSpace(req.URL.Query().Get("lane")))
	}
	switch lane {
	case "control":
		return true, false
	case "data", "bulk", "media":
		return false, true
	default:
		return false, false
	}
}

func (s *Server) handleClient(w http.ResponseWriter, req *http.Request) {
	token, subPath, ok := parseClientRoute(req.URL.Path)
	if !ok || token == "" {
		http.NotFound(w, req)
		return
	}
	hash := TokenHash(token)
	agent := s.routes.lookupAgent(hash)
	if agent == nil {
		// NetworkDialer.swift explicitly checks HTTP 502 to return SocketError.notOnRelay.
		http.Error(w, "Bad Gateway", http.StatusBadGateway)
		return
	}

	if !ws.IsUpgrade(req) {
		s.handlePlainHTTPThroughAgent(w, req, agent, subPath)
		return
	}

	addr, ok := s.acquireSlot(w, req)
	if !ok {
		return
	}
	defer s.releaseSlot(addr)

	id := strconv.FormatUint(agent.nextStream.Add(1), 10)
	forceCtrl, forceBulk := classifyLane(req)
	maxBuf := max(agent.window*2, 32<<20)
	if maxBuf < 4<<20 {
		maxBuf = 4 << 20
	}

	b := &streamBridge{
		id:           id,
		agent:        agent,
		forceControl: forceCtrl,
		forceBulk:    forceBulk,
		maxBufBytes:  maxBuf,
		urgentPong:   make(chan []byte, 16),
		dead:         make(chan struct{}),
		writerDone:   make(chan struct{}),
		qWake:        make(chan struct{}, 1),
	}

	wsConn, err := ws.Accept(w, req, ws.Options{
		MaxMessageBytes: s.cfg.MaxMessageBytes,
		ReadBufSize:     pool.TierMedium,
		OnPing: func(payload []byte) {
			select {
			case b.urgentPong <- payload:
			case <-b.dead:
			default:
			}
		},
	})
	if err != nil {
		return
	}
	b.clientConn = wsConn

	if !agent.addBridge(b) {
		_ = wsConn.WriteClose(ws.CloseServiceRestart, nil, 2*time.Second)
		_ = wsConn.CloseNow()
		return
	}

	s.activeStreams.Add(1)
	defer s.activeStreams.Add(-1)
	s.wg.Add(1)
	defer s.wg.Done()

	go b.writeLoop()

	// Strip query string from subPath so RelayAgent always sees exact "/__loci__".
	if !agent.sendControlBytes(ws.OpText, FormatWOpen(id, subPath)) {
		_ = agent.removeBridge(id)
		b.closeClient(ws.CloseServiceRestart, false)
		<-b.writerDone
		return
	}

	stopKA := make(chan struct{})
	go b.keepaliveLoop(stopKA)
	defer close(stopKA)

	clientCloseCode := b.readClientLoop()
	if agent.removeBridge(id) != nil {
		agent.sendControlBytes(ws.OpText, FormatWClose(id, clientCloseCode))
	}
	b.closeClient(clientCloseCode, false)
	<-b.writerDone
}

func (s *Server) handlePlainHTTPThroughAgent(w http.ResponseWriter, req *http.Request, agent *agentSession, subPath string) {
	id := "h" + strconv.FormatUint(agent.nextStream.Add(1), 10)
	ex := &httpExchange{resCh: make(chan httpResult, 8)}

	agent.mu.Lock()
	if agent.ended {
		agent.mu.Unlock()
		http.Error(w, "Bad Gateway", http.StatusBadGateway)
		return
	}
	agent.httpReqs[id] = ex
	agent.mu.Unlock()
	defer agent.removeHTTP(id)

	if !agent.sendControlBytes(ws.OpText, FormatHTTPRequest(id, req.Method, subPath)) {
		http.Error(w, "Bad Gateway", http.StatusBadGateway)
		return
	}

	ctx, cancel := context.WithTimeout(req.Context(), 10*time.Second)
	defer cancel()
	wroteHeader := false
	for {
		select {
		case <-ctx.Done():
			if !wroteHeader {
				http.Error(w, "Gateway Timeout", http.StatusGatewayTimeout)
			}
			return
		case res, open := <-ex.resCh:
			if !open {
				if !wroteHeader {
					w.WriteHeader(http.StatusBadGateway)
				}
				return
			}
			if res.status > 0 && !wroteHeader {
				w.WriteHeader(res.status)
				wroteHeader = true
			}
			if len(res.body) > 0 {
				if !wroteHeader {
					w.WriteHeader(http.StatusOK)
					wroteHeader = true
				}
				_, _ = w.Write(res.body)
			}
		}
	}
}

func (b *streamBridge) keepaliveLoop(stop <-chan struct{}) {
	interval := b.agent.srv.cfg.KeepaliveInterval
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	maxSilence := int64(interval * 3)
	for {
		select {
		case <-stop:
			return
		case <-b.dead:
			return
		case <-ticker.C:
			if time.Now().UnixNano()-b.clientConn.LastHeardUnixNano() > maxSilence {
				b.closeClient(ws.CloseGoingAway, true)
				_ = b.clientConn.CloseNow()
				return
			}
			_ = b.clientConn.WriteControl(ws.OpPing, nil, b.agent.srv.cfg.WriteTimeout)
		}
	}
}

func (b *streamBridge) isHighPriorityFrame(opcode byte, payloadLen int) bool {
	if b.forceControl {
		return true
	}
	if b.forceBulk {
		return false
	}
	return opcode == ws.OpText || payloadLen <= pool.TierSmall
}

func (b *streamBridge) forwardClientToAgent(opcode byte, buf pool.Buffer) bool {
	a := b.agent
	a.srv.bytesForwarded.Add(uint64(len(buf.Data)))
	a.srv.framesForwarded.Add(1)

	var it outItem
	highPrio := b.isHighPriorityFrame(opcode, len(buf.Data))
	if a.proto >= 2 {
		kind := BinarySocketBinary
		if opcode == ws.OpText {
			kind = BinarySocketText
		}
		it.opcode = ws.OpBinary
		it.prefLen = uint8(EncodeBinaryPrefix(it.prefix[:], kind, b.id))
		it.payload = buf.Data
		it.buf = buf
	} else {
		raw := FormatWMsgProto1(b.id, opcode == ws.OpText, buf.Data)
		buf.Release()
		cp := pool.CopyOf(raw)
		it.opcode = ws.OpText
		it.payload = cp.Data
		it.buf = cp
	}

	b.openMu.Lock()
	if b.openClosed {
		b.openMu.Unlock()
		it.buf.Release()
		return false
	}
	if !b.opened {
		if len(b.preOpen) >= maxPreOpenFrames || b.preOpenBytes+len(it.payload) > maxPreOpenBytes {
			b.openMu.Unlock()
			it.buf.Release()
			return false
		}
		b.preOpen = append(b.preOpen, it)
		b.preOpenBytes += len(it.payload)
		b.openMu.Unlock()
		return true
	}
	b.openMu.Unlock()

	return a.enqueue(highPrio, it)
}

func (b *streamBridge) markOpened() {
	b.openMu.Lock()
	if b.openClosed || b.opened {
		b.openMu.Unlock()
		return
	}
	for len(b.preOpen) > 0 {
		batch := b.preOpen
		b.preOpen = nil
		b.preOpenBytes = 0
		b.openMu.Unlock()

		for _, it := range batch {
			high := b.isHighPriorityFrame(it.opcode, len(it.payload))
			_ = b.agent.enqueue(high, it)
		}

		b.openMu.Lock()
		if b.openClosed {
			for _, it := range b.preOpen {
				it.buf.Release()
			}
			b.preOpen = nil
			b.openMu.Unlock()
			return
		}
	}
	b.opened = true
	b.openMu.Unlock()
}

func (b *streamBridge) enqueueToClient(it outItem) bool {
	b.qMu.Lock()
	if b.qClosed {
		b.qMu.Unlock()
		it.buf.Release()
		return true
	}
	if b.qBytes+len(it.payload) > b.maxBufBytes {
		b.qMu.Unlock()
		it.buf.Release()
		return false
	}
	b.qItems = append(b.qItems, it)
	b.qBytes += len(it.payload)
	b.qMu.Unlock()

	select {
	case b.qWake <- struct{}{}:
	default:
	}
	return true
}

func (b *streamBridge) popClientBatch(dst []outItem) (n int, remaining int) {
	b.qMu.Lock()
	if len(b.qItems) == 0 {
		b.qMu.Unlock()
		return 0, 0
	}
	n = min(len(b.qItems), len(dst))
	copy(dst[:n], b.qItems[:n])
	for i := range n {
		b.qBytes -= len(dst[i].payload)
		b.qItems[i] = outItem{}
	}
	b.qItems = b.qItems[n:]
	remaining = len(b.qItems)
	if remaining == 0 && cap(b.qItems) <= 64 {
		b.qItems = b.qItems[:0]
	} else if remaining == 0 {
		b.qItems = nil
	}
	b.qMu.Unlock()
	return n, remaining
}

func (b *streamBridge) writeLoop() {
	defer func() {
		b.cleanupBuffers()
		_ = b.clientConn.CloseNow()
		close(b.writerDone)
	}()

	var (
		items          [16]outItem
		frames         [16]ws.FrameItem
		pendingAck     int
		writeTO        = b.agent.srv.cfg.WriteTimeout
		needsAck       = b.agent.proto >= 3
		ackCoalesceMin = 256 << 10
	)
	if b.agent.window > 0 && b.agent.window/4 < ackCoalesceMin {
		ackCoalesceMin = max(b.agent.window/4, 4096)
	}

	sendAck := func(bytes int) {
		if bytes <= 0 || !needsAck {
			return
		}
		buf := pool.Get(64)
		formatted := FormatAck(buf.Data[:0], b.id, bytes)
		buf.Data = formatted
		if b.agent.enqueue(true, outItem{
			opcode:  ws.OpText,
			payload: buf.Data,
			buf:     buf,
		}) {
			b.agent.srv.acksSent.Add(1)
		}
	}

	for {
		select {
		case p := <-b.urgentPong:
			if err := b.clientConn.WriteControl(ws.OpPong, p, writeTO); err != nil {
				return
			}
			continue
		default:
		}

		n, rem := b.popClientBatch(items[:])
		if n == 0 {
			if pendingAck > 0 {
				sendAck(pendingAck)
				pendingAck = 0
			}
			select {
			case <-b.dead:
				// Flush any frames already queued before close (e.g., server refusal payload before wclose).
				for {
					fn, _ := b.popClientBatch(items[:])
					if fn == 0 {
						break
					}
					for i := range fn {
						frames[i] = ws.FrameItem{Opcode: items[i].opcode, Payload: items[i].payload}
					}
					err := b.clientConn.WriteBatch(frames[:fn], writeTO)
					for i := range fn {
						items[i].buf.Release()
						items[i] = outItem{}
						frames[i] = ws.FrameItem{}
					}
					if err != nil {
						return
					}
				}
				code := int(b.closeCode.Load())
				if code > 0 {
					_ = b.clientConn.WriteClose(code, nil, 2*time.Second)
				}
				return
			case p := <-b.urgentPong:
				if err := b.clientConn.WriteControl(ws.OpPong, p, writeTO); err != nil {
					return
				}
				continue
			case <-b.qWake:
				n, rem = b.popClientBatch(items[:])
				if n == 0 {
					continue
				}
			}
		}

		batchBytes := 0
		for i := range n {
			frames[i] = ws.FrameItem{
				Opcode:  items[i].opcode,
				Payload: items[i].payload,
			}
			batchBytes += len(items[i].payload)
		}
		err := b.clientConn.WriteBatch(frames[:n], writeTO)
		for i := range n {
			items[i].buf.Release()
			items[i] = outItem{}
			frames[i] = ws.FrameItem{}
		}
		if err != nil {
			return
		}

		if needsAck && batchBytes > 0 {
			pendingAck += batchBytes
			if rem == 0 || pendingAck >= ackCoalesceMin {
				sendAck(pendingAck)
				pendingAck = 0
			}
		}
	}
}

func (b *streamBridge) readClientLoop() int {
	for {
		op, buf, err := b.clientConn.ReadMessage()
		if err != nil {
			var ce *ws.CloseError
			if errors.As(err, &ce) {
				return SanitizeCloseCode(ce.Code)
			}
			if errors.Is(err, ws.ErrMessageTooBig) {
				return ws.CloseMessageTooBig
			}
			return ws.CloseNormalClosure
		}
		if op != ws.OpBinary && op != ws.OpText {
			buf.Release()
			continue
		}
		if !b.forwardClientToAgent(op, buf) {
			return ws.CloseMessageTooBig
		}
	}
}

func (b *streamBridge) cleanupBuffers() {
	b.openMu.Lock()
	b.openClosed = true
	pre := b.preOpen
	b.preOpen = nil
	b.preOpenBytes = 0
	b.openMu.Unlock()
	for _, it := range pre {
		it.buf.Release()
	}

	b.qMu.Lock()
	b.qClosed = true
	queued := b.qItems
	b.qItems = nil
	b.qBytes = 0
	b.qMu.Unlock()
	for _, it := range queued {
		it.buf.Release()
	}
}

func (b *streamBridge) closeClient(code int, notifyAgent bool) {
	b.closeOnce.Do(func() {
		b.closeCode.Store(int32(code))
		close(b.dead)
		if notifyAgent {
			if b.agent.removeBridge(b.id) != nil {
				b.agent.sendControlBytes(ws.OpText, FormatWClose(b.id, ws.CloseNormalClosure))
			}
		}
	})
}

// standbyPipe holds a pre-warmed raw TCP/TLS binary stream upgraded with "Upgrade: loci-stream/1".
type standbyPipe struct {
	raw      net.Conn
	br       *bufio.Reader
	claimed  atomic.Bool
	stopPark chan struct{}
	peekDone chan error
	done     chan struct{}
}

func (p *standbyPipe) claim() bool {
	if !p.claimed.CompareAndSwap(false, true) {
		return false
	}
	close(p.stopPark)
	return true
}

func (p *standbyPipe) unpark() error {
	_ = p.raw.SetReadDeadline(time.Now())
	err := <-p.peekDone
	if err != nil && !errors.Is(err, net.ErrClosed) {
		var ne net.Error
		if !errors.As(err, &ne) || !ne.Timeout() {
			return err
		}
	}
	_ = p.raw.SetReadDeadline(time.Time{})
	return nil
}

func (p *standbyPipe) closeRaw() {
	if p.claim() {
		_ = p.unpark()
		_ = p.raw.Close()
		close(p.done)
	}
}

func isRawStreamUpgrade(req *http.Request) bool {
	return req.Method == http.MethodGet &&
		ws.HeaderHasToken(req.Header, "Connection", "upgrade") &&
		strings.EqualFold(strings.TrimSpace(req.Header.Get("Upgrade")), UpgradeLociStream)
}

func acceptRawStream(w http.ResponseWriter) (net.Conn, *bufio.Reader, error) {
	hj, ok := w.(http.Hijacker)
	if !ok {
		http.Error(w, "Hijacking Unsupported", http.StatusInternalServerError)
		return nil, nil, errors.New("hijacking unsupported")
	}
	raw, brw, err := hj.Hijack()
	if err != nil {
		return nil, nil, err
	}
	ws.TuneTCP(raw)
	_ = raw.SetDeadline(time.Time{})
	const resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: loci-stream/1\r\nConnection: Upgrade\r\n\r\n"
	if _, err := io.WriteString(raw, resp); err != nil {
		_ = raw.Close()
		return nil, nil, err
	}
	return raw, brw.Reader, nil
}

func (s *Server) handleStreamAgent(w http.ResponseWriter, req *http.Request) {
	if !isRawStreamUpgrade(req) {
		w.Header().Set("Upgrade", UpgradeLociStream)
		w.WriteHeader(http.StatusUpgradeRequired)
		return
	}
	normTH, valid := NormalizeTokenHash(strings.TrimSpace(req.URL.Query().Get("th")))
	if !valid {
		http.Error(w, "Invalid tokenHash", http.StatusBadRequest)
		return
	}
	key := extractHeaderKey(req.Header)
	if key == "" {
		key = req.URL.Query().Get("key")
	}
	if !VerifyKey(s.cfg.RegistrationKey, key) {
		http.Error(w, "Unauthorized", http.StatusUnauthorized)
		return
	}

	addr, ok := s.acquireSlot(w, req)
	if !ok {
		return
	}
	defer s.releaseSlot(addr)

	raw, br, err := acceptRawStream(w)
	if err != nil {
		return
	}

	p := &standbyPipe{
		raw:      raw,
		br:       br,
		stopPark: make(chan struct{}),
		peekDone: make(chan error, 1),
		done:     make(chan struct{}),
	}

	go func() {
		_, err := br.Peek(1)
		p.peekDone <- err
	}()

	if evicted := s.routes.pushStandby(normTH, p, s.cfg.MaxStandbyPerHost); evicted != nil {
		s.standbyDirectPipes.Add(-1)
		evicted.closeRaw()
	}
	s.standbyDirectPipes.Add(1)

	s.wg.Add(1)
	defer s.wg.Done()

	ticker := time.NewTicker(s.cfg.KeepaliveInterval)
	defer ticker.Stop()

	for {
		select {
		case <-p.stopPark:
			<-p.done
			return
		case err := <-p.peekDone:
			p.peekDone <- err
			if s.routes.removeStandby(normTH, p) {
				s.standbyDirectPipes.Add(-1)
			}
			if p.claim() {
				_ = p.unpark()
				_ = raw.Close()
				close(p.done)
				return
			}
			<-p.done
			return
		case <-ticker.C:
			_ = raw.SetWriteDeadline(time.Now().Add(s.cfg.WriteTimeout))
			_, werr := raw.Write([]byte{StreamByteHeartbeat})
			_ = raw.SetWriteDeadline(time.Time{})
			if werr != nil {
				if s.routes.removeStandby(normTH, p) {
					s.standbyDirectPipes.Add(-1)
				}
				if p.claim() {
					_ = p.unpark()
					_ = raw.Close()
					close(p.done)
					return
				}
				<-p.done
				return
			}
		}
	}
}

func closeWriteOrConn(c net.Conn) {
	if tc, ok := c.(*net.TCPConn); ok {
		_ = tc.CloseWrite()
		return
	}
	_ = c.Close()
}

func (s *Server) handleStreamClient(w http.ResponseWriter, req *http.Request) {
	if !isRawStreamUpgrade(req) {
		w.Header().Set("Upgrade", UpgradeLociStream)
		w.WriteHeader(http.StatusUpgradeRequired)
		return
	}
	token, subPath, ok := parseStreamClientRoute(req.URL.Path)
	if !ok || token == "" {
		http.NotFound(w, req)
		return
	}
	hash := TokenHash(token)
	pipe, hasV3 := s.routes.popStandby(hash)
	if pipe == nil {
		if hasV3 {
			w.Header().Set("X-Loci-Fallback", "websocket")
			http.Error(w, "Upgrade Required: fallback to websocket /c/", http.StatusUpgradeRequired)
			return
		}
		http.Error(w, "Bad Gateway", http.StatusBadGateway)
		return
	}
	s.standbyDirectPipes.Add(-1)
	defer close(pipe.done)

	if err := pipe.unpark(); err != nil {
		_ = pipe.raw.Close()
		http.Error(w, "Bad Gateway", http.StatusBadGateway)
		return
	}

	addr, ok := s.acquireSlot(w, req)
	if !ok {
		_ = pipe.raw.Close()
		return
	}
	defer s.releaseSlot(addr)

	clientRaw, clientBR, err := acceptRawStream(w)
	if err != nil {
		_ = pipe.raw.Close()
		return
	}

	pathBytes := []byte(subPath)
	if len(pathBytes) > 65535 {
		pathBytes = pathBytes[:65535]
	}
	hdr := make([]byte, 3+len(pathBytes))
	hdr[0] = StreamByteMatched
	binary.BigEndian.PutUint16(hdr[1:3], uint16(len(pathBytes)))
	copy(hdr[3:], pathBytes)

	_ = pipe.raw.SetWriteDeadline(time.Now().Add(s.cfg.WriteTimeout))
	if _, err := pipe.raw.Write(hdr); err != nil {
		_ = pipe.raw.Close()
		_ = clientRaw.Close()
		return
	}
	_ = pipe.raw.SetWriteDeadline(time.Time{})

	s.activeDirectPipes.Add(1)
	defer s.activeDirectPipes.Add(-1)

	var pipeWG sync.WaitGroup
	pipeWG.Add(2)
	go func() {
		defer pipeWG.Done()
		n := copyRawStream(pipe.raw, clientRaw, clientBR)
		if n > 0 {
			s.bytesForwarded.Add(uint64(n))
		}
		closeWriteOrConn(pipe.raw)
	}()
	go func() {
		defer pipeWG.Done()
		n := copyRawStream(clientRaw, pipe.raw, pipe.br)
		if n > 0 {
			s.bytesForwarded.Add(uint64(n))
		}
		closeWriteOrConn(clientRaw)
	}()
	pipeWG.Wait()
	_ = pipe.raw.Close()
	_ = clientRaw.Close()
}
