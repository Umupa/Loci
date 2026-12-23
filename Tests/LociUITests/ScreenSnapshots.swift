import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// Every screen in light and dark, for looking at. Each test also checks that something was drawn.
@MainActor
@Suite(.serialized, .onStage)
struct ScreenSnapshots {
  static func shoot(
    _ name: String, _ view: some View, appearance: Snapshot.Appearance, english: Bool = false,
    size: CGSize = Snapshot.windowSize, drawnAtLeast bytes: Int = 10_000
  ) async throws {
    let file = try await Snapshot.render(
      view, named: name, size: size, appearance: appearance, locale: Locale(identifier: english ? "en" : "zh-Hans"))
    #expect(try Data(contentsOf: file).count > bytes)
  }

  static let wide = CGSize(width: 1240, height: 800)

  static func root(_ sample: Sample, at window: WindowState) -> some View {
    MachineWindow(memory: WindowMemory(recall: { window }, remember: { _ in })).lociHost(FakeHost(sample))
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func highlightsPanel(appearance: Snapshot.Appearance) async throws {
    let sample = try Sample(problems: false)
    let text = ReadingText(markdown: sample.text)
    let notes = PlacedNote.place(sample.notes, in: text)
    let panel = ReaderPanel(
      content: .item(sample.borg.id), notes: notes, keyPoints: nil, openKeyPoint: { _ in }, tab: .constant(.highlights),
      chosen: ChosenNote(note: notes[1].id, serial: 1), reveal: { _ in }, collapse: {}
    )
    .lociHost(FakeHost(sample))
    try await Self.shoot("highlights-panel", panel, appearance: appearance, size: CGSize(width: 384, height: 640))
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func selectionBar(appearance: Snapshot.Appearance) async throws {
    let actions = PassageActions(highlight: { _ in nil }, note: .ignored)
    let bar = PassageBar(actions: actions, mode: .selection(NSRange()), typing: {}, done: {})
      .padding(Spacing.xl)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.canvas)
    try await Self.shoot(
      "selection-bar", bar, appearance: appearance, size: CGSize(width: 320, height: 120), drawnAtLeast: 3_000)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func library(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot(
      "library", Self.root(try Sample(problems: false), at: WindowState(place: .library(nil))), appearance: appearance)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func libraryInEnglish(appearance: Snapshot.Appearance) async throws {
    try await Self.shoot(
      "library-en", Self.root(try Sample(problems: false), at: WindowState(place: .library(nil))),
      appearance: appearance, english: true)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func item(appearance: Snapshot.Appearance) async throws {
    let sample = try Sample(problems: false)
    let window = WindowState(place: .library(nil), pages: [.item(sample.borg.id)])
    try await Self.shoot("item", Self.root(sample, at: window), appearance: appearance, size: Self.wide)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func problems(appearance: Snapshot.Appearance) async throws {
    let list = ProblemList(health: try Sample().health).background(Palette.well)
    try await Self.shoot("problems", list, appearance: appearance)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func damagedDatabase(appearance: Snapshot.Appearance) async throws {
    let view = StartupProblemView(problem: .database(.databaseUnreadable("file is not a database")), rebuild: {})
    try await Self.shoot("startup-unreadable", view, appearance: appearance)
  }

  /// UI-S10, RS-S1.
  @Test(arguments: Snapshot.Appearance.allCases)
  func generalSettings(appearance: Snapshot.Appearance) async throws {
    let view = GeneralSettingsPage(version: AppVersion(number: "1.1.0", build: "412")).lociHost(FakeHost(try Sample()))
      .environment(\.dataReset, DataReset {}).environment(\.signIns, FakeSignIns(answer: .using(.chrome)))
    try await Self.shoot("settings-general", view, appearance: appearance, size: CGSize(width: 800, height: 600))
  }
}
