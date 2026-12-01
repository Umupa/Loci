/// The Return key on the soft keyboard, read from what it did to the composer's text: one line break added and
/// nothing else. A pasted line break comes with other words, so it stays.
struct ComposerReturn: Equatable {
  /// The text as it was before the key, which is what goes out.
  let text: String

  init?(from old: String, to new: String) {
    guard new.count == old.count + 1 else { return nil }
    let kept = zip(old, new).prefix { $0 == $1 }.count
    var without = new
    let index = without.index(without.startIndex, offsetBy: kept)
    guard without.remove(at: index) == "\n", without == old else { return nil }
    text = old
  }
}
