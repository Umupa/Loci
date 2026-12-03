import Foundation
import LociModel

/// The gallery's made-up library: an article with the person's highlights, a paper, two episodes, a book and a
/// video the phone leaves to the Mac.
struct SampleShelf {
  let article: Item
  let essay: Item
  let paper: Item
  let episode: Item
  let interview: Item
  let book: Item
  let video: Item
  let notes: [Note]

  init() throws {
    let made = Timestamp(Date().addingTimeInterval(-3600))
    func item(
      _ kind: Item.Kind, _ title: String, site: String? = nil, authors: [String] = [], id: EntityID = EntityID()
    ) throws -> Item {
      try Item(id: id, kind: kind, title: title, authors: authors, site: site)
    }
    article = try item(
      .article, "Firecracker: Lightweight Virtualization for Serverless Applications", site: "usenix.org",
      id: Self.articleID)
    essay = try item(.article, "沙箱是 agent 的新操作系统", site: "e2b.dev")
    paper = try item(
      .paper, "gVisor: Container Security Through Kernel Emulation", authors: ["Young", "Zhu", "Caraza-Harter"])
    episode = try item(.audio(duration: .seconds(3733)), "Latent Space · E112 沙箱是 agent 的新操作系统", site: "latent.space")
    interview = try item(.audio(duration: .seconds(2460)), "隔离的代价：microVM 与容器", site: "xiaoyuzhoufm.com")
    book = try item(.book, "吶喊", authors: ["魯迅"])
    video = try item(.video(duration: .seconds(900)), "Firecracker 架构走读", site: "youtube.com")
    let text = Self.articleText
    notes = [("jailer 把 Firecracker 进程关进 chroot", "先看隔离分几层"), ("快照恢复只要 125 毫秒", nil)].compactMap {
      words, thought in
      guard let range = text.range(of: words), let quote = try? TextQuote(quoting: range, in: text) else { return nil }
      let articleID = Self.articleID
      return try? Note(
        id: EntityID(), locator: .item(articleID, .quote(quote)), excerpt: words, thought: thought,
        exchanges: thought == nil
          ? []
          : [
            try Note.Exchange(
              question: "jailer 和 seccomp 是一回事吗？", answer: "不是。jailer 管进程住在哪、能看见什么；seccomp 管它能调哪些系统调用。",
              askedAt: made)
          ],
        savedAt: made)
    }
  }

  /// The article's id, fixed so its highlights point into it.
  static let articleID = EntityID()

  var items: [Item] { [article, episode, paper, essay, book, interview, video] }

  static let articleText = """
    # Firecracker 隔离了什么

    jailer 把 Firecracker 进程关进 chroot，再降成普通用户，然后才让它碰 /dev/kvm。这样即使虚拟机逃逸，落地的也只是一个没有权限的进程。

    ## 三层

    1. chroot 到 `/srv/jailer/firecracker/<id>/root`
    2. 新的 PID 与网络命名空间
    3. cgroup 限住 CPU 与内存

    > 打个比方：Firecracker 是一间屋子，jailer 是把屋子搬进一栋没有门的楼里。

    快照恢复只要 125 毫秒，所以 E2B 能让每次调用都起一台新的虚拟机，而不是复用旧的。

    ```rust
    fn restore(vm: &Vm) -> Result<()> {
        vm.vsock.reset(vm.cid)?; // 先换新的 CID
        Ok(())
    }
    ```

    | 隔离 | 没有 jailer | 有 jailer |
    |---|---|---|
    | 文件 | 宿主根目录 | chroot |
    | 身份 | root | uid 123 |

    冷启动的开销大致是 $t = t_{boot} + t_{net}$，其中网络占了一半以上。

    ---

    细节见 [Firecracker 的设计文档](https://github.com/firecracker-microvm/firecracker/blob/main/docs/design.md)。
    """

