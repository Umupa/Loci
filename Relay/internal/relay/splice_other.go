//go:build !linux

package relay

import (
	"bufio"
	"io"
	"net"

	"loci-relay/internal/pool"
)

// copyRawStream drains any bytes pre-read during HTTP upgrade, then streams directly between
// sockets using a pooled 512 KiB bulk slab with zero steady-state heap allocations.
func copyRawStream(dst net.Conn, src net.Conn, srcBR *bufio.Reader) int64 {
	var total int64
	if srcBR != nil {
		if buffered := srcBR.Buffered(); buffered > 0 {
			buf := pool.Get(buffered)
			n, err := io.ReadFull(srcBR, buf.Data)
			if n > 0 {
				wn, werr := dst.Write(buf.Data[:n])
				total += int64(wn)
				if werr != nil {
					buf.Release()
					return total
				}
			}
			buf.Release()
			if err != nil {
				return total
			}
		}
	}

	buf := pool.Get(pool.TierBulk)
	defer buf.Release()
	n, _ := io.CopyBuffer(dst, src, buf.Data)
	return total + n
}
