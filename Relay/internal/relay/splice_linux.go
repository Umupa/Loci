//go:build linux

package relay

import (
	"bufio"
	"io"
	"net"

	"loci-relay/internal/pool"
)

// copyRawStream drains any bytes pre-read during HTTP upgrade, then uses Linux's kernel-space
// splice(2) via (*net.TCPConn).ReadFrom when both endpoints are raw TCP sockets, falling back
// to a 512 KiB pooled zero-alloc copy buffer for TLS or custom net.Conn wrappers.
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

	dstTCP, okDst := dst.(*net.TCPConn)
	srcTCP, okSrc := src.(*net.TCPConn)
	if okDst && okSrc {
		// Triggers Go's internal/poll.Splice zero-copy kernel pipe transfer on Linux.
		n, _ := dstTCP.ReadFrom(srcTCP)
		return total + n
	}

	buf := pool.Get(pool.TierBulk)
	defer buf.Release()
	n, _ := io.CopyBuffer(dst, src, buf.Data)
	return total + n
}
