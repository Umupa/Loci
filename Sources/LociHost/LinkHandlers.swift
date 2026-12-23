import Foundation
import LociModel

extension LocalHost {
  public func webPicture(at url: URL) async throws(HostError) -> Data? {
    await pictures.picture(at: url)
  }
}
