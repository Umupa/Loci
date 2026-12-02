import LociGlance
import LociModel
import SwiftUI

/// What the reader of an article can show: nothing yet while its text is on the way, the text, or why it cannot
/// be had, so a page is never left blank.
enum ReadingStatus: Equatable {
  case waiting
  case text(String)
  case unreachable(Unreachable)

  init(_ feed: Feed<ItemPage>?) {
    switch feed {
    case nil: self = .waiting
    case .value(let page): self = page.text.map(ReadingStatus.text) ?? .unreachable(.noText)
    case .unavailable(let error): self = .unreachable(Unreachable(error))
    }
  }
}

/// Why what was opened cannot be read or played.
enum Unreachable: Equatable {
  /// The Mac cannot be reached, and this was never kept on the phone.
  case offline
  /// The Mac has no text for it yet, such as while it is still being fetched.
  case noText
  case failed

  init(_ error: HostError) {
    self = error == .offline ? .offline : .failed
  }
}

/// Over a page that has nothing to show: a spinner while it waits, otherwise one line saying why.
struct ReaderNote: View {
  @Environment(\.mac) private var mac
  let unreachable: Unreachable?

  var body: some View {
    Group {
      if let unreachable {
        Text(line(unreachable))
          .font(Typeface.body).foregroundStyle(Ink.inkMuted)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 40)
      } else {
        ProgressView().tint(Ink.inkMuted)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func line(_ unreachable: Unreachable) -> LocalizedStringResource {
    switch unreachable {
    case .offline: .mobile("reader.offline \(mac?.machine.name ?? "Mac")")
    case .noText: .mobile("reader.noText")
    case .failed: .mobile("reader.failed")
    }
  }
}
