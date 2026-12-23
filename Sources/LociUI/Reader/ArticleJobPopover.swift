import LociModel
import SwiftUI

/// Compact glass popover showing live chunk/passage progress for tidying or translating an article,
/// with in-place pause, resume, and cancel controls.
struct ArticleJobPopover<Extra: View>: View {
  let title: LocalizedStringResource
  let unit: LocalizedStringResource
  let share: Fraction
  let counts: (done: Int, total: Int)?
  let paused: Bool
  let pause: () -> Void
  let resume: () -> Void
  let cancel: () -> Void
  let close: () -> Void
  @ViewBuilder var extra: () -> Extra

  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
        Text(statusText)
          .font(.system(size: 12.5, weight: .medium).monospacedDigit())
          .foregroundStyle(Palette.ink)
          .lineLimit(1)
        Spacer(minLength: Spacing.s)
        Text(verbatim: "\(percent)%")
          .font(.system(size: 12, weight: .medium).monospacedDigit())
          .foregroundStyle(paused ? Palette.inkMuted : Palette.accentInk)
      }
      progressBar
      HStack(spacing: Spacing.xs) {
        if paused {
          Button {
            resume()
            close()
          } label: {
            Label {
              Text(.loci("job.resume"))
            } icon: {
              Image(systemName: Symbols.play)
            }
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity)
          }
          .buttonStyle(AmberButtonStyle())
          .disabled(!changesAllowed)
        } else {
          Button {
            pause()
            close()
          } label: {
            Label {
              Text(.loci("job.pause"))
            } icon: {
              Image(systemName: Symbols.pause)
            }
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity)
          }
          .buttonStyle(QuietButtonStyle())
          .disabled(!changesAllowed)
        }
        Button {
          cancel()
          close()
        } label: {
          Text(.loci("job.cancel"))
            .font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(QuietButtonStyle())
        .disabled(!changesAllowed)
      }
      extra()
    }
    .padding(Spacing.s)
    .frame(width: 248)
  }

  private var percent: Int {
    Int((min(max(share.value, 0), 1) * 100).rounded())
  }

  private var statusText: String {
    let head =
      paused
      ? LociCopy.string("article.jobPaused", locale: locale)
      : String(localized: title)
    if let counts {
      let unitLabel = String(localized: unit)
      return "\(head) · \(counts.done)/\(counts.total) \(unitLabel)"
    }
    return head
  }

  private var progressBar: some View {
    GeometryReader { frame in
      ZStack(alignment: .leading) {
        Capsule().fill(Palette.fillStrong)
        Capsule()
          .fill(paused ? Palette.accent.opacity(0.45) : Palette.accent)
          .frame(width: max(4, frame.size.width * min(max(share.value, 0), 1)))
      }
    }
    .frame(height: Size.meterHeight)
  }
}

extension ArticleJobPopover where Extra == EmptyView {
  init(
    title: LocalizedStringResource, unit: LocalizedStringResource, share: Fraction, counts: (done: Int, total: Int)?,
    paused: Bool, pause: @escaping () -> Void, resume: @escaping () -> Void, cancel: @escaping () -> Void,
    close: @escaping () -> Void
  ) {
    self.title = title
    self.unit = unit
    self.share = share
    self.counts = counts
    self.paused = paused
    self.pause = pause
    self.resume = resume
    self.cancel = cancel
    self.close = close
    self.extra = { EmptyView() }
  }
}
