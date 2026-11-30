extension Duration {
  /// The duration in whole milliseconds, rounded to the nearest.
  public var roundedMilliseconds: Int {
    let (seconds, attoseconds) = components
    return Int(seconds) * 1000 + Int((Double(attoseconds) / 1e15).rounded())
  }
}
