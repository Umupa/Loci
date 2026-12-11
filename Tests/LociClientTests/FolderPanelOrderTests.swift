import Foundation
import LociModel
import Testing

@testable import LociClient

struct FolderPanelOrderTests {
  static let mac = MachineFolderTests.peer("Mac Studio", key: 1).machine.id
  static let other = MachineFolderTests.peer("iMac", key: 2).machine.id
  static let project = Home.project(EntityID())

  @Test func aKeptOrderIsThereAfterARestart() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.panelOrder(on: Self.mac).keep([.panel("b"), .reading, .panel("a")], of: .chat)

      #expect(
        MachineFolder(root: folder.root).panelOrder(on: Self.mac).order(of: .chat) == [
          .panel("b"), .reading, .panel("a"),
        ])
    }
  }

  @Test func eachHomeAndEachMacKeepsItsOwnOrder() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.panelOrder(on: Self.mac).keep([.panel("b"), .panel("a")], of: .chat)
      try folder.panelOrder(on: Self.mac).keep([.panel("y"), .panel("x")], of: Self.project)

      #expect(folder.panelOrder(on: Self.mac).order(of: .chat) == [.panel("b"), .panel("a")])
      #expect(folder.panelOrder(on: Self.mac).order(of: Self.project) == [.panel("y"), .panel("x")])
      #expect(folder.panelOrder(on: Self.other).order(of: .chat) == [])
    }
  }

  @Test func forgettingTheMacForgetsItsOrder() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.panelOrder(on: Self.mac).keep([.panel("b"), .panel("a")], of: .chat)
      try folder.forget(Self.mac)

      #expect(folder.panelOrder(on: Self.mac).order(of: .chat) == [])
    }
  }

  @Test func anUnreadableOrderIsNoOrder() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.panelOrder(on: Self.mac).keep([.panel("a")], of: .chat)
      let file = folder.root.appending(path: "Machines").appending(path: Self.mac.fingerprint)
        .appending(path: "panel-order.json")
      try Data("{".utf8).write(to: file)

      #expect(folder.panelOrder(on: Self.mac).order(of: .chat) == [])
    }
  }

  @Test func repeatedReadsUseInMemoryCacheAndInvalidateWhenFileChangesOnDisk() throws {
    try MachineFolderTests.withFolder { folder in
      try folder.panelOrder(on: Self.mac).keep([.panel("b"), .panel("a")], of: .chat)
      let file = folder.root.appending(path: "Machines").appending(path: Self.mac.fingerprint)
        .appending(path: "panel-order.json")

      #expect(folder.panelOrder(on: Self.mac).order(of: .chat) == [.panel("b"), .panel("a")])
      let stamp = folder.fileStamp(file)
      #expect(folder.panelOrders.orders(at: file, stamp: stamp)?[Home.chat.folder] == [.panel("b"), .panel("a")])

      let updated = try JSONEncoder().encode([Home.chat.folder: [PanelPlace.panel("c")]])
      try updated.write(to: file, options: .atomic)
      #expect(folder.panelOrder(on: Self.mac).order(of: .chat) == [.panel("c")])

      try FileManager.default.removeItem(at: file)
      #expect(folder.panelOrder(on: Self.mac).order(of: .chat) == [])
    }
  }
}
