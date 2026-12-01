import AppKit
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// CO-S3: a book opened into its builder, over a conversation ending in Loci's question, settles instead of
/// laying the window out again and again until AppKit gives up on it.
@MainActor
@Suite(.serialized, .onStage)
struct BuilderOpeningTests {
  @Test func aBuilderGrowingOutOfItsBookOverAShortConversationSettles() async throws {
    let reply = [
      "你的底子我直接从档案带过来了：几年后端、日常排障都熟，跳过入门，这部分不再重复问。",
      "不过开写前我得拦一句：时间有限，简历和第一批投递都还没动，这门课要是铺得太开，会把投递往后拖。",
      "所以先定一件事，再往下问深度和篇幅。",
    ].joined(separator: "\n\n")
    let conversation = CourseConversation.of([(false, "帮我写一门课：系统补全 Kubernetes 原理和 Operator 开发"), (true, reply)])
    let shown = BuilderShown(
      stage: .goal, fraction: 0.1, title: "Kubernetes", goal: try BuilderSamples.goal(0),
      question: try BuilderSamples.firstQuestion())
    let shelf = OpeningShelf()
    let size = CGSize(width: 1440, height: 900)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: 40, y: 40), size: size),
      styleMask: [.titled, .fullSizeContentView, .resizable, .closable], backing: .buffered, defer: false)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.contentView = NSHostingView(
      rootView: ShelfWithBuilder(shelf: shelf, shown: shown, conversation: conversation)
        .frame(width: size.width, height: size.height))
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    try await Task.sleep(for: .seconds(1))
    withAnimation(Motion.expand) { shelf.building = BuilderSamples.raft }
    try await Task.sleep(for: .seconds(4))

    #expect(window.isVisible)
  }
}

@Observable @MainActor private final class OpeningShelf {
  var building: EntityID?
}

private struct ShelfWithBuilder: View {
  let shelf: OpeningShelf
  let shown: BuilderShown
  let conversation: Conversation
  @State private var wish = ""
  @State private var draft: PassageDraft?
  @State private var arrived: Conversation?

  var body: some View {
    var books = CourseSamples.books
    books[0] = CourseBook(
      id: BuilderSamples.raft, title: "Kubernetes", subtitle: "", building: .init(stage: .goal, fraction: nil))
    return CoursesLayout(
      books: books, building: shelf.building,
      builder: { _ in
        CourseBuilder(shown: shown, actions: BuilderActions()) {
          ConversationView(
            conversation: arrived, draft: $draft, revealPassage: { _ in }, send: { _, _ in Done() }, stop: {},
            scale: .companion
          ) {
            if let question = shown.question { QuestionTail(question: question) }
          }
          .task {
            try? await Task.sleep(for: .milliseconds(150))
            arrived = conversation
          }
        }
      }, origin: .book(BuilderSamples.raft), wish: $wish, start: { _ in }, open: { _ in }, delete: { _ in })
  }
}
