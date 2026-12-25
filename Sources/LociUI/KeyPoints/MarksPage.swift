import AppKit
import LociModel
import SwiftUI

/// The highlights page of the panel beside an item: the thought on the whole of it, then the key points the model
/// picked and the highlights the reader left, in one list in the order they come. Key points are picked by
/// themselves once the item is ready; while they are, their rows shimmer in place.
struct MarksPage: View {
  @Environment(\.host) private var host
  @Environment(\.changesAllowed) private var changesAllowed
  let content: ContentRef
  /// The item, for the card of the thought on the whole of it.
  let item: Item?
  let whole: Note?
  /// `nil` for what has no key points, such as a paper.
  let keyPoints: KeyPointsPage?
  let marks: [Mark]
  /// The item's pictures by their address, for highlights over pictures.
  var images: [String: NSImage] = [:]
  /// The video whose frames the key points show; `nil` for what is not a video.
  var video: Item?
  var frames: KeyPointFrames?
  /// How far through a key point playback is, `nil` when it is not playing; read as each row draws, so only the
  /// rows follow playback.
  var progress: (KeyPoint) -> Double? = { _ in nil }
  /// The highlight chosen last in the text.
  var chosen: ChosenNote?
  let openKeyPoint: (KeyPoint) -> Void
  let openNote: (PlacedNote) -> Void
  @State private var selected: EntityID?

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        Group {
          if marks.count < 200 {
            VStack(alignment: .leading, spacing: Spacing.xs) { rows }
          } else {
            LazyVStack(alignment: .leading, spacing: Spacing.xs) { rows }
          }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.bottom, Spacing.l)
      }
      .scrollIndicators(.never)
      .onChange(of: chosen, initial: true) { _, chosen in
        guard let chosen else { return }
        selected = chosen.note
        withAnimation(Motion.standard) { proxy.scrollTo(chosen.note.description, anchor: .center) }
      }
    }
    .task(id: OfferKey(item: content.item, ready: changesAllowed && keyPoints?.model != nil)) {
      guard changesAllowed, keyPoints?.model != nil, keyPoints?.keyPoints == nil, keyPoints?.picking == nil else {
        return
      }
      _ = try? await host.run(OfferKeyPoints(item: content.item))
    }
  }

  private struct OfferKey: Hashable {
    let item: EntityID
    let ready: Bool
  }

  @ViewBuilder private var rows: some View {
    if let item { WholeCard(item: item, thought: whole?.thought) }
    if let keyPoints {
      KeyPointsLine(item: content.item, page: keyPoints)
        .padding(.top, Spacing.xxs)
      if keyPoints.picking?.isRunning == true {
        ForEach(0..<keyPoints.choice.count.range.lowerBound, id: \.self) { _ in
          KeyPointPlaceholder(video: video != nil)
        }
        .transition(.opacity)
      }
    }
    ForEach(marks) { mark in
      switch mark {
      case .keyPoint(let number, let point):
        PlayingKeyPoint(
          video: video, point: point, number: number, frames: frames, progress: progress,
          open: { openKeyPoint(point) }
        )
        .id(mark.id)
      case .note(let placed):
        NoteCard(
          content: content, placed: placed, images: images, selected: selected == placed.id,
          writing: chosen?.writing == true && chosen?.note == placed.id,
          flash: chosen?.note == placed.id ? chosen?.serial : nil
        ) {
          selected = placed.id
          openNote(placed)
        }
        .id(mark.id)
      }
    }
  }
}

/// A key point's row, following how far playback has got through it.
private struct PlayingKeyPoint: View {
  let video: Item?
  let point: KeyPoint
  let number: Int
  let frames: KeyPointFrames?
  let progress: (KeyPoint) -> Double?
  let open: () -> Void

  var body: some View {
    KeyPointRow(media: video, point: point, number: number, progress: progress(point), frames: frames, open: open)
  }
}

/// A key point's row while it is still being picked: its shapes, shimmering.
private struct KeyPointPlaceholder: View {
  let video: Bool

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.s) {
      if video {
        Shimmer().frame(width: KeyPointRow.thumbnail.width, height: KeyPointRow.thumbnail.height)
          .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
      } else {
        Shimmer().frame(width: 3, height: 44).clipShape(Capsule())
      }
      VStack(alignment: .leading, spacing: 7) {
        Shimmer().frame(height: 12).frame(maxWidth: 170, alignment: .leading).clipShape(Capsule())
        Shimmer().frame(height: 10).frame(maxWidth: 210, alignment: .leading).clipShape(Capsule())
        Shimmer().frame(width: 64, height: 9).clipShape(Capsule())
      }
      .padding(.top, 3)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 9)
    .accessibilityHidden(true)
  }
}
