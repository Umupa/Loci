import Foundation
import LociMedia
import LociModel

/// Links read a moment ago for the import panel, plus decoded `MediaInfo` per active item so download and
/// recognition stages reuse parsed metadata without re-probing the site or re-decoding multi-megabyte JSON.
actor Probes {
  static let kept = 32

  struct Probe: Sendable {
    let info: MediaInfo
    let json: Data
    let cover: FetchedFile?
  }

  private var probes: [(url: URL, probe: Probe)] = []
  private var itemInfos: [(item: EntityID, info: MediaInfo)] = []

  func keep(_ probe: Probe, for url: URL) {
    probes.removeAll { $0.url == url }
    probes.append((url, probe))
    if probes.count > Self.kept { probes.removeFirst(probes.count - Self.kept) }
  }

  func peek(_ url: URL) -> Probe? {
    probes.first { $0.url == url }?.probe
  }

  /// The probe of `url`, which is then forgotten.
  func take(_ url: URL) -> Probe? {
    guard let index = probes.firstIndex(where: { $0.url == url }) else { return nil }
    return probes.remove(at: index).probe
  }

  func rememberInfo(_ info: MediaInfo, for item: EntityID) {
    itemInfos.removeAll { $0.item == item }
    itemInfos.append((item, info))
    if itemInfos.count > Self.kept { itemInfos.removeFirst(itemInfos.count - Self.kept) }
  }

  func info(for item: EntityID) -> MediaInfo? {
    itemInfos.first { $0.item == item }?.info
  }

  func forgetInfo(for item: EntityID) {
    itemInfos.removeAll { $0.item == item }
  }
}

extension LibraryContext {
  /// The last way something was taken in, or the first default.
  var lastChoice: ImportChoice {
    var choice = settings.importChoice ?? .first(readerLanguage: targetLanguage, speechModel: speechModel)
    if let language = translationSettings.language { choice.translation?.language = language }
    return choice
  }

  /// How an item was taken in; `nil` for one taken in before choices were kept.
  func choice(of item: EntityID) -> ImportChoice? {
    try? store.importChoice(of: item)
  }
}
