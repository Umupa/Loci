import LociGlance
import LociReaderKit
import SwiftUI

/// Where document cards open: the whole interface, which the open document floats over.
struct Documents {
  let space: Namespace.ID
  /// The card whose document is open.
  let shown: AnyHashable?
  /// The card hidden while its document is open or still closing back into it.
  let hidden: AnyHashable?
  let open: (AnyHashable, LociDocument) -> Void
}

extension EnvironmentValues {
  @Entry var documents: Documents?
  @Entry var floatedAtStart: LociDocument?
}

extension View {
  /// Lets the document cards inside open their documents over this view.
  func showingDocuments() -> some View {
    modifier(DocumentStage())
  }

  /// For a gallery of the screens: the interface first shows with the document written in `block`, as inside a
  /// `loci-doc` fence, floating over it.
  public func floating(atStart block: String) -> some View {
    environment(\.floatedAtStart, LociDocument(block: block))
  }
}

private struct DocumentStage: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.floatedAtStart) private var start
  @Namespace private var space
  @State private var shown: (id: AnyHashable, document: LociDocument)?
  @State private var hidden: AnyHashable?

  func body(content: Content) -> some View {
    content
      .environment(
        \.documents,
        Documents(space: space, shown: shown?.id, hidden: hidden ?? shown?.id) { id, document in
          hidden = id
          withAnimation(reduceMotion ? Motion.glide(reduced: true) : Self.open) { shown = (id, document) }
        }
      )
      .accessibilityHidden(shown != nil)
      .onAppear { if let start { shown = (AnyHashable(start.markdown), start) } }
      .overlay {
        if let shown {
          DocumentFloat(document: shown.document, id: shown.id, space: space, close: close)
        }
      }
  }

  private func close() {
    withAnimation(reduceMotion ? Motion.glide(reduced: true) : Self.close) {
      shown = nil
    } completion: {
      if shown == nil { hidden = nil }
    }
  }

  private static let open = Animation.spring(duration: 0.5, bounce: 0.16)
  private static let close = Animation.spring(duration: 0.4, bounce: 0)
}

/// Behind the document: the interface, blurred and veiled; tapping it closes the document.
private struct FloatBackdrop: View {
  let close: () -> Void

  var body: some View {
    Rectangle().fill(.ultraThinMaterial)
      .overlay(Ink.paperVeil.opacity(0.15))
      .contentShape(Rectangle())
      .onTapGesture(perform: close)
      .ignoresSafeArea()
      .transition(.opacity)
      .accessibilityLabel(Text(.mobile("chat.closeDocument")))
      .accessibilityAddTraits(.isButton)
  }
}

/// A document grown out of its card and floating over the conversation, which blurs behind it, with room left
/// around it. Tapping beside it or pulling it down from its top puts it back into the card.
private struct DocumentFloat: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let document: LociDocument
  let id: AnyHashable
  let space: Namespace.ID
  let close: () -> Void
  @State private var pull: CGFloat = 0
  @State private var height: CGFloat?

  /// How far past its top the document is pulled before letting go closes it.
  static let closingPull: CGFloat = 84

  var body: some View {
    GeometryReader { proxy in
      let room = proxy.size.height - Self.margin * 2
      ZStack {
        FloatBackdrop(close: close)
        paper(room: room)
          .padding(.horizontal, Metrics.gutter)
          .padding(.vertical, Self.margin)
          .transition(.opacity)
      }
    }
    .accessibilityAction(.escape, close)
  }

  /// Room above and below the paper, inside the safe area, where the conversation shows through.
  static let margin: CGFloat = 28

  /// As tall as the document, up to `room`, past which it scrolls.
  private func paper(room: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous)
    return ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if let title = document.title {
          Text(verbatim: title).font(.system(size: 28, weight: .bold, design: .serif)).foregroundStyle(Ink.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        ReplyWords(markdown: document.body)
      }
      .padding(.horizontal, 22)
      .padding(.top, 30)
      .padding(.bottom, 40)
      .frame(maxWidth: 680, alignment: .leading)
      .frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
    }
    .frame(height: min(height ?? room, room))
    .scrollIndicators(.hidden)
    .onScrollGeometryChange(for: CGFloat.self) { geometry in
      max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
    } action: { _, pulled in
      pull = pulled
    }
    .onScrollPhaseChange { old, new in
      if old == .interacting, new != .interacting, pull > Self.closingPull { close() }
    }
    .overlay(alignment: .top) {
      Capsule().fill(Ink.lineStrong).frame(width: 36, height: 5).padding(.top, 8).allowsHitTesting(false)
    }
    .clipShape(shape)
    .cardFace(corner: Metrics.cardCorner)
    .scaleEffect(reduceMotion ? 1 : 1 - min(pull, Self.closingPull * 2) / 1400, anchor: .bottom)
    .matchedGeometryEffect(id: id, in: space)
  }
}
