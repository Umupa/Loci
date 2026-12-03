import LociModel

/// What the person sends from a composer: the words, the passage they ask about, and the pictures already handed
/// to the host.
struct OutgoingMessage: Equatable {
  var text: String
  var passage: Passage?
  var pictures: [Upload] = []
}
