import AppKit
import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// UI-S2, UI-S10: settings in the window, their sections down the sidebar, and with the sidebar away; in light and
/// dark.
@MainActor
@Suite(.serialized, .onStage)
struct SettingsSnapshots {
  @Test(arguments: Snapshot.Appearance.allCases)
  func general(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot("settings-window-general", at: .general, appearance: appearance)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func modelServices(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot("settings-window-models", at: .models, appearance: appearance) { window in
      window.contentView.map(Self.hasPromptEditor) ?? false
    }
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func generalInEnglish(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot("settings-window-general-en", at: .general, appearance: appearance, english: true)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func withTheSidebarAway(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot(
      "settings-sidebar-away", at: .general, appearance: appearance, sidebar: false,
      size: CGSize(width: 900, height: 640))
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func inTheSmallestWindow(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot(
      "settings-smallest", at: .media, appearance: appearance, sidebar: false, size: Size.windowMinimum)
  }

  private static func shoot(
    _ name: String, at section: SettingsSection, appearance: Snapshot.Appearance, english: Bool = false,
    sidebar: Bool = true, size: CGSize = LibrarySnapshots.window,
    until ready: (@MainActor (NSWindow) -> Bool)? = nil
  ) async throws {
    let defaults = LibrarySnapshots.defaults(panel: false)
    defaults.set(sidebar, forKey: "sidebarShown")
    let window = WindowState(place: .settings(section))
    let view = MachineWindow(memory: WindowMemory(recall: { window }, remember: { _ in }))
      .lociHost(
        FakeHost(try Sample(problems: false), library: try SampleLibrary(), modelSettings: SampleModelAccess())
      )
      .environment(\.dataReset, DataReset {})
      .environment(\.signIns, FakeSignIns(answer: .using(.chrome)))
      .defaultAppStorage(defaults)
    let file = try await Snapshot.render(
      view, named: name, size: size, appearance: appearance, locale: Locale(identifier: english ? "en" : "zh-Hans"),
      settle: .seconds(1), until: ready, steady: ready != nil)
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  /// The model services have loaded: their translation prompts are on the page.
  private static func hasPromptEditor(in view: NSView) -> Bool {
    view is NSTextView || view.subviews.contains(where: hasPromptEditor)
  }
}
