import LociModel
import SwiftUI
import Testing

@testable import LociUI

@MainActor
struct MarksTests {
  @Test(arguments: [Component.ytDlp, .ffmpeg])
  func theComponentsWithPublishedIconsShipThoseIcons(component: Component) {
    #expect(MarkArt.component(component, in: .light) != nil)
  }
}
