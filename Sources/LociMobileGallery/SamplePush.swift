import Foundation
import LociGlance
import LociModel
import SwiftUI

/// Notifications on made-up data: `push-lock` is a lock screen with a card and an answer, `push-expanded` a card's
/// notification held open with its actions. Drawn as the system lays them out; the system's own drawing is only
/// imitated here.
enum SamplePush {
  @MainActor @ViewBuilder static func screen(_ scene: String) -> some View {
    switch scene {
    case "push-expanded": Expanded()
    default: Lock()
    }
  }

  static let card = "E2B 回信想约周四下午聊沙箱调度，周五 18:00 前要回。"
  static let answer = "可以约周四下午三点。我把冷启动那段的数字整理好了，放在「求职」的面板里。"
}

/// A warm lock screen, as the widgets' scenes have it.
private struct Wall: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    ZStack {
      LinearGradient(
        colors: dark ? [Color(white: 0.1), Color(white: 0.05)] : [Color(white: 0.97), Color(white: 0.9)],
        startPoint: .top, endPoint: .bottom)
      RadialGradient(
        colors: [Color.orange.opacity(dark ? 0.35 : 0.4), .clear], center: UnitPoint(x: 0.75, y: 0.3), startRadius: 0,
        endRadius: 320)
    }
    .ignoresSafeArea()
  }
}

/// One notification as iOS draws it: the app's icon, who and when, the words, and the attached picture.
private struct Banner: View {
  let title: String
  let words: String
  let when: String

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.accent)
        .frame(width: 38, height: 38)
        .overlay { Text(verbatim: "L").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.onAccent) }
      VStack(alignment: .leading, spacing: 2) {
        HStack {
          Text(verbatim: title).font(.system(size: 15, weight: .semibold))
          Spacer()
          Text(verbatim: when).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        Text(verbatim: words).font(.system(size: 15)).lineLimit(4)
      }
      CompanionAvatar(picture: SampleGlance.face, name: "Loci", size: 38)
    }
    .padding(14)
    .background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous))
  }
}

private struct Lock: View {
  var body: some View {
    ZStack(alignment: .top) {
      Wall()
      VStack(spacing: 10) {
        Text(verbatim: "11月30日 星期日").font(.system(size: 19, weight: .semibold)).foregroundStyle(.secondary)
        Text(verbatim: "14:45").font(.system(size: 96, weight: .bold)).monospacedDigit()
        Spacer()
        Banner(title: "Loci", words: SamplePush.answer, when: "现在")
        Banner(title: "Loci", words: SamplePush.card, when: "2 分钟前")
          .padding(.bottom, 110)
      }
      .padding(.horizontal, 10)
      .padding(.top, 70)
    }
  }
}

private struct Expanded: View {
  var body: some View {
    ZStack {
      Wall()
      Rectangle().fill(.black.opacity(0.25)).ignoresSafeArea()
      VStack(spacing: 10) {
        Spacer()
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 10) {
            CompanionAvatar(picture: SampleGlance.face, name: "Loci", size: 40)
            Text(verbatim: "Loci").font(.system(size: 17, weight: .semibold))
            Spacer()
            Text(verbatim: "现在").font(.system(size: 13)).foregroundStyle(.secondary)
          }
          Text(verbatim: SamplePush.card).font(.system(size: 17))
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 26, style: .continuous))
        VStack(spacing: 0) {
          Action(title: "开始", tint: .primary)
          Divider()
          Action(title: "稍后", tint: .primary)
          Divider()
          Action(title: "不要", tint: .red)
        }
        .background(.regularMaterial, in: .rect(cornerRadius: 20, style: .continuous))
        Spacer().frame(height: 60)
      }
      .padding(.horizontal, 12)
    }
  }
}

private struct Action: View {
  let title: String
  let tint: Color

  var body: some View {
    Text(verbatim: title).font(.system(size: 17)).foregroundStyle(tint)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).frame(height: 50)
  }
}
