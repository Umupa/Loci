import LociModel
import SwiftUI

/// The countdown to a next-up card's deadline on the lock screen: who, what, when, the time left counting down,
/// and a bar filling from when the card came up to its deadline.
public struct DeadlineLockView: View {
  let deadline: GlanceDeadline
  let picture: Data?
  let companion: String

  public init(deadline: GlanceDeadline, picture: Data?, companion: String) {
    self.deadline = deadline
    self.picture = picture
    self.companion = companion
  }

  public var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 14) {
        CompanionAvatar(picture: picture, name: companion, size: 48)
        VStack(alignment: .leading, spacing: 2) {
          Text(deadline.what).font(.system(size: 17, weight: .semibold)).lineLimit(1)
          Text(deadline.deadline.date, format: .dateTime.weekday(.abbreviated).hour().minute())
            .font(.system(size: 14)).foregroundStyle(Ink.inkMuted)
        }
        Spacer(minLength: 0)
        Countdown(to: deadline.deadline).font(.system(size: 28, weight: .semibold, design: .monospaced))
      }
      ProgressView(timerInterval: deadline.since.date...deadline.deadline.date, countsDown: false) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .tint(Ink.accent)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 16)
  }
}

/// The companion answering, on the lock screen: who, that it is thinking, and for how long.
public struct ReplyLockView: View {
  let companion: String
  let picture: Data?
  let startedAt: Timestamp
  let doing: DoingKind?

  /// `doing` is the kind of work the Mac last said; thinking until it says.
  public init(companion: String, picture: Data?, startedAt: Timestamp, doing: DoingKind? = nil) {
    self.companion = companion
    self.picture = picture
    self.startedAt = startedAt
    self.doing = doing
  }

  public var body: some View {
    HStack(spacing: 14) {
      CompanionAvatar(picture: picture, name: companion, size: 48)
      Text(Self.words(doing ?? .thinking, companion)).font(.system(size: 17, weight: .semibold)).lineLimit(1)
      Spacer(minLength: 0)
      Elapsed(since: startedAt).font(.system(size: 17, weight: .medium, design: .monospaced))
        .foregroundStyle(Ink.inkMuted)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 16)
  }
}

extension ReplyLockView {
  static func words(_ kind: DoingKind, _ companion: String) -> LocalizedStringResource {
    switch kind {
    case .thinking: .glance("activity.thinking \(companion)")
    case .searching: .glance("activity.searching \(companion)")
    case .site: .glance("activity.site \(companion)")
    case .pullRequests: .glance("activity.pullRequests \(companion)")
    case .issues: .glance("activity.issues \(companion)")
    case .history: .glance("activity.history \(companion)")
    case .library: .glance("activity.library \(companion)")
    case .saving: .glance("activity.saving \(companion)")
    case .reading: .glance("activity.reading \(companion)")
    case .lookingThrough: .glance("activity.lookingThrough \(companion)")
    case .writing: .glance("activity.writing \(companion)")
    case .tidying: .glance("activity.tidying \(companion)")
    case .working: .glance("activity.working \(companion)")
    }
  }
}

/// Time left until `end`, counting down by itself.
public struct Countdown: View {
  let end: Timestamp

  public init(to end: Timestamp) {
    self.end = end
  }

  public var body: some View {
    Text(timerInterval: Date.now...max(end.date, .now), countsDown: true)
      .monospacedDigit()
      .foregroundStyle(Ink.accent)
      .multilineTextAlignment(.trailing)
  }
}

/// Time since `start`, counting up by itself.
public struct Elapsed: View {
  let start: Timestamp

  public init(since start: Timestamp) {
    self.start = start
  }

  public var body: some View {
    Text(timerInterval: start.date...Date.distantFuture, countsDown: false)
      .monospacedDigit()
      .multilineTextAlignment(.trailing)
  }
}

/// The island's pieces for both activities: the avatar on the left; on the right the countdown, or a breathing
/// dot while the companion answers.
public enum IslandParts {
  public static func avatar(_ picture: Data?, companion: String) -> some View {
    CompanionAvatar(picture: picture, name: companion, size: 22)
  }

  /// The countdown as the compact island has room for.
  public static func countdown(to end: Timestamp) -> some View {
    Countdown(to: end)
      .font(.system(size: 15, weight: .semibold))
      .minimumScaleFactor(0.7)
      .lineLimit(1)
      .frame(width: 66, alignment: .trailing)
  }

  public static func thinking() -> some View {
    Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.accent)
      .symbolEffect(.pulse)
  }
}

extension LocalizedStringResource {
  /// Words of the widgets and live activities, from this module's strings in both languages.
  static func glance(_ key: String.LocalizationValue) -> LocalizedStringResource {
    LocalizedStringResource(key, bundle: .atURL(Bundle.module.bundleURL))
  }
}
