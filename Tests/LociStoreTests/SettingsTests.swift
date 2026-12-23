import Foundation
import LociModel
import Testing

@testable import LociStore

struct SettingsTests {
  @Test func aFolderWithoutSettingsHasNoChoices() throws {
    try withStore { store in
      let settings = try store.settings()

      #expect(settings == HostSettings())
    }
  }

  @Test func settingsReadBackAfterSaving() throws {
    try withStore { store in
      try store.changeSettings { settings in
        settings.speechModel = .recommended
        settings.browserLogin = .chrome
      }

      let read = try store.settings()
      #expect(read.speechModel == .recommended)
      #expect(read.browserLogin == .chrome)
    }
  }

  @Test func unknownFieldsFromEarlierVersionsAreIgnoredAndTheRestKept() throws {
    try withStore { store in
      try store.writeFile(
        "settings.json",
        #"{"agent":"grok","defaultRuntimes":{"main":{"provider":"codex"}},"browserLogin":"chrome","speechModel":"base"}"#
      )

      let read = try store.settings()
      #expect(read.browserLogin == .chrome)
      #expect(read.speechModel == .base)
    }
  }

  @Test func aFieldThatCannotBeReadIsLeftUnchosen() throws {
    try withStore { store in
      try store.writeFile("settings.json", #"{"speechModel":"unknown","browserLogin":"chrome"}"#)

      let read = try store.settings()
      #expect(read.speechModel == nil)
      #expect(read.browserLogin == .chrome)
    }
  }

  @Test func aSettingsFileThatCannotBeReadIsReported() throws {
    try withStore { store in
      try store.writeFile("settings.json", "{ not json")

      #expect(throws: StoreError.self) { try store.settings() }
    }
  }

  @Test func savingReplacesASettingsFileThatCannotBeRead() throws {
    try withStore { store in
      try store.writeFile("settings.json", "{ not json")

      try store.changeSettings { $0.speechModel = .recommended }

      #expect(try store.settings().speechModel == .recommended)
    }
  }
}
