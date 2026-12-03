import LociModel
import Testing

@testable import LociMobileUI

struct PanelOpeningTests {
  private let weather = PanelPlace.panel("weather")
  private let market = PanelPlace.panel("market")

  @Test func everyPanelStartsFolded() {
    #expect(!PanelOpening().isOpen(weather))
  }

  @Test func openingAPanelLeavesTheOthersAsTheyWere() {
    var opening = PanelOpening()
    opening.toggle(weather)
    opening.toggle(market)
    #expect(opening.isOpen(weather))
    #expect(opening.isOpen(market))
  }

  @Test func touchingAnOpenPanelFoldsItAgain() {
    var opening = PanelOpening(open: [weather])
    opening.toggle(weather)
    #expect(!opening.isOpen(weather))
  }

  @Test func onlyAPanelWithAChartHasMoreToShowWhenOpenedOut() {
    #expect(!PanelOpening.grows(.rows([.sentence("今天不下雨"), .label("明天")])))
    #expect(PanelOpening.grows(.pages([PanelPage(name: "日", rows: []), PanelPage(name: "月", rows: [.heat([])])])))
  }
}
