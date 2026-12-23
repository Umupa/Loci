import AppKit
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// FB-S3, FB-S4, FB-S9, FB-S11, FB-S12: the feedback card over the window it pictured, written in and with a box drawn, while it
/// sends and once it has to wait, and the picture opened to be marked up; in light and dark.
@MainActor
@Suite(.serialized, .onStage)
struct FeedbackSnapshots {
  @Test(arguments: Snapshot.Appearance.allCases)
  func theCardOverTheWindowItPictured(appearance: Snapshot.Appearance) async throws {
    let pasted = try Self.pasted()
    try await Self.shoot("feedback-sheet", appearance: appearance) { draft in
      FeedbackSheet(
        draft: draft,
        form: FeedbackForm(
          kind: .performance, title: "回复流式输出时侧边栏会跳一下",
          details: "## 怎么出现\n- 滚到底再来一条**回复**\n- 侧边栏大概跳 `20pt`\n> 只在 *暗色* 下", added: [pasted]),
        boxes: [CGRect(x: 0.03, y: 0.18, width: 0.22, height: 0.2)], send: { _ in }, cancel: {})
    }
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func theCardStaysWhileItSendsAndSaysWhenItHasToWait(appearance: Snapshot.Appearance) async throws {
    for state in [FeedbackState.sending, .waiting] {
      try await Self.shoot("feedback-sheet-\(state)", appearance: appearance, state: state) { draft in
        FeedbackSheet(
          draft: draft, form: FeedbackForm(kind: .other, title: "回复流式输出时侧边栏会跳一下"), send: { _ in },
          cancel: {})
      }
    }
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func thePictureOpenedToBeMarkedUp(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot("feedback-sheet-marking", appearance: appearance) { draft in
      FeedbackSheet(
        draft: draft, boxes: [CGRect(x: 0.03, y: 0.18, width: 0.22, height: 0.2)], marking: true, send: { _ in },
        cancel: {})
    }
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func whatBecameOfTheFeedbackJustSent(appearance: Snapshot.Appearance) async throws {
    let view = VStack(spacing: 0) {
      FeedbackNoticeView(notice: .opened(URL(string: "https://github.com/o/r/issues/51")!)) {}
      FeedbackNoticeView(notice: .waiting) {}
      FeedbackNoticeView(notice: .lost) {}
    }
    .padding(Spacing.m)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    try await Snapshot.render(
      view, named: "feedback-notice", size: CGSize(width: 420, height: 190), appearance: appearance)
  }

  /// A picture as another screenshot tool leaves it on the pasteboard.
  private static func pasted() throws -> Data {
    let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
      NSColor.systemTeal.setFill()
      rect.fill()
      NSColor.white.setFill()
      NSBezierPath(roundedRect: rect.insetBy(dx: 40, dy: 50), xRadius: 12, yRadius: 12).fill()
      return true
    }
    return try #require(FeedbackImages.png(image))
  }

  private static func shoot(
    _ name: String, appearance: Snapshot.Appearance, state: FeedbackState = .writing,
    sheet: (FeedbackDraft) -> FeedbackSheet
  ) async throws {
    let picture = try #require(Self.window(dark: appearance == .dark))
    let draft = FeedbackDraft(
      picture: picture,
      window: FeedbackWindow(place: "library", machine: nil, width: 1040, height: 640, dark: appearance == .dark),
      placeName: Place.library(nil).feedbackName, version: "1.8.20", state: state)
    let view = ZStack {
      Image(decorative: picture, scale: 2).resizable()
      sheet(draft)
    }
    let file = try await Snapshot.render(view, named: name, appearance: appearance)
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
