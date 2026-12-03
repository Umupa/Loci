import Foundation
import Testing

@testable import LociUI

@MainActor
@Suite
struct StartSitesTests {
  static let blog = URL(string: "https://blog.cloudflare.com/pingora")!
  static let youtube = URL(string: "https://www.youtube.com")!
  static let arxiv = URL(string: "https://arxiv.org")!

  private func defaults(_ test: String = #function) -> UserDefaults {
    let name = "loci-start-sites-\(test)"
    UserDefaults().removePersistentDomain(forName: name)
    return UserDefaults(suiteName: name)!
  }

  @Test func aNewBrowserStartsWithTheFourGivenSites() {
    let sites = StartSites()

    #expect(
      sites.all.map { $0.address.host() } == [
        "www.youtube.com", "www.bilibili.com", "www.xiaoyuzhoufm.com", "arxiv.org",
      ])
  }

  @Test func aPinnedPageIsLastAndStaysAfterTheBrowserReopens() {
    let defaults = defaults()
    StartSites(defaults: defaults).add(Self.blog, named: "Pingora")

    let reopened = StartSites(defaults: defaults)

    #expect(reopened.all.last == StartSite(address: Self.blog, name: "Pingora"))
    #expect(reopened.has(Self.blog))
  }

  @Test func theSamePageWithASlashOrWithoutWwwIsNotPinnedTwice() {
    let sites = StartSites()

    sites.add(URL(string: "https://youtube.com/")!)

    #expect(sites.all.count == 4)
    #expect(sites.has(URL(string: "https://www.youtube.com/")!))
  }

  @Test func onlyWebPagesCanBePinned() {
    let sites = StartSites()

    sites.add(URL(string: "file:///etc/hosts")!)

    #expect(sites.all.count == 4)
  }

  @Test func aRemovedSiteIsGoneAfterTheBrowserReopens() {
    let defaults = defaults()
    StartSites(defaults: defaults).remove(Self.youtube)

    #expect(!StartSites(defaults: defaults).has(Self.youtube))
  }

  @Test func clearingTheNameGivesBackTheSitesOwn() {
    let sites = StartSites()
    sites.rename(Self.arxiv, to: "Papers")
    #expect(sites.all.last?.name == "Papers")

    sites.rename(Self.arxiv, to: "  ")

    #expect(sites.all.last?.name == nil)
  }

  @Test func aSiteDroppedOnAnotherTakesItsPlace() {
    let sites = StartSites()

    sites.place(Self.arxiv, at: Self.youtube)
    #expect(
      sites.all.map { $0.address.host() } == [
        "arxiv.org", "www.youtube.com", "www.bilibili.com", "www.xiaoyuzhoufm.com",
      ])

    sites.place(Self.arxiv, at: URL(string: "https://www.xiaoyuzhoufm.com")!)
    #expect(
      sites.all.map { $0.address.host() } == [
        "www.youtube.com", "www.bilibili.com", "www.xiaoyuzhoufm.com", "arxiv.org",
      ])
  }

  @Test func aLinkDroppedOnASiteJoinsTheStartPageThere() {
    let sites = StartSites()

    sites.place(Self.blog, at: Self.youtube)

    #expect(sites.all.first?.address == Self.blog)
    #expect(sites.all.count == 5)
  }
}
