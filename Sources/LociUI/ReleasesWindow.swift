import Foundation
import LociModel
import SwiftUI

/// Every released version of Loci, newest first: the day it came out in a column of its own, then its number and
/// its changes, set the way the update window sets them.
public struct ReleasesWindow: View {
  public static let id = "releases"
  public static var title: LocalizedStringResource { .loci("releases.title") }

  private let read: () -> [ReleaseNotes]
  @State private var releases: [ReleaseNotes]?

  /// `read` is called once the window opens, so reading the changelog never holds up launching.
  public init(read: @escaping () -> [ReleaseNotes]) {
    self.read = read
  }

  public var body: some View {
    Group {
      if let releases, releases.isEmpty {
        Text(.loci("releases.none"))
          .font(Typography.body)
          .foregroundStyle(Palette.inkMuted)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: Spacing.xxl) {
            ForEach(releases ?? [], id: \.version) { Release(notes: $0) }
          }
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.l)
          .padding(.bottom, Spacing.xxl)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
      }
    }
    .frame(minWidth: 600, idealWidth: 820, minHeight: 420, idealHeight: 680)
    .foregroundStyle(Palette.ink)
    .background(Palette.canvas)
    .task { releases = read() }
  }

  /// The day a release came out, in the person's language, the same everywhere on Earth.
  static func day(_ released: Date, locale: Locale = .current) -> String {
    released.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: .gmt))
  }

  private struct Release: View {
    let notes: ReleaseNotes

    var body: some View {
      HStack(alignment: .firstTextBaseline, spacing: 0) {
        Text(verbatim: notes.released.map { ReleasesWindow.day($0) } ?? "")
          .font(Typography.mono)
          .foregroundStyle(Palette.inkFaint)
          .frame(width: 150, alignment: .leading)
        VStack(alignment: .leading, spacing: Spacing.s) {
          Text(verbatim: "Loci \(notes.version.description)")
            .font(.system(size: 16, weight: .semibold))
            .monospacedDigit()
          ReleaseChanges.Lines(changes: notes.changes, size: 14)
        }
        .frame(maxWidth: 600, alignment: .leading)
      }
    }
  }
}
