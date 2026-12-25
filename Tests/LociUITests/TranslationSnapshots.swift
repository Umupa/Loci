import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// The Borg article, with sections, a list and a prompt in a code block, with its translation beside each passage
/// and in place of it, in light and dark.
@MainActor
@Suite(.serialized, .onStage)
struct TranslationSnapshots {
  static func window(
    _ mode: SubtitleMode?, translated: Bool = true, order: SubtitleStyle.BilingualOrder = .translationAbove
  ) throws -> some View {
    var sample = try Sample(problems: false)
    sample.text = Sample.borgLonger
    sample.translation = try Sample.borgLongerInChinese()
    if !translated { sample.translation = try ArticleTranslation(language: "zh-Hans", passages: []) }
    let defaults = UserDefaults(suiteName: "loci-translation-snapshots-\(order.rawValue)") ?? .standard
    defaults.set((mode ?? .both).rawValue, forKey: SubtitleMode.key)
    var style = SubtitleStyle.standard
    style.order = order
    defaults.set(style.rawValue, forKey: SubtitleStyle.key)
    let window = WindowState(place: .library(nil), pages: [.item(sample.borg.id)])
    return ScreenSnapshots.root(sample, at: window).defaultAppStorage(defaults)
  }

  /// Tall enough to show the whole article.
  static let size = CGSize(width: 1240, height: 1560)

  @Test(arguments: Snapshot.Appearance.allCases)
  func sideBySide(appearance: Snapshot.Appearance) async throws {
    try await ScreenSnapshots.shoot(
      "article-both", try Self.window(.both), appearance: appearance, size: Self.size)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func originalFirst(appearance: Snapshot.Appearance) async throws {
    try await ScreenSnapshots.shoot(
      "article-original-first", try Self.window(.both, order: .originalAbove), appearance: appearance,
      size: Self.size)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func translationAlone(appearance: Snapshot.Appearance) async throws {
    try await ScreenSnapshots.shoot(
      "article-translation", try Self.window(.translation), appearance: appearance, size: Self.size)
  }
}
