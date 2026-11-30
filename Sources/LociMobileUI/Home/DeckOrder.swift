/// Which card of a deck is in front, as the finger swipes through them: past the last comes the first again.
struct DeckOrder: Equatable {
  let count: Int
  private(set) var front = 0

  init(count: Int, front: Int = 0) {
    self.count = count
    self.front = count == 0 ? 0 : min(max(front, 0), count - 1)
  }

  mutating func next() {
    guard count > 0 else { return }
    front = (front + 1) % count
  }

  mutating func previous() {
    guard count > 0 else { return }
    front = (front + count - 1) % count
  }

  /// How far behind the front card the card at `index` lies: 0 for the front.
  func depth(of index: Int) -> Int {
    guard count > 0 else { return 0 }
    return (index - front + count) % count
  }
}
