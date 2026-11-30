import Foundation
import LociModel

extension Doing {
  var words: LocalizedStringResource {
    switch self {
    case .thinking: .loci("doing.thinking")
    case .searching(let words): .loci("doing.searching \(words)")
    case .site(let site): .loci("doing.site \(site)")
    case .pullRequests(let repository?): .loci("doing.pullRequests \(repository)")
    case .pullRequests(nil): .loci("doing.anyPullRequests")
    case .issues(let repository?): .loci("doing.issues \(repository)")
    case .issues(nil): .loci("doing.anyIssues")
    case .history: .loci("doing.history")
    case .library: .loci("doing.library")
    case .saving: .loci("doing.saving")
    case .reading(let title?): .loci("doing.reading \(title)")
    case .reading(nil): .loci("doing.readingAnything")
    case .lookingThrough: .loci("doing.lookingThrough")
    case .writing: .loci("doing.writing")
    case .tidying: .loci("doing.tidying")
    case .working: .loci("doing.working")
    }
  }
}
