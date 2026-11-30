import LociModel
import SwiftUI

/// Items the person and the companion both write in, such as a day's to-dos. A section that checks has a circle
/// before each item; tapping it ticks the item, or takes one the companion only suggested.
struct ItemsRow: View {
  @Environment(\.host) private var host
  @Environment(\.panelRef) private var ref
  @Environment(\.mac) private var mac
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let section: PanelItems
  /// Ticks shown before the host has them, so the circle fills the moment it is tapped.
  @State private var ticked: [String: Bool] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let name = section.name {
        Text(verbatim: name).font(Typeface.label).foregroundStyle(Ink.ink).padding(.bottom, 4).padding(.horizontal, 2)
      }
      ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
        line(item, first: index == 0)
      }
    }
    .onChange(of: section.items) { ticked = [:] }
  }

  private func line(_ item: PanelItem, first: Bool) -> some View {
    let done = ticked[item.id] ?? item.done
    return HStack(alignment: .top, spacing: 13) {
      if section.checks {
        Button {
          tick(item)
        } label: {
          Circle()
            .fill(done ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Color.clear))
            .overlay { if !done { Circle().strokeBorder(Ink.inkFaint, lineWidth: 1.6) } }
            .overlay {
              if done {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Ink.onAccent)
              }
            }
            .frame(width: 24, height: 24)
            .scaleEffect(done ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .disabled(mac?.isOffline == true || ref == nil)
        .accessibilityLabel(Text(done ? .mobile("item.untick") : .mobile("item.tick")))
        .sensoryFeedback(.success, trigger: done) { _, now in now }
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: item.text).font(.system(size: 16))
          .foregroundStyle(done ? AnyShapeStyle(Ink.inkFaint) : AnyShapeStyle(item.proposed ? Ink.inkMuted : Ink.ink))
          .strikethrough(done, color: Ink.inkFaint.dark)
          .fixedSize(horizontal: false, vertical: true)
        if let words = item.note ?? item.why {
          Text(verbatim: words).font(Typeface.small).foregroundStyle(Ink.inkFaint)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 2)
      .overlay(alignment: .top) {
        if !first { Rectangle().fill(Ink.line).frame(height: Metrics.hairline).offset(y: -11) }
      }
      if item.by == .loci {
        CompanionFace(size: 20).opacity(0.9).padding(.top, 2)
      }
    }
    .padding(.vertical, 11)
    .padding(.horizontal, 2)
  }

  private func tick(_ item: PanelItem) {
    guard let ref else { return }
    let index = section.items.firstIndex { $0.id == item.id }
    let edit: PanelEdit
    if item.proposed {
      edit = .put(item.taken, section: section.id, at: index)
    } else {
      var changed = item
      changed.done = !(ticked[item.id] ?? item.done)
      withAnimation(Motion.snap(reduced: reduceMotion)) { ticked[item.id] = changed.done }
      edit = .put(changed, section: section.id, at: index)
    }
    Task {
      if (try? await host.run(EditPanel(ref, edit))) == nil { ticked[item.id] = nil }
    }
  }
}
