/// What changed, on disk or in what the host keeps in memory. A change says only what to read again,
/// never the new contents, so hearing about the same change twice does no harm.
public enum ContentChange: Hashable, Codable, Sendable {
  /// `item.json` or `content.md`, or the whole folder.
  case item(EntityID)
  case notes(ContentRef)
  /// What the reader has read or seen of this content changed. It lives in the database only.
  case reading(ContentRef)
  /// An item's job moved on: a stage started, progressed, waited, failed or finished. Nothing on disk to
  /// read again until a stage finishes, which also reports `item`.
  case job(EntityID)
  /// Components, speech models or media settings changed; they belong to no item.
  case media
  /// A follow was added or removed, was opened, or brought new episodes. They live in `follows.json` and the
  /// database.
  case follows
  /// Events were lost or a change could not be placed; read everything again.
  case everything
}
