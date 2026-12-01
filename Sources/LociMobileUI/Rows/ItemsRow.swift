import LociGlance
import LociModel
import SwiftUI

/// Items the person and the companion both write in, such as a day's to-dos: pinned ones first, done ones
/// last. A section that checks has a circle before each item; tapping it, or sliding the item right, ticks it,
/// or takes one the companion only suggested. Sliding left pins it. A section the person may add to ends in a
/// row to write a new item.
struct ItemsRow: View {
  @Environment(\.host) private var host
  @Environment(\.panelRef) private var ref
  @Environment(\.mac) private var mac
  @Environment(\.itemsLook) private var look
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let section: PanelItems
  /// Items as they are to be, shown before the host has them, so a tick or a pin shows the moment it is made.
  @State private var changed: [String: PanelItem] = [:]

  private var editable: Bool { mac?.isOffline != true && ref != nil }

  var body: some View {
    let items = ItemOrder.shown(section.items.map { changed[$0.id] ?? $0 })
    VStack(alignment: .leading, spacing: 0) {
      if let name = section.name {
        Text(verbatim: name).font(Typeface.label).foregroundStyle(Ink.ink).padding(.bottom, 4).padding(.horizontal, 2)
      }
      ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
        SlidingItem(
          pinned: item.pinned, enabled: editable, start: look.slid[item.id] ?? 0,
          allowed: { ItemSwipe.allowed($0, in: section) }, slid: { make($0, on: item) }
        ) {
          line(item)
        }
        .overlay(alignment: .top) {
          if index > 0 {
            Rectangle().fill(Ink.line).frame(height: Metrics.hairline).padding(.leading, section.checks ? 39 : 2)
          }
        }
      }
      if section.adds {
        NewItemRow(section: section, typed: look.typed[section.id] ?? "")
          .disabled(!editable)
      }
    }
    .animation(Motion.spring(reduced: reduceMotion), value: items.map(\.id))
    .onChange(of: section.items) { changed = [:] }
  }

  private func line(_ item: PanelItem) -> some View {
    HStack(alignment: .top, spacing: 13) {
      if section.checks {
        Button {
          make(.tick, on: item)
        } label: {
          Circle()
            .fill(item.done ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Color.clear))
            .overlay { if !item.done { Circle().strokeBorder(Ink.inkFaint, lineWidth: 1.6) } }
            .overlay {
              if item.done {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Ink.onAccent)
              }
            }
            .frame(width: 24, height: 24)
            .scaleEffect(item.done ? 1.04 : 1)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .disabled(!editable)
        .accessibilityLabel(Text(item.done ? .mobile("item.untick") : .mobile("item.tick")))
        .accessibilityIdentifier("item.\(section.id).\(item.id)")
        .sensoryFeedback(.success, trigger: item.done) { _, now in now }
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: item.text).font(.system(size: 16))
          .foregroundStyle(
            item.done ? AnyShapeStyle(Ink.inkFaint) : AnyShapeStyle(item.proposed ? Ink.inkMuted : Ink.ink)
          )
          .strikethrough(item.done, color: Ink.inkFaint.dark)
          .fixedSize(horizontal: false, vertical: true)
        if let words = item.note ?? item.why {
          Text(verbatim: words).font(Typeface.small).foregroundStyle(Ink.inkFaint)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 2)
      if item.pinned {
        Image(systemName: "pin.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.accent)
          .rotationEffect(.degrees(35)).padding(.top, 6)
          .accessibilityLabel(Text(.mobile("item.pinned")))
      }
      if item.by == .loci {
        CompanionFace(size: 20).opacity(0.9).padding(.top, 2)
      }
    }
    .padding(.vertical, 11)
    .padding(.horizontal, 2)
    .contentShape(.rect)
    .accessibilityActions {
      Button(item.pinned ? .mobile("item.unpin") : .mobile("item.pin")) { make(.pin, on: item) }
    }
  }

  private func make(_ swipe: ItemSwipe, on item: PanelItem) {
    guard let ref, ItemSwipe.allowed(swipe, in: section) else { return }
    let edit = swipe.edit(on: item, in: section)
    if case .put(let after, _, _) = edit {
      withAnimation(Motion.snap(reduced: reduceMotion)) { changed[item.id] = after }
    }
    Task {
      if (try? await host.run(EditPanel(ref, edit))) == nil { changed[item.id] = nil }
    }
  }
}

/// The row at the foot of a section the person may add to: a dashed circle and a plus. Tapping it opens a
/// line to write in; each Return adds the item and leaves the line ready for the next, and an empty Return
/// or leaving the line closes it.
struct NewItemRow: View {
  @Environment(\.host) private var host
  @Environment(\.panelRef) private var ref
  @Environment(\.itemIDs) private var ids
  @Environment(\.isEnabled) private var enabled
  let section: PanelItems
  @State private var text: String
  @State private var writing: Bool
  @FocusState private var focused: Bool

  init(section: PanelItems, typed: String = "") {
    self.section = section
    _text = State(initialValue: typed)
    _writing = State(initialValue: !typed.isEmpty)
  }

  var body: some View {
    HStack(spacing: 13) {
      Circle()
        .strokeBorder(Ink.inkFaint, style: StrokeStyle(lineWidth: 1.4, dash: writing ? [] : [3, 3]))
        .overlay { Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.inkMuted) }
        .frame(width: 24, height: 24)
      if writing {
        TextField(text: $text) { Text(.mobile("item.add")) }
          .font(.system(size: 16))
          .foregroundStyle(Ink.ink)
          .focused($focused)
          .submitLabel(.done)
          .onSubmit(add)
      } else {
        Text(.mobile("item.add")).font(.system(size: 16)).foregroundStyle(Ink.inkFaint)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 11)
    .padding(.horizontal, 2)
    .contentShape(.rect)
    .onTapGesture {
      guard enabled, !writing else { return }
      writing = true
      focused = true
    }
    .onChange(of: focused) { _, now in
      if !now, text.isEmpty { writing = false }
    }
    .accessibilityAddTraits(.isButton)
  }

  private func add() {
    guard let ref, let edit = NewItem(section: section, id: ids.make()).edit(text) else {
      writing = false
      return
    }
    text = ""
    focused = true
    Task { _ = try? await host.run(EditPanel(ref, edit)) }
  }
}
