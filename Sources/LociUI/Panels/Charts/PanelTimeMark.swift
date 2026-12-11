import Foundation
import LociModel
import SwiftUI

/// The time a panel's numbers were got, right of its title: the time alone today, the day before it
/// otherwise. When a source behind it failed its last try, an amber hollow ring stands before it, and
/// hovering says when the numbers were got.
struct PanelTimeMark: View, Equatable {
  let time: PanelDataTime
  @Environment(\.fixedNow) private var fixedNow
  @Environment(\.reducesMotion) private var reduceMotion

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.time == rhs.time
  }

  var body: some View {
    let date = time.fetched.date
    let now = fixedNow ?? Date()
    let fetchedAt = PanelTimeCache.fetchedAt(date)
    HStack(spacing: 5) {
      if time.stale {
        Circle().strokeBorder(Palette.accent, lineWidth: 1.4).frame(width: 6, height: 6)
      }
      Group {
        if PanelTimeCache.isSameDay(date, as: now) {
          Text(verbatim: PanelTimeCache.timeOfDay(time.fetched))
        } else {
          TimerTime.label(date, now: now)
        }
      }
      .contentTransition(.numericText())
    }
    .font(.system(size: 11.5))
    .monospacedDigit()
    .foregroundStyle(Palette.inkFaint)
    .animation(reduceMotion ? nil : Motion.quick, value: time)
    .help(Text(.loci("panels.fetchedAt \(fetchedAt)")))
  }
}

/// Observes only the source slots referenced by one panel so updates to unrelated sources never invalidate
/// this header time mark or its enclosing `PanelFrame`.
struct PanelCardTimeMark: View, Equatable {
  let sources: Set<SourceKey>
  @Environment(\.panelReadingsStore) private var store
  @Environment(\.panelData) private var fallback

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.sources == rhs.sources
  }

  var body: some View {
    if let time = resolvedTime {
      PanelTimeMark(time: time).equatable()
    }
  }

  private var resolvedTime: PanelDataTime? {
    if let store { return store.time(of: sources) }
    guard !sources.isEmpty else { return nil }
    var oldest: Timestamp?
    var stale = false
    for key in sources {
      guard let snapshot = fallback.readings.snapshots[key] else { continue }
      if let current = oldest {
        if snapshot.fetched < current { oldest = snapshot.fetched }
      } else {
        oldest = snapshot.fetched
      }
      if snapshot.isStale { stale = true }
    }
    return oldest.map { PanelDataTime(fetched: $0, stale: stale) }
  }
}

/// Caches formatted fetch tooltips, time-of-day labels, and the current day's bounds to avoid per-render ICU
/// and `Calendar.current` overhead on every panel header pass.
@MainActor
enum PanelTimeCache {
  private struct FormatKey: Hashable {
    let seconds: Int64
    let locale: String
    let timeZone: String
  }

  private struct TimeOfDayKey: Hashable {
    let seconds: Int64
    let timeZone: String
  }

  private struct DayWindow {
    let timeZone: String
    let start: TimeInterval
    let end: TimeInterval
  }

  private static let capacity = 256
  private static var fetchedCache: [FormatKey: String] = [:]
  private static var fetchedOrder: [FormatKey] = []
  private static var timeOfDayCache: [TimeOfDayKey: String] = [:]
  private static var timeOfDayOrder: [TimeOfDayKey] = []
  private static var dayWindow: DayWindow?

  static func fetchedAt(_ date: Date) -> String {
    let key = FormatKey(
      seconds: Int64(date.timeIntervalSince1970.rounded(.towardZero)),
      locale: Locale.current.identifier,
      timeZone: TimeZone.current.identifier)
    if let hit = fetchedCache[key] { return hit }
    let formatted = date.formatted(date: .abbreviated, time: .shortened)
    fetchedCache[key] = formatted
    fetchedOrder.append(key)
    if fetchedOrder.count > capacity {
      let evicted = fetchedOrder.removeFirst()
      fetchedCache.removeValue(forKey: evicted)
    }
    return formatted
  }

  static func timeOfDay(_ timestamp: Timestamp) -> String {
    let timeZone = Calendar.current.timeZone
    let key = TimeOfDayKey(seconds: timestamp.millisecondsSince1970 / 1000, timeZone: timeZone.identifier)
    if let hit = timeOfDayCache[key] { return hit }
    let formatted = TimeOfDay(of: timestamp, in: timeZone).description
    timeOfDayCache[key] = formatted
    timeOfDayOrder.append(key)
    if timeOfDayOrder.count > capacity {
      let evicted = timeOfDayOrder.removeFirst()
      timeOfDayCache.removeValue(forKey: evicted)
    }
    return formatted
  }

  static func isSameDay(_ date: Date, as now: Date) -> Bool {
    let tzID = Calendar.current.timeZone.identifier
    let nowT = now.timeIntervalSinceReferenceDate
    let dateT = date.timeIntervalSinceReferenceDate
    if let window = dayWindow, window.timeZone == tzID, nowT >= window.start, nowT < window.end {
      return dateT >= window.start && dateT < window.end
    }
    if let interval = Calendar.current.dateInterval(of: .day, for: now) {
      let start = interval.start.timeIntervalSinceReferenceDate
      let end = interval.end.timeIntervalSinceReferenceDate
      dayWindow = DayWindow(timeZone: tzID, start: start, end: end)
      return dateT >= start && dateT < end
    }
    return Calendar.current.isDate(date, inSameDayAs: now)
  }
}
