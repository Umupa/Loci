package pool_test

import (
	"testing"

	"loci-relay/internal/pool"
)

func TestTierSelectionAndIdempotentRelease(t *testing.T) {
	beforeBorrows, beforeOver := pool.Stats()

	// 1. 16 KiB + 16 B AgentFrame header fits inside TierSmall without spilling.
	bSmall := pool.Get(16*1024 + 16)
	if len(bSmall.Data) != 16*1024+16 {
		t.Fatalf("unexpected small len %d", len(bSmall.Data))
	}
	bSmall.Release()
	bSmall.Release() // idempotent second release

	// 2. 65535-byte Noise max frame + 16 B AgentFrame header fits inside TierMedium.
	bMed := pool.Get(65535 + 16)
	if len(bMed.Data) != 65535+16 {
		t.Fatalf("unexpected medium len %d", len(bMed.Data))
	}
	bMed.Release()

	// 3. 512 KiB RangedMedia chunk + 64 B headers fits inside TierBulk with zero oversized spill!
	bBulk := pool.Get(512*1024 + 64)
	if len(bBulk.Data) != 512*1024+64 {
		t.Fatalf("unexpected bulk len %d", len(bBulk.Data))
	}
	bBulk.Release()

	afterBorrows, afterOver := pool.Stats()
	if afterBorrows-beforeBorrows < 3 {
		t.Fatalf("expected >= 3 pool borrows, got %d", afterBorrows-beforeBorrows)
	}
	if afterOver != beforeOver {
		t.Fatalf("expected 0 oversized allocations for 512 KiB + headers, got %d", afterOver-beforeOver)
	}
}
