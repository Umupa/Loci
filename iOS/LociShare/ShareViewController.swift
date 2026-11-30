import LociClient
import LociMobileUI
import LociModel
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The share sheet's Loci: takes the link from what was shared, keeps it in the shared folder's queue, closes,
/// and then tries to hand it to the Mac.
final class ShareViewController: UIViewController {
  private let folder = MachineFolder.shared(group: SharedGroup.id)

  override func viewDidLoad() {
    super.viewDidLoad()
    let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
    Task {
      let input = await Self.input(from: items)
      show(input)
    }
  }

  private func show(_ input: SharedInput?) {
    let mac = folder?.roster().first?.machine
    let card = ShareCard(input: input, paired: mac != nil) { [weak self] why in
      guard let input, let mac else { return }
      self?.keep(input, why: why, on: mac.id)
    }
    let hosting = UIHostingController(rootView: card)
    hosting.sizingOptions = .preferredContentSize
    addChild(hosting)
    hosting.view.frame = view.bounds
    hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(hosting.view)
    hosting.didMove(toParent: self)
  }

  private func keep(_ input: SharedInput, why: String?, on mac: MachineID) {
    guard let folder else { return }
    let link = SharedLink(id: EntityID(), machine: mac, url: input.url, why: why, at: Timestamp(.now))
    try? folder.queue(link)
    extensionContext?.completeRequest(returningItems: nil)
    guard let relay = (Bundle.main.object(forInfoDictionaryKey: "LociRelayURL") as? String).flatMap(URL.init),
      relay.scheme != nil
    else { return }
    ExpiringDelivery.deliver(link.id, from: folder, relay: relay, phone: UIDevice.current.name)
  }

  /// The shared item's links, texts and title, as `SharedInput` reads them.
  private static func input(from items: [NSExtensionItem]) async -> SharedInput? {
    var urls: [URL] = []
    var texts: [String] = []
    for provider in items.flatMap({ $0.attachments ?? [] }) {
      if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
        let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL
      {
        urls.append(url)
      } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
        let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String
      {
        texts.append(text)
      }
    }
    texts += items.compactMap { $0.attributedContentText?.string }
    let title = items.lazy.compactMap { $0.attributedTitle?.string }.first
    return SharedInput.link(urls: urls, texts: texts, title: title)
  }
}
