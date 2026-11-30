import LociGlance
import LociModel
import SwiftUI

/// Tiles sized by weight and coloured by change: deeper red the more it rose, deeper green the more it fell.
/// Every tile has the same small corner and the same gap; a tile shows its code and change when there is room,
/// only its code when smaller, and nothing when too small for that.
struct HeatRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.chartHeight) private var chartHeight
  let tiles: [PanelHeatTile]

  private static let gap: CGFloat = 3
  private static let corner: CGFloat = 5

  /// What a tile of a size has room to show.
  enum Words: Equatable {
    case codeAndChange, code, none

    init(_ size: CGSize) {
      if size.width >= 58 && size.height >= 40 {
        self = .codeAndChange
      } else if size.width >= 26 && size.height >= 18 {
        self = .code
      } else {
        self = .none
      }
    }
  }

  var body: some View {
    GeometryReader { space in
      let rects = HeatLayout.tiles(tiles.map { context.number($0.weight) ?? 0 }, in: space.size)
      ForEach(Array(tiles.enumerated()), id: \.offset) { index, tile in
        let rect = rects[index].insetBy(dx: Self.gap / 2, dy: Self.gap / 2)
        if rect.width > 0, rect.height > 0 {
          cell(tile, words: Words(rect.size))
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
        }
      }
    }
    .frame(height: chartHeight)
    .padding(-Self.gap / 2)
  }

  private func cell(_ tile: PanelHeatTile, words: Words) -> some View {
    let change = context.number(tile.change)
    let flat = abs(change ?? 0) < 0.005
    let strength = min(abs(change ?? 0) / 0.06, 1)
    let face: AnyShapeStyle =
      flat ? AnyShapeStyle(Ink.fillStrong) : AnyShapeStyle(Figures.tone(change).opacity(0.45 + 0.55 * strength))
    return VStack(alignment: .leading, spacing: 0) {
      if words != .none {
        Text(verbatim: tile.code).font(.system(size: 12, weight: .bold)).minimumScaleFactor(0.6)
      }
      Spacer(minLength: 0)
      if words == .codeAndChange {
        Text(verbatim: Figures.change(change)).font(.system(size: 11.5, weight: .semibold))
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .foregroundStyle(flat ? AnyShapeStyle(Ink.ink) : AnyShapeStyle(Color.white))
    .padding(.horizontal, words == .codeAndChange ? 8 : 4)
    .padding(.vertical, words == .codeAndChange ? 6 : 3)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: Self.corner, style: .continuous).fill(face))
  }
}

/// Lays tiles out so each one's area follows its weight, as near square as they will go: rows are filled
/// along the shorter side while that makes the worst tile in the row squarer.
enum HeatLayout {
  /// One rectangle for each weight, in the order given; weights that are not positive get none of the area.
  static func tiles(_ weights: [Double], in size: CGSize) -> [CGRect] {
    let total = weights.reduce(0) { $0 + max($1, 0) }
    guard total > 0, size.width > 0, size.height > 0 else { return weights.map { _ in .zero } }
    let scale = Double(size.width * size.height) / total
    let areas = { (members: [Int]) in members.map { max(weights[$0], 0) * scale } }
    var rects = Array(repeating: CGRect.zero, count: weights.count)
    var free = CGRect(origin: .zero, size: size)
    var row: [Int] = []
    for index in weights.indices.sorted(by: { weights[$0] > weights[$1] }) where weights[index] > 0 {
      let side = Double(min(free.width, free.height))
      if row.isEmpty || worst(areas(row + [index]), side: side) <= worst(areas(row), side: side) {
        row.append(index)
      } else {
        free = place(row, areas: areas(row), in: free, into: &rects)
        row = [index]
      }
    }
    if !row.isEmpty { _ = place(row, areas: areas(row), in: free, into: &rects) }
    return rects
  }

  private static func worst(_ areas: [Double], side: Double) -> Double {
    let sum = areas.reduce(0, +)
    guard let largest = areas.max(), let smallest = areas.min(), sum > 0, smallest > 0 else { return .infinity }
    return max(side * side * largest / (sum * sum), sum * sum / (side * side * smallest))
  }

  /// Lays the row along the shorter side of `free`, and returns what is left.
  private static func place(_ row: [Int], areas: [Double], in free: CGRect, into rects: inout [CGRect]) -> CGRect {
    let sum = CGFloat(areas.reduce(0, +))
    if free.width >= free.height {
      let width = sum / free.height
      var y = free.minY
      for (index, area) in zip(row, areas) {
        rects[index] = CGRect(x: free.minX, y: y, width: width, height: CGFloat(area) / width)
        y += CGFloat(area) / width
      }
      return CGRect(x: free.minX + width, y: free.minY, width: free.width - width, height: free.height)
    }
    let height = sum / free.width
    var x = free.minX
    for (index, area) in zip(row, areas) {
      rects[index] = CGRect(x: x, y: free.minY, width: CGFloat(area) / height, height: height)
      x += CGFloat(area) / height
    }
    return CGRect(x: free.minX, y: free.minY + height, width: free.width, height: free.height - height)
  }
}
