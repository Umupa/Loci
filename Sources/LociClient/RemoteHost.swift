import Foundation
import LociModel
import LociRemote

/// Another Mac's host, over its link. Commands run concurrently on the connection of their lane.
/// Subscriptions get the whole value and then what changed, and follow the Mac across reconnections.
/// What was seen is kept, so the Mac's content can still be read while it is offline; writes then fail
/// with `HostError.offline`. A Mac that is not in the roster, or was removed, is offline for good.
public struct RemoteHost: LociModel.Host {
  let machine: MachineID
  private let folder: MachineFolder
  private let link: @Sendable () async -> PeerLink?
  private let keep: Keep

  /// Keeps a reply or a value under its name and request, if the Mac is still in the roster.
  package typealias Keep = @Sendable (_ body: Data, _ name: String, _ request: Data) async -> Void

  package init(
    machine: MachineID, folder: MachineFolder, link: @escaping @Sendable () async -> PeerLink?,
    keep: @escaping Keep
  ) {
    self.machine = machine
    self.folder = folder
    self.link = link
    self.keep = keep
  }

  public func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    guard let route = Wire.route(of: C.self) else {
      throw .invalidRequest("\(C.name) cannot be used on another Mac")
    }
    if let importing = command as? ImportMediaFile, importing.mode == .link {
      throw .invalidRequest("a file sent to another Mac can only be copied there")
    }
    let request = try WireCodec.encode(command)
    let currentLink = await link()
    if route.lane == .control,
      C.name == ReadPlayback.name || C.name == ReadMediaPage.name || C.name == ReadBookContents.name
    {
      if let currentLink {
        Task { await currentLink.prewarmData() }
      }
    }
    let answer = await currentLink?.session(for: route.lane)?.call(C.name, body: request) ?? .failure(.offline)
    switch answer {
    case .success(let body):
      let reply = try WireCodec.reply(C.Reply.self, from: body)
      if route.effect == .reads {
        let keep = self.keep
        let name = C.name
        Task(priority: .utility) { await keep(body, name, request) }
      }
      return reply
    case .failure(.offline) where route.effect == .reads:
      guard let kept = folder.cached(C.name, request: request, on: machine) else { throw .offline }
      return try WireCodec.reply(C.Reply.self, from: kept)
    case .failure(let error):
      throw WireCodec.answered(error, to: C.name)
    }
  }

  public func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    let (feeds, continuation) = AsyncStream.makeStream(of: Feed<S.Value>.self, bufferingPolicy: .bufferingNewest(1))
    let registration = Task { [link, keep, folder, machine] () -> (RemoteHub, RemoteSubscriptionKey, Int)? in
      guard let request = try? WireCodec.encode(subscription), let key = try? WireCodec.encode(subscription.keptAs)
      else {
        continuation.yield(.unavailable(.invalidRequest("cannot encode \(S.name)")))
        continuation.finish()
        return nil
      }
      guard let current = await link() else {
        let kept = folder.cached(S.name, request: key, on: machine)
        continuation.yield(kept.flatMap(RemoteFollower<S>.decode) ?? .unavailable(.offline))
        continuation.finish()
        return nil
      }
      let hubKey = RemoteSubscriptionKey(name: S.name, request: request)
      let token = await current.hub.attach(
        subscription, request: request, key: key, machine: machine, folder: folder, link: current, keep: keep,
        continuation: continuation)
      return (current.hub, hubKey, token)
    }
    continuation.onTermination = { _ in
      Task {
        if let (hub, hubKey, token) = await registration.value {
          await hub.detach(hubKey, token: token)
        }
      }
    }
    return feeds
  }

  public func upload(_ file: LocalFile) async throws(HostError) -> Upload {
    guard let session = await link()?.session(for: .data) else { throw .offline }
    let pieces: AsyncThrowingStream<Data, any Error>
    do {
      pieces = try MachineFolder.pieces(of: file.url, size: 256 << 10)
    } catch {
      throw .storage(error.localizedDescription)
    }
    switch await session.upload(pieces, named: file.url.lastPathComponent) {
    case .success(let body): return try WireCodec.decode(Upload.self, from: body)
    case .failure(let error): throw error
    }
  }

  public func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    guard let session = await link()?.session(for: .data) else { throw .offline }
    let cursor = ByteSliceCursor(bytes: bytes, size: 256 << 10)
    let pieces = AsyncThrowingStream<Data, any Error> { await cursor.next() }
    switch await session.upload(pieces, named: name) {
    case .success(let body): return try WireCodec.decode(Upload.self, from: body)
    case .failure(let error): throw error
    }
  }

  /// Only media kept on this device for reading offline; everything else is on the other Mac.
  public func localFile(_ place: LocalPlace) async -> LocalFile? {
    guard case .media(let item) = place else { return nil }
    return folder.offline(on: machine).media(of: item)
  }
}

