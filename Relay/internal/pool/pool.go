package pool

import (
	"sync"
	"sync/atomic"
)

const (
	// TierSmall serves JSON control frames, acks, Noise handshakes, and RPC calls (16 KiB + 256 B header headroom).
	TierSmall = 16*1024 + 256
	// TierMedium serves full 64 KiB Noise transport chunks plus AgentFrame/WebSocket headers (72 KiB).
	TierMedium = 72 * 1024
	// TierBulk serves 512 KiB media chunks plus AgentFrame/Noise/WebSocket headers (528 KiB) with zero heap spill.
	TierBulk = 528 * 1024
)

const (
	tierNone uint8 = iota
	tierSmallID
	tierMediumID
	tierBulkID
)

var (
	smallPool = sync.Pool{
		New: func() any {
			b := make([]byte, TierSmall)
			return &b
		},
	}
	mediumPool = sync.Pool{
		New: func() any {
			b := make([]byte, TierMedium)
			return &b
		},
	}
	bulkPool = sync.Pool{
		New: func() any {
			b := make([]byte, TierBulk)
			return &b
		},
	}

	poolBorrows atomic.Uint64
	oversized   atomic.Uint64
)

// Buffer is a leased byte slice backed by one of the slab pools (or heap if > TierBulk).
// Ownership transfers cleanly from reader to outbound writer queue; Release is idempotent.
type Buffer struct {
	Data []byte
	slab *[]byte
	tier uint8
}

// Get leases a buffer of exact length n from the tightest fitting slab tier.
func Get(n int) Buffer {
	switch {
	case n <= TierSmall:
		poolBorrows.Add(1)
		p := smallPool.Get().(*[]byte)
		return Buffer{Data: (*p)[:n], slab: p, tier: tierSmallID}
	case n <= TierMedium:
		poolBorrows.Add(1)
		p := mediumPool.Get().(*[]byte)
		return Buffer{Data: (*p)[:n], slab: p, tier: tierMediumID}
	case n <= TierBulk:
		poolBorrows.Add(1)
		p := bulkPool.Get().(*[]byte)
		return Buffer{Data: (*p)[:n], slab: p, tier: tierBulkID}
	default:
		oversized.Add(1)
		return Buffer{Data: make([]byte, n), tier: tierNone}
	}
}

// CopyOf leases a pooled Buffer and copies src into it.
func CopyOf(src []byte) Buffer {
	b := Get(len(src))
	copy(b.Data, src)
	return b
}

// Release returns the underlying slab to its tier pool. Safe to call on zero-value or already-released Buffers.
func (b *Buffer) Release() {
	p := b.slab
	tier := b.tier
	b.Data = nil
	b.slab = nil
	b.tier = tierNone
	if p == nil {
		return
	}
	switch tier {
	case tierSmallID:
		smallPool.Put(p)
	case tierMediumID:
		mediumPool.Put(p)
	case tierBulkID:
		bulkPool.Put(p)
	}
}

// Stats returns cumulative slab borrows and oversized heap allocations.
func Stats() (borrows, heapOversized uint64) {
	return poolBorrows.Load(), oversized.Load()
}
