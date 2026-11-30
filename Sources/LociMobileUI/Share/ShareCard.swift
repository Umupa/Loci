import LociGlance
import SwiftUI

/// What the share sheet shows when a link is shared to Loci: where it is from, a line for why it is kept, and
/// the amber 「存进资料库」. Keeping it hands back the sentence, blank as `nil`; the sheet closes at once and the
/// link goes to the Mac behind it.
public struct ShareCard: View {
  let input: SharedInput?
  let paired: Bool
  let keep: (String?) -> Void
  @State private var why = ""
  @State private var height: CGFloat = 0
  @FocusState private var writing: Bool

  public init(input: SharedInput?, paired: Bool, keep: @escaping (String?) -> Void) {
    self.input = input
    self.paired = paired
    self.keep = keep
  }

  /// The card is as tall as what it shows: the sheet it is in fits it, and the share extension reports the same
  /// height as its preferred size.
  public var body: some View {
    VStack(spacing: Metrics.gap) {
      if let input {
        header(input)
        if paired {
          TextField(text: $why, axis: .vertical) { Text(.share("share.why")) }
            .font(Typeface.body)
            .foregroundStyle(Ink.ink)
            .lineLimit(1...3)
            .focused($writing)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .lociGlass(in: .rect(cornerRadius: Metrics.composer / 2, style: .continuous))
            .submitLabel(.done)
            .onSubmit(save)
          Button(action: save) {
            Text(.share("share.keep"))
              .font(Typeface.label)
              .foregroundStyle(Ink.onAccent)
              .frame(maxWidth: .infinity)
              .frame(height: Metrics.composer)
              .background(Ink.accent, in: .capsule)
              .contentShape(.capsule)
          }
          .buttonStyle(.plain)
        } else {
          quiet(.share("share.pairFirst"))
        }
      } else {
        quiet(.share("share.noLink"))
      }
    }
    .padding(.horizontal, Metrics.gutter)
    .padding(.top, Self.grabber)
    .padding(.bottom, Metrics.gutter)
    .fixedSize(horizontal: false, vertical: true)
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
    .frame(maxHeight: .infinity, alignment: .top)
    .background { Backdrop() }
    .presentationDetents(height > 0 ? [.height(height)] : [.medium])
  }

  /// Room at the top for the sheet's grabber.
  static let grabber: CGFloat = 28

  private func header(_ input: SharedInput) -> some View {
    HStack(alignment: .top, spacing: 12) {
      SiteBadge(site: input.url.host() ?? input.url.absoluteString, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: input.title ?? input.url.host() ?? input.url.absoluteString)
          .font(Typeface.panelTitle).foregroundStyle(Ink.ink).lineLimit(2)
        Text(verbatim: input.url.host() ?? input.url.absoluteString)
          .font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 6)
  }

  private func quiet(_ words: LocalizedStringResource) -> some View {
    Text(words)
      .font(Typeface.body)
      .foregroundStyle(Ink.inkMuted)
      .frame(maxWidth: .infinity)
      .frame(height: Metrics.composer)
      .lociGlass(in: .capsule)
  }

  private func save() {
    let sentence = why.trimmingCharacters(in: .whitespacesAndNewlines)
    keep(sentence.isEmpty ? nil : sentence)
  }
}
