import ActivityKit
import LociGlance
import LociModel
import SwiftUI
import WidgetKit

/// The countdown to a deadline on the lock screen and in the Dynamic Island.
struct DeadlineActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DeadlineActivity.self) { context in
      DeadlineLockView(deadline: context.deadline, picture: Self.picture, companion: context.attributes.companion)
        .activityBackgroundTint(nil)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          DeadlineLockView(deadline: context.deadline, picture: Self.picture, companion: context.attributes.companion)
        }
      } compactLeading: {
        IslandParts.avatar(Self.picture, companion: context.attributes.companion)
      } compactTrailing: {
        IslandParts.countdown(to: context.state.deadline)
      } minimal: {
        IslandParts.countdown(to: context.state.deadline)
      }
    }
  }

  static var picture: Data? { SharedGlance.current()?.avatar }
}

/// The companion answering, on the lock screen and in the Dynamic Island.
struct ReplyActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: ReplyActivity.self) { context in
      ReplyLockView(
        companion: context.attributes.companion, picture: DeadlineActivityWidget.picture,
        startedAt: context.state.startedAt, doing: context.state.doing)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          ReplyLockView(
            companion: context.attributes.companion, picture: DeadlineActivityWidget.picture,
            startedAt: context.state.startedAt, doing: context.state.doing)
        }
      } compactLeading: {
        IslandParts.avatar(DeadlineActivityWidget.picture, companion: context.attributes.companion)
      } compactTrailing: {
        IslandParts.thinking()
      } minimal: {
        IslandParts.thinking()
      }
    }
  }
}

extension ActivityViewContext<DeadlineActivity> {
  var deadline: GlanceDeadline {
    GlanceDeadline(id: attributes.card, what: state.what, deadline: state.deadline, since: state.since)
  }
}
