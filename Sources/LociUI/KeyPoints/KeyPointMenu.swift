import LociModel
import SwiftUI

/// At the end of the key points line: picking them again, with another model or another count. Choosing either
/// picks again with it at once.
struct KeyPointMenu: View {
  @Environment(\.host) private var host
  let item: EntityID
  let page: KeyPointsPage
  @State private var options: Feed<ModelOptions>?
  @State private var hovering = false

  private var choice: KeyPointChoice { page.keyPoints?.choice ?? page.choice }

  var body: some View {
    Menu {
      Button {
        pick(choice)
      } label: {
        Label {
          Text(.loci("keypoints.pickAgain"))
        } icon: {
          Image(systemName: Symbols.restart)
        }
      }
      Section {
        ForEach(KeyPointCount.allCases, id: \.self) { count in
          Toggle(
            isOn: Binding {
              choice.count == count
            } set: { _ in
              pick(KeyPointChoice(model: choice.model, count: count))
            }
          ) {
            Text(KeyPointWords.count(count))
          }
        }
      }
      Section {
        Toggle(
          isOn: Binding {
            choice.model == nil
          } set: { _ in
            pick(KeyPointChoice(model: nil, count: choice.count))
          }
        ) {
          Text(.loci("models.followToolModel"))
        }
        ForEach(options?.value?.groups ?? [], id: \.provider) { group in
          Menu {
            ForEach(group.choices(), id: \.self) { model in
              Toggle(
                isOn: Binding {
                  choice.model == model
                } set: { _ in
                  pick(KeyPointChoice(model: model, count: choice.count))
                }
              ) {
                Text(verbatim: model.model)
              }
            }
          } label: {
            ModelWords.name(of: group)
          }
        }
      }
    } label: {
      Image(systemName: Symbols.more)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: 24, height: 24)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Palette.fill : .clear))
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { hovering = $0 }
    .help(Text(.loci("keypoints.pickAgain")))
    .changesData()
    .accessibilityLabel(Text(.loci("keypoints.pickAgain")))
    .subscribing(AvailableModels(), into: $options)
  }

  private func pick(_ choice: KeyPointChoice) {
    Task { _ = try? await host.run(PickKeyPoints(item: item, choice: choice)) }
  }
}

/// The face of a popup: its value with the up-and-down chevrons, on a raised capsule.
struct PopupLabel<Label: View>: View {
  @ViewBuilder let label: () -> Label
  @State private var hovering = false

  var body: some View {
    HStack(spacing: 6) {
      label()
      Image(systemName: Symbols.popup).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Palette.inkFaint)
    }
    .font(.system(size: 12.5))
    .foregroundStyle(Palette.ink)
    .lineLimit(1)
    .padding(.leading, 9)
    .padding(.trailing, 8)
    .frame(height: 26)
    .background(
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(hovering ? Palette.fillStrong : Palette.fill)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
    )
    .contentShape(Rectangle())
    .onHover { hovering = $0 }
  }
}
