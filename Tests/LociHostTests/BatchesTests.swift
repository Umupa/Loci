import Foundation
import Testing

@testable import LociHost

struct BatchesTests {
  @Test func runUnorderedDispatchesNextWorkWithoutHeadOfLineBlocking() async throws {
    let headGate = Latch(open: false)
    let recorder = OrderRecorder()

    await Batches.runUnordered(Array(0..<6), parallelism: 2) { index, value in
      if index == 0 {
        await headGate.wait()
      }
      return value * 10
    } keep: { index, output in
      await recorder.record(index: index, output: output)
      if index == 5 {
        await headGate.open()
      }
    }

    let seen = await recorder.indices
    #expect(seen.count == 6)
    #expect(seen.last == 0)
    #expect(Set(seen.dropLast()) == Set(1...5))
  }
}

private actor OrderRecorder {
  private(set) var indices: [Int] = []

  func record(index: Int, output: Int) {
    indices.append(index)
  }
}