/// One subscription on another Mac, across reconnections.
struct RemoteFollower<S: Subscription>: Sendable {
  let request: Data
  /// What the value is kept under: `request` without what only says what this Mac can show.
  let key: Data
  let machine: MachineID
  let folder: MachineFolder
  let link: PeerLink
  let keep: RemoteHost.Keep
  let cacheWriter: RemoteCacheWriter
  let hasWarmValue: Bool
  let deliver: @Sendable (Feed<S.Value>) async -> Void

  func follow() async {
    var shown = hasWarmValue
    if !hasWarmValue {
      if let kept = folder.cached(S.name, request: key, on: machine).flatMap(Self.decode) {
        await deliver(kept)
        shown = true
      }
    }
    while !Task.isCancelled {
      if await link.currentControl == nil, !shown {
        await deliver(.unavailable(.offline))
        shown = true
      }
      guard let session = await link.nextControl() else { return }
      let (id, frames) = await session.subscribe(S.name, body: request)
      let refused = await withTaskCancellationHandler {
        await receive(frames, id: id, on: session)
      } onCancel: {
        Task { await session.unsubscribe(id) }
      }
      shown = true
      if refused { await session.ended() }
    }
  }

  /// Whether the other Mac refused the subscription: an older one that does not know it refuses it on every
  /// try, so it is asked again only on the next connection.
  private func receive(_ frames: AsyncStream<FeedFrame>, id: UInt32, on session: CallerSession) async -> Bool {
    var current: JSONValue?
    let decoder = JSONDecoder()
    for await frame in frames {
      let isDelta: Bool
      switch frame {
      case .whole(let json):
        current = json
        isDelta = false
      case .delta(let delta):
        guard let base = current, let next = try? delta.apply(to: base) else {
          current = nil
          await session.resend(id)
          continue
        }
        current = next
        isDelta = true
      case .refused(let error):
        await deliver(.unavailable(WireCodec.answered(error, to: S.name)))
        return true
      }
      guard let current, let body = try? current.data() else { continue }
      guard let feed = try? decoder.decode(Feed<S.Value>.self, from: body) else {
        await deliver(.unavailable(.storage("cannot read \(S.name) from the Mac")))
        continue
      }
      await deliver(feed)
      await cacheWriter.schedule(
        body: body, name: S.name, key: key, isDelta: isDelta, machine: machine, folder: folder, keep: keep)
    }
    return false
  }

  static func decode(_ body: Data) -> Feed<S.Value>? {
    try? JSONDecoder().decode(Feed<S.Value>.self, from: body)
  }
}

private actor ByteSliceCursor {
  private let bytes: Data
  private let size: Int
  private var offset: Data.Index

  init(bytes: Data, size: Int) {
    self.bytes = bytes
    self.size = size
    offset = bytes.startIndex
  }

  func next() -> Data? {
    guard offset < bytes.endIndex else { return nil }
    let end = min(offset + size, bytes.endIndex)
    let piece = bytes[offset..<end]
    offset = end
    return piece
  }
}
