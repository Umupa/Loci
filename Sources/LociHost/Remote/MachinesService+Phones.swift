import Foundation
import LociModel
import LociRemote
import LociStore

extension MachinesService {
  public func remove(_ phone: PhoneID) async {
    await forget(phone)
  }

  /// Adds a phone that just paired, or updates its name if it was already there.
  func add(_ phone: Phone, key: Data) async {
    let paired = PairedPhone(phone: phone, publicKey: key, pairedAt: now())
    if let index = phones.firstIndex(where: { $0.phone.id == phone.id }) {
      phones[index] = paired
    } else {
      phones.append(paired)
    }
    savePhones()
    await sleepGuard.keepAwake(true)
    publishRoster()
  }

  /// Removes a phone: it leaves the roster before the first suspension, so it cannot open this Mac again,
  /// then each of its connections is told and closed.
  func forget(_ phone: PhoneID) async {
    guard let index = phones.firstIndex(where: { $0.phone.id == phone }) else { return }
    phones.remove(at: index)
    savePhones()
    publishRoster()
    await gateway?.disconnect(.phone(phone))
    await sleepGuard.keepAwake(await isServing)
  }

  /// Keeps how to push to a paired phone; a caller no longer in the list is not kept.
  func register(_ registration: PushRegistration, for phone: PhoneID) {
    guard let index = phones.firstIndex(where: { $0.phone.id == phone }) else { return }
    phones[index].push = registration
    savePhones()
  }

  /// Apple no longer takes pushes for the phone's token: nothing more is sent until it registers again.
  func pushGone(for phone: PhoneID) {
    guard let index = phones.firstIndex(where: { $0.phone.id == phone }), phones[index].push != nil else { return }
    phones[index].push = nil
    savePhones()
  }

  private func savePhones() {
    do {
      try phoneList.save(phones)
    } catch {
      Self.log.error("could not save the phones: \(error.localizedDescription, privacy: .public)")
    }
  }
}
