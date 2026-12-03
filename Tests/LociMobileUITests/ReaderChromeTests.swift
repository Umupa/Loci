import Foundation
import Testing

@testable import LociMobileUI

/// IP-S100: a reading page opens on its text alone; a tap in the middle brings the bars, and moving on puts them away.
@MainActor
struct ReaderChromeTests {
  let width: CGFloat = 390

  @Test func theBarsStartHidden() {
    #expect(!ReaderChrome().shown)
  }

  @Test func aTapInTheMiddleShowsTheBarsAndAnotherHidesThem() {
    let chrome = ReaderChrome()

    #expect(chrome.tap(at: 195, in: width, turns: true) == 0)
    #expect(chrome.shown)
    #expect(chrome.tap(at: 195, in: width, turns: true) == 0)
    #expect(!chrome.shown)
  }

  @Test func aTapOnTheRightTurnsForwardAndOnTheLeftBackWhileTheBarsAreHidden() {
    let chrome = ReaderChrome()

    #expect(chrome.tap(at: 350, in: width, turns: true) == 1)
    #expect(chrome.tap(at: 30, in: width, turns: true) == -1)
    #expect(!chrome.shown)
  }

  @Test func aTapOnEitherSideOnlyHidesTheBarsWhileTheyAreShown() {
    let chrome = ReaderChrome()
    _ = chrome.tap(at: 195, in: width, turns: true)

    #expect(chrome.tap(at: 350, in: width, turns: true) == 0)
    #expect(!chrome.shown)
  }

  @Test func onAnArticleATapAnywhereShowsTheBarsAndNeverTurns() {
    let chrome = ReaderChrome()

    #expect(chrome.tap(at: 350, in: width, turns: false) == 0)
    #expect(chrome.shown)
  }

  @Test func movingOnHidesTheBars() {
    let chrome = ReaderChrome()
    _ = chrome.tap(at: 195, in: width, turns: true)

    chrome.moved()

    #expect(!chrome.shown)
  }
}
