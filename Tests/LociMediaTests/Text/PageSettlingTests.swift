import Foundation
import Testing
import WebKit

@testable import LociMedia

@MainActor
struct PageSettlingTests {
  /// An app that shows its frame first and fetches its text after it loads, as X does: empty, then a few hundred
  /// characters of menus, then, after a quiet moment, the post.
  static let lateText = """
    <!doctype html><html><head><title>X</title></head><body><nav id="frame"></nav><div id="app"></div>
    <script>
      setTimeout(() => {
        document.getElementById('frame').innerText = 'Home Explore Sign in to see more. '.repeat(8);
      }, 400);
      setTimeout(() => {
        document.getElementById('app').innerText = 'The post arrives late. '.repeat(200);
      }, 1200);
    </script></body></html>
    """

  @Test(.timeLimit(.minutes(1)))
  func aPageStillFetchingItsTextIsWaitedForUntilTheTextArrives() async throws {
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    let loaded = Loaded()
    web.navigationDelegate = loaded
    web.loadHTMLString(Self.lateText, baseURL: URL(string: "https://x.com/someone/status/1"))
    await loaded.wait()

    _ = try await web.callAsyncJavaScript(PageSettling.script, arguments: [:], contentWorld: .defaultClient)

    let length = try await web.evaluateJavaScript("document.body.innerText.trim().length") as? Int
    #expect((length ?? 0) > 4000)
  }
}

@MainActor
private final class Loaded: NSObject, WKNavigationDelegate {
  private var finished = false
  private var waiting: CheckedContinuation<Void, Never>?

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    finished = true
    waiting?.resume()
    waiting = nil
  }

  func wait() async {
    guard !finished else { return }
    await withCheckedContinuation { waiting = $0 }
  }
}