  static let paperPages = [
    [
      "gVisor: Container Security Through Kernel Emulation", "", "Abstract",
      "Containers share the host kernel, so one bug in a system call", "is a way out for every tenant on the machine.",
      "gVisor puts a second kernel, written in Go, between the",
      "application and the host, and answers most system calls itself.",
    ],
    [
      "2  Design", "", "The Sentry implements Linux in user space. It intercepts",
      "system calls through seccomp or KVM and serves them from its", "own memory, files and network stack.",
      "The Gofer is the only process allowed to open host files.",
    ],
    [
      "3  Evaluation", "", "Isolation has a price: system call heavy workloads run",
      "two to ten times slower, while CPU bound ones barely notice.",
    ],
  ]

  /// The book's parts as its contents list them, each opening the one chapter the gallery has.
  static let parts = [
    "自序", "狂人日記", "孔乙己", "藥", "明天", "一件小事", "頭髮的故事", "風波", "故鄉", "阿Q正傳", "第一章　序",
    "第二章　優勝記略", "第三章　續優勝記略", "第四章　戀愛的悲劇", "端午節", "白光", "兔和貓", "鴨的喜劇", "社戲",
  ]

  static let chapter = """
    <?xml version="1.0" encoding="utf-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml" lang="zh"><head><title>自序</title></head><body>
    <h1>自序</h1>
    <p>我在年青時候也曾經做過許多夢，後來大半忘卻了，但自己也並不以為可惜。所謂回憶者，雖說可以使人歡欣，有時也不免使人寂寞，使精神的絲縷還牽著己逝的寂寞的時光，又有什麼意味呢，而我偏苦於不能全忘卻，這不能全忘卻的一部分，到現在便成了《吶喊》的來由。</p>
    <p>我有四年多，曾經常常，——幾乎是每天，出入於質鋪和藥店裏，年紀可是忘卻了，總之是藥店的櫃台正和我一樣高，質鋪的是比我高一倍，我從一倍高的櫃台外送上衣服或首飾去，在侮蔑裏接了錢，再到一樣高的櫃台上給我久病的父親去買藥。</p>
    <p>回家之後，又須忙別的事了，因為開方的醫生是最有名的，以此所用的藥引也奇特：冬天的蘆根，經霜三年的甘蔗，蟋蟀要原對的，結子的平地木，……多不是容易辦到的東西。然而我的父親終於日重一日的亡故了。</p>
    </body></html>
    """
}

extension SampleShelf {
  func page(of id: EntityID) -> ItemPage? {
    guard let item = items.first(where: { $0.id == id }) else { return nil }
    return ItemPage(item: item, text: item.id == article.id ? Self.articleText : "# \(item.title)\n\n正文还在 Mac 上整理。")
  }

  /// What the library's commands answer: what a search finds, a book's contents over its one chapter, the paper's pages, no place
  /// left off yet.
  func reply<C: Command>(to command: C) -> C.Reply? {
    let reply: Any? =
      switch command {
      case let search as Search: hits(for: search.text)
      case is ReadReadingState: ReadingState?.none
      case let contents as ReadBookContents where contents.item == book.id:
        BookContents(
          chapters: Self.parts.indices.map { _ in
            BookContents.Chapter(path: "OEBPS/preface.xhtml", length: Self.chapter.count)
          },
          toc: Self.parts.enumerated().map { index, title in
            BookContents.Entry(title: title, depth: title.hasPrefix("第") ? 1 : 0, chapter: index)
          }, language: "zh")
      case let file as ReadBookFile where file.path == "OEBPS/preface.xhtml": Data(Self.chapter.utf8)
      case let pdf as ReadItemPDF where pdf.item == paper.id: SamplePDF.pages(Self.paperPages)
      default: nil
      }
    return reply as? C.Reply
  }

  private func hits(for words: String) -> [SearchHit] {
    let text = Self.articleText
    guard let range = text.range(of: "jailer"), let quote = try? TextQuote(quoting: range, in: text) else { return [] }
    return [
      SearchHit(
        target: .item(article.id), field: .body, snippet: "…jailer 把 Firecracker 进程关进 chroot，再降成普通用户…",
        locator: .item(article.id, .quote(quote))),
      SearchHit(target: .item(essay.id), field: .title, snippet: essay.title, locator: nil),
      SearchHit(
        target: .note(notes.first?.id ?? EntityID(), on: .item(article.id)), field: .note, snippet: "先看隔离分几层",
        locator: notes.first?.locator),
    ].filter { _ in !words.isEmpty }
  }
}
