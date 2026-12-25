import Foundation
import LociMedia
import Synchronization

/// In-process HTTP byte-range server running on CFNetwork's loader RunLoop without `@unchecked Sendable`.
final class RangeServer: URLProtocol {
  struct Resource: Sendable {
    let body: Data
    let etag: String?
    let acceptsRanges: Bool
    let honorsRanges: Bool
    let chunkSize: Int
    let perChunkDelaySeconds: TimeInterval
    let dropFirstRangeStartingAt: Int?
    let dropAfterBytes: Int

    init(
      body: Data, etag: String?, acceptsRanges: Bool, honorsRanges: Bool, chunkSize: Int,
      perChunkDelaySeconds: TimeInterval = 0, dropFirstRangeStartingAt: Int? = nil, dropAfterBytes: Int = 0
    ) {
      self.body = body
      self.etag = etag
      self.acceptsRanges = acceptsRanges
      self.honorsRanges = honorsRanges
      self.chunkSize = max(1, chunkSize)
      self.perChunkDelaySeconds = perChunkDelaySeconds
      self.dropFirstRangeStartingAt = dropFirstRangeStartingAt
      self.dropAfterBytes = dropAfterBytes
    }
  }

  struct RecordedRequest: Sendable {
    let method: String
    let range: String?
    let ifRange: String?
  }

  private struct HostEntry: Sendable {
    var resource: Resource
    var droppedOnce = false
    var recorded: [RecordedRequest] = []
  }

  private static let hosts = Mutex<[String: HostEntry]>([:])
  private var dripTimer: Timer?
  private var pendingSlice = Data()
  private var pendingCursor = 0
  private var pendingChunkSize = 16_384
  private var pendingDrop = false
  private var stopped = false

  static func register(_ resource: Resource) -> URL {
    let host = "range-\(UUID().uuidString.lowercased()).test"
    hosts.withLock { $0[host] = HostEntry(resource: resource) }
    return URL(string: "https://\(host)/payload.bin") ?? URL(filePath: "/")
  }

  static func recorded(for url: URL) -> [RecordedRequest] {
    let host = url.host() ?? ""
    return hosts.withLock { $0[host]?.recorded ?? [] }
  }

  static func clearRecorded(for url: URL) {
    let host = url.host() ?? ""
    hosts.withLock { $0[host]?.recorded.removeAll() }
  }

  static func session() -> URLSession {
    let config = SystemNetwork.bulkConfiguration()
    config.protocolClasses = [RangeServer.self]
    return URLSession(configuration: config)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url, let host = url.host() else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    let rangeHeader = request.value(forHTTPHeaderField: "Range")
    let ifRange = request.value(forHTTPHeaderField: "If-Range")
    let method = request.httpMethod ?? "GET"

    let plan:
      (status: Int, headers: [String: String], slice: Data, chunkSize: Int, delay: TimeInterval, shouldDrop: Bool)? =
        Self.hosts.withLock { map in
          guard var entry = map[host] else { return nil }
          entry.recorded.append(RecordedRequest(method: method, range: rangeHeader, ifRange: ifRange))
          let res = entry.resource
          let total = res.body.count
          var headers: [String: String] = [:]
          if res.acceptsRanges { headers["Accept-Ranges"] = "bytes" }
          if let etag = res.etag { headers["ETag"] = etag }

          var status = 200
          var slice = res.body
          var shouldDrop = false
          var delay = res.perChunkDelaySeconds
          if let rangeHeader, res.honorsRanges, ifRange == nil || ifRange == res.etag,
            let match = rangeHeader.firstMatch(of: /bytes=(\d+)-(\d*)/),
            let start = Int(match.1), start < total
          {
            let parsedEnd = match.2.isEmpty ? (total - 1) : (Int(match.2) ?? (total - 1))
            let clampedEnd = min(max(start, parsedEnd), total - 1)
            status = 206
            let expectedLength = clampedEnd - start + 1
            slice = res.body.subdata(in: start..<(clampedEnd + 1))
            headers["Content-Range"] = "bytes \(start)-\(clampedEnd)/\(total)"
            headers["Content-Length"] = "\(expectedLength)"
            if res.dropFirstRangeStartingAt == start, !entry.droppedOnce {
              entry.droppedOnce = true
              slice = slice.prefix(res.dropAfterBytes)
              shouldDrop = true
              delay = max(delay, 0.015)
            }
          } else {
            headers["Content-Length"] = "\(slice.count)"
          }
          map[host] = entry
          return (status, headers, slice, res.chunkSize, delay, shouldDrop)
        }

    guard let plan,
      let response = HTTPURLResponse(
        url: url, statusCode: plan.status, httpVersion: "HTTP/1.1", headerFields: plan.headers)
    else {
      client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
      return
    }

    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    pendingSlice = plan.slice
    pendingCursor = 0
    pendingChunkSize = plan.chunkSize
    pendingDrop = plan.shouldDrop

    if plan.delay <= 0, !plan.shouldDrop {
      while pendingCursor < pendingSlice.count, !stopped {
        let next = min(pendingCursor + pendingChunkSize, pendingSlice.count)
        client?.urlProtocol(self, didLoad: pendingSlice.subdata(in: pendingCursor..<next))
        pendingCursor = next
      }
      if !stopped {
        client?.urlProtocolDidFinishLoading(self)
      }
      return
    }

    dripTimer = Timer.scheduledTimer(
      timeInterval: max(plan.delay, 0.005), target: self, selector: #selector(dripTick(_:)), userInfo: nil,
      repeats: true)
  }

  @objc private func dripTick(_ timer: Timer) {
    guard !stopped else {
      timer.invalidate()
      return
    }
    if pendingCursor < pendingSlice.count {
      let next = min(pendingCursor + pendingChunkSize, pendingSlice.count)
      client?.urlProtocol(self, didLoad: pendingSlice.subdata(in: pendingCursor..<next))
      pendingCursor = next
      return
    }
    timer.invalidate()
    dripTimer = nil
    if pendingDrop {
      client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
    } else {
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  override func stopLoading() {
    stopped = true
    dripTimer?.invalidate()
    dripTimer = nil
  }
}
