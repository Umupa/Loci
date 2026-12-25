package relay

import (
	"sync"
	"time"
)

const numShards = 64

type routingShard struct {
	mu      sync.RWMutex
	agents  map[string]*agentSession
	standby map[string][]*standbyPipe
}

type routingTable struct {
	shards [numShards]routingShard
}

func newRoutingTable() *routingTable {
	rt := &routingTable{}
	for i := range rt.shards {
		rt.shards[i].agents = make(map[string]*agentSession)
		rt.shards[i].standby = make(map[string][]*standbyPipe)
	}
	return rt
}

// shardFor maps a 64-char hex SHA-256 tokenHash to one of 64 shards in O(1) without rehashing.
func (rt *routingTable) shardFor(tokenHash string) *routingShard {
	if len(tokenHash) >= 2 {
		idx := (hexNibble(tokenHash[0])<<4 | hexNibble(tokenHash[1])) & (numShards - 1)
		return &rt.shards[idx]
	}
	return &rt.shards[0]
}

func hexNibble(c byte) byte {
	switch {
	case c >= '0' && c <= '9':
		return c - '0'
	case c >= 'a' && c <= 'f':
		return c - 'a' + 10
	case c >= 'A' && c <= 'F':
		return c - 'A' + 10
	default:
		return 0
	}
}

// registerAgent atomically installs next under tokenHash and returns any displaced previous session.
func (rt *routingTable) registerAgent(tokenHash string, next *agentSession) *agentSession {
	sh := rt.shardFor(tokenHash)
	sh.mu.Lock()
	prev := sh.agents[tokenHash]
	sh.agents[tokenHash] = next
	sh.mu.Unlock()
	return prev
}

// unregisterAgent removes target only if it is still the active session for tokenHash.
func (rt *routingTable) unregisterAgent(tokenHash string, target *agentSession) bool {
	sh := rt.shardFor(tokenHash)
	sh.mu.Lock()
	cur := sh.agents[tokenHash]
	if cur != target {
		sh.mu.Unlock()
		return false
	}
	delete(sh.agents, tokenHash)
	sh.mu.Unlock()
	return true
}

// lookupAgent finds the active agent session for tokenHash under a shard read lock.
func (rt *routingTable) lookupAgent(tokenHash string) *agentSession {
	sh := rt.shardFor(tokenHash)
	sh.mu.RLock()
	a := sh.agents[tokenHash]
	sh.mu.RUnlock()
	return a
}

// pushStandby parks a pre-warmed raw binary /stream/agent pipe for tokenHash (capped per host).
func (rt *routingTable) pushStandby(tokenHash string, p *standbyPipe, maxPerHost int) (evicted *standbyPipe) {
	sh := rt.shardFor(tokenHash)
	sh.mu.Lock()
	list := sh.standby[tokenHash]
	if len(list) >= maxPerHost && len(list) > 0 {
		evicted = list[0]
		list = list[1:]
	}
	sh.standby[tokenHash] = append(list, p)
	sh.mu.Unlock()
	return evicted
}

// removeStandby deletes a specific standby pipe if it has not yet been claimed.
func (rt *routingTable) removeStandby(tokenHash string, target *standbyPipe) bool {
	sh := rt.shardFor(tokenHash)
	sh.mu.Lock()
	defer sh.mu.Unlock()
	list := sh.standby[tokenHash]
	for i, p := range list {
		if p == target {
			list = append(list[:i], list[i+1:]...)
			if len(list) == 0 {
				delete(sh.standby, tokenHash)
			} else {
				sh.standby[tokenHash] = list
			}
			return true
		}
	}
	return false
}

// popStandby claims an alive standby pipe for tokenHash, or reports whether an /agent v3 session exists.
func (rt *routingTable) popStandby(tokenHash string) (pipe *standbyPipe, hasV3Agent bool) {
	sh := rt.shardFor(tokenHash)
	sh.mu.Lock()
	defer sh.mu.Unlock()
	list := sh.standby[tokenHash]
	for len(list) > 0 {
		cand := list[0]
		list = list[1:]
		if cand.claim() {
			if len(list) == 0 {
				delete(sh.standby, tokenHash)
			} else {
				sh.standby[tokenHash] = list
			}
			return cand, true
		}
	}
	delete(sh.standby, tokenHash)
	_, hasV3Agent = sh.agents[tokenHash]
	return nil, hasV3Agent
}

// closeAll snapshots and clears all active agents and standby pipes across every shard for graceful shutdown.
func (rt *routingTable) closeAll() (agents []*agentSession, pipes []*standbyPipe) {
	for i := range rt.shards {
		sh := &rt.shards[i]
		sh.mu.Lock()
		for k, a := range sh.agents {
			agents = append(agents, a)
			delete(sh.agents, k)
		}
		for k, list := range sh.standby {
			pipes = append(pipes, list...)
			delete(sh.standby, k)
		}
		sh.mu.Unlock()
	}
	return agents, pipes
}

const rateShards = 16

type rateBucket struct {
	mu     sync.Mutex
	window int64
	rates  map[string]int
	active map[string]int
}

type connGuard struct {
	buckets [rateShards]rateBucket
}

func newConnGuard() *connGuard {
	g := &connGuard{}
	for i := range g.buckets {
		g.buckets[i].rates = make(map[string]int)
		g.buckets[i].active = make(map[string]int)
	}
	return g
}

func (g *connGuard) bucket(addr string) *rateBucket {
	var h uint32 = 2166136261
	for i := 0; i < len(addr); i++ {
		h ^= uint32(addr[i])
		h *= 16777619
	}
	return &g.buckets[h&(rateShards-1)]
}

func (g *connGuard) acquire(addr string, maxPerAddr, maxPerMinute int) bool {
	b := g.bucket(addr)
	b.mu.Lock()
	defer b.mu.Unlock()
	if maxPerAddr > 0 && b.active[addr] >= maxPerAddr {
		return false
	}
	if maxPerMinute > 0 {
		nowMin := time.Now().Unix() / 60
		if nowMin != b.window {
			b.window = nowMin
			b.rates = make(map[string]int)
		}
		if len(b.rates) >= 65536 {
			if _, exists := b.rates[addr]; !exists {
				return false
			}
		}
		if b.rates[addr] >= maxPerMinute {
			return false
		}
		b.rates[addr]++
	}
	b.active[addr]++
	return true
}

func (g *connGuard) release(addr string) {
	b := g.bucket(addr)
	b.mu.Lock()
	if n := b.active[addr] - 1; n <= 0 {
		delete(b.active, addr)
	} else {
		b.active[addr] = n
	}
	b.mu.Unlock()
}
