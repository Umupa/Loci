import AppKit
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// FB-S2–FB-S4: the feedback card over the window it pictured, with a box drawn and a line written; in light and
/// dark.
@MainActor
@Suite(.serialized, .onStage)
struct FeedbackSnapshots {
  @Test(arguments: Snapshot.Appearance.allCases)
  func theCardOverTheWindowItPictured(appearance: Snapshot.Appearance) async throws {
    let picture = try #require(Self.window(dark: appearance == .dark))
    let draft = FeedbackDraft(
      picture: picture,
      window: FeedbackWindow(place: "talk", machine: nil, width: 1040, height: 640, dark: appearance == .dark))
    let view = ZStack {
      Image(decorative: picture, scale: 2).resizable()
      FeedbackSheet(
        draft: draft, note: "回复流式输出时侧边栏会跳一下", boxes: [CGRect(x: 0.03, y: 0.18, width: 0.22, height: 0.2)],
        send: { _, _ in }, cancel: {})
    }
    let file = try await Snapshot.render(view, named: "feedback-sheet", appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  /// A stand-in for a pictured window: the sidebar, a few rows and a reply.
  private static func window(dark: Bool) -> CGImage? {
    let mock = HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(0..<7) { row in
          RoundedRectangle(cornerRadius: 6).fill(Palette.fill).frame(width: row == 0 ? 120 : 160, height: 22)
        }
        Spacer()
      }
      .padding(20)
      .frame(width: 240)
      .background(Palette.fill).background(Palette.canvas)
      VStack(alignment: .leading, spacing: 14) {
        ForEach(0..<6) { line in
          RoundedRectangle(cornerRadius: 4).fill(Palette.inkFaint.opacity(0.5))
            .frame(width: [520, 600, 440, 580, 360, 500][line], height: 12)
        }
        Spacer()
        Capsule().fill(Palette.fill).frame(height: 44)
      }
      .padding(40)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Palette.canvas)
    }
    .frame(width: 1040, height: 640)
    .environment(\.colorScheme, dark ? .dark : .light)
    var picture: CGImage?
    NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
      let renderer = ImageRenderer(content: mock)
      renderer.scale = 2
      picture = renderer.cgImage
    }
    return picture
  }
}
