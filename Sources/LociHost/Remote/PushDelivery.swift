import Foundation
import LociModel
import LociRemote
import LociStore
import os

/// Pushes to the phones that asked for it, sealed for each phone: the cards the person has to deal with, as this
/// Mac notifies itself (`CardDelivery`), taken back once they leave the deck; the answer to what a phone asked,
/// with the answering activity following the kind of work and ending with the turn; and the countdowns of cards
/// that left the deck or ran out.
actor PushDelivery {
  /// What the phones are, as the Mac keeps them.
  typealias Phones = @Sendable () async -> [PairedPhone]
  /// Apple said the phone no longer takes pushes at its token.
  typealias Gone = @Sendable (PhoneID) async -> Void

  private let host: any LociModel.Host
  private let relay: any PushRelay
  private let key: DeviceKey
  private let mac: MachineID
  private let phones: Phones
  private let gone: Gone
  private let ledgerFile: PushLedgerFile
  private let now: @Sendable () -> Timestamp
  private let newID: @Sendable () -> EntityID
  private let clock: any Clock<Duration>
  private var ledger: PushLedger
  private var companion = "Loci"
  private var cards: [NextUp] = []
  private var following: [Task<Void, Never>] = []
  private var waking: Task<Void, Never>?

  /// How long a push is worth showing after it was sent.
  static let life: Int64 = 24 * 3_600_000
  /// How long a phone's question is followed for its answer.
  static let patience = Duration.seconds(30 * 60)

  static let log = Logger(subsystem: "com.loci.native.dev", category: "push")

  init(
    host: any LociModel.Host, relay: any PushRelay, key: DeviceKey, phones: @escaping Phones, gone: @escaping Gone,
    ledger: PushLedgerFile, now: @escaping @Sendable () -> Timestamp, newID: @escaping @Sendable () -> EntityID,
    clock: any Clock<Duration>
  ) {
    self.host = host
    self.relay = relay
    self.key = key
    mac = key.machineID
    self.phones = phones
    self.gone = gone
    ledgerFile = ledger
    self.ledger = ledger.load()
    self.now = now
    self.newID = newID
    self.clock = clock
  }

  func start() {
    let host = host
    following.append(
      Task { [weak self] in
        for await feed in host.subscribe(CompanionName()) {
          if case .value(let name) = feed { await self?.name(name) }
        }
      })
    following.append(
      Task { [weak self] in
        for await feed in host.subscribe(WatchNextUps(of: .chat)) {
          if case .value(let cards) = feed { await self?.take(cards) }
        }
      })
  }

  func stop() {
    for task in following { task.cancel() }
    following = []
    waking?.cancel()
  }

  private func name(_ name: String) {
    companion = name
  }

  /// A card is pushed when it comes onto the deck to be dealt with, once to each phone; once it is kept or leaves
  /// the deck, its notification is taken back. Countdowns of cards no longer waiting, or past their deadline, end.
  func take(_ cards: [NextUp]) async {
    self.cards = cards
    let open = cards.filter { card in
      switch card.execution {
      case .waiting, .targetGone, .choosing: true
      case .writing, .made, .undoing: false
      }
    }
    let fresh = open.filter { $0.place == .new }
    let freshIDs = Set(fresh.map(\.id))
    for phone in await phones() {
      guard let registration = phone.push else { continue }
      let fingerprint = phone.phone.id.fingerprint
      let sent = ledger.cards[fingerprint] ?? []
      for card in fresh where !sent.contains(card.id) {
        if await send(card: card, to: phone, registration) { ledger.cards[fingerprint, default: []].insert(card.id) }
      }
      for card in sent.subtracting(freshIDs) {
        await withdraw(card, from: phone, registration)
        ledger.cards[fingerprint]?.remove(card)
      }
      await endCountdowns(of: phone, registration, open: open)
    }
    save()
    wakeAtNextDeadline()
  }

  private func send(card: NextUp, to phone: PairedPhone, _ registration: PushRegistration) async -> Bool {
    let message = message(
      .card(card.id, version: card.version, home: card.home, deadline: card.deadline), body: card.what)
    guard let sealed = seal(message, for: phone) else { return false }
    let envelope = PushEnvelope.alert(sealed, category: "loci.card", thread: mac, collapse: card.id.description)
    return await deliver(envelope, to: registration.target(registration.token), of: phone)
  }

  private func withdraw(_ card: EntityID, from phone: PairedPhone, _ registration: PushRegistration) async {
    guard let sealed = seal(message(.withdraw(card), body: ""), for: phone) else { return }
    _ = await deliver(.background(sealed, thread: mac), to: registration.target(registration.token), of: phone)
  }

  private func endCountdowns(of phone: PairedPhone, _ registration: PushRegistration, open: [NextUp]) async {
    let time = now()
    for activity in registration.activities where !ledger.ended.contains(activity.token) {
      guard case .countdown(let id) = activity.activity else { continue }
      let card = open.first { $0.id == id }
      guard card == nil || card.flatMap(\.deadline).map({ $0 <= time }) == true else { continue }
      let envelope = PushEnvelope.activity(event: .end, state: nil, at: time, dismissal: time)
      if await deliver(envelope, to: registration.target(activity.token), of: phone) {
        ledger.ended.insert(activity.token)
      }
    }
  }

  /// Takes the deck again when the next countdown runs out, so its activity ends even if nothing else changes.
  private func wakeAtNextDeadline() {
    waking?.cancel()
    let time = now()
    guard let next = cards.compactMap(\.deadline).filter({ $0 > time }).min() else { return }
    let wait = Duration.milliseconds(next.millisecondsSince1970 - time.millisecondsSince1970)
    let clock = clock
    waking = Task { [weak self] in
      guard (try? await clock.sleep(for: wait)) != nil, let self else { return }
      await self.take(self.cards)
    }
  }

  /// A phone asked something in `conversation`: when the turn it began ends with an answer, that phone, and no
  /// other, is told; meanwhile its answering activity follows the kind of work.
  func asked(by phone: PhoneID, in conversation: ConversationRef) {
    let host = host
    let clock = clock
    following.append(
      Task { [weak self] in
        await withTaskGroup(of: Void.self) { group in
          group.addTask {
            var started: Timestamp?
            var kind: DoingKind?
            for await feed in host.subscribe(OneConversation(conversation)) {
              guard case .value(let talk) = feed else { continue }
              if let turn = talk.turn {
                started = started ?? turn.startedAt
                let now = Doing(turn.messages).kind
                if now != kind {
                  kind = now
                  await self?.working(now, since: turn.startedAt, on: phone)
                }
              } else if let started {
                await self?.answered(talk, since: started, in: conversation, on: phone)
                return
              }
            }
          }
          group.addTask { try? await clock.sleep(for: Self.patience) }
          await group.next()
          group.cancelAll()
        }
      })
  }

  private func working(_ kind: DoingKind, since start: Timestamp, on id: PhoneID) async {
    guard let (phone, registration) = await registered(id) else { return }
    for activity in registration.activities where activity.activity == .reply {
      guard let state = try? JSONEncoder().encode(ReplyActivityState(startedAt: start, doing: kind)) else { continue }
      _ = await deliver(
        .activity(event: .update, state: state, at: now()), to: registration.target(activity.token), of: phone)
    }
  }

  private func answered(
    _ talk: Conversation, since start: Timestamp, in conversation: ConversationRef, on id: PhoneID
  ) async {
    guard let (phone, registration) = await registered(id) else { return }
    let time = now()
    for activity in registration.activities where activity.activity == .reply {
      _ = await deliver(
        .activity(event: .end, state: nil, at: time, dismissal: time), to: registration.target(activity.token),
        of: phone)
    }
    guard let answer = Self.answer(in: talk, since: start),
      let sealed = seal(message(.reply(conversation), body: answer), for: phone)
    else { return }
    _ = await deliver(
      .alert(sealed, category: "loci.reply", thread: mac), to: registration.target(registration.token), of: phone)
  }

  /// The beginning of what the companion answered after `start`, short enough for a notification.
  static func answer(in talk: Conversation, since start: Timestamp) -> String? {
    let replies = talk.entries.compactMap { entry -> String? in
      guard case .message(let message) = entry, message.at >= start, case .reply(let text) = message.body else {
        return nil
      }
      return text
    }
    let text = replies.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    return text.count > 180 ? String(text.prefix(179)) + "…" : text
  }

  private func registered(_ id: PhoneID) async -> (PairedPhone, PushRegistration)? {
    guard let phone = await phones().first(where: { $0.phone.id == id }), let registration = phone.push else {
      return nil
    }
    return (phone, registration)
  }

  private func message(_ kind: PushMessage.Kind, body: String) -> PushMessage {
    let time = now()
    return PushMessage(
      id: newID(), kind: kind, title: companion, body: body, sentAt: time,
      expires: Timestamp(millisecondsSince1970: time.millisecondsSince1970 + Self.life))
  }

  private func seal(_ message: PushMessage, for phone: PairedPhone) -> Data? {
    try? PushKey(mac: key, phone: phone.publicKey).seal(message)
  }

  /// Whether the relay took it. A token Apple no longer knows is forgotten; a relay that does not forward pushes
  /// is said once in the log.
  private func deliver(_ envelope: PushEnvelope, to target: PushTarget, of phone: PairedPhone) async -> Bool {
    switch await relay.push(envelope, to: target) {
    case .sent: return true
    case .tokenGone:
      await gone(phone.phone.id)
      return false
    case .unsupported:
      Self.log.notice("the relay does not forward pushes")
      return false
    case .failed(let reason):
      Self.log.error("a push failed: \(reason, privacy: .public)")
      return false
    }
  }

  private func save() {
    do {
      try ledgerFile.save(ledger)
    } catch {
      Self.log.error("could not keep the push ledger: \(error.localizedDescription, privacy: .public)")
    }
  }
}

extension PushRegistration {
  func target(_ token: Data) -> PushTarget {
    PushTarget(token: token, environment: environment, topic: topic)
  }
}
