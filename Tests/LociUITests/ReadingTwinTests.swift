import Foundation
import LociModel
import Testing

@testable import LociMobileUI
@testable import LociUI

/// IP-S46: the phone sets an item's Markdown with the same characters the Mac's reader reads from, so a highlight
/// made on either is found on the other.
@MainActor
struct ReadingTwinTests {
  static let article = """
    # Firecracker 隔离了什么

    jailer 把 **Firecracker** 进程关进 `chroot`，再降成 *普通用户*；详见 [论文](https://example.com/fc)。

    ## 三层

    1. chroot 到 `/srv/jailer`
    2. 新的 PID 命名空间
       - 子项：cgroup 限 CPU
    3. 降权

    > 打个比方：Firecracker 是一间屋子。

    | 隔离 | 没有 jailer | 有 jailer |
    |---|---|---|
    | 文件 | 宿主根目录 | chroot |
    | 身份 | `root` | uid 123 |

    ```rust
    fn restore(vm: &Vm) -> Result<()> {
        vm.vsock.reset(vm.cid)?;
        Ok(())
    }
    ```

    能量守恒写成 $E = mc^2$，价格是 $ 5 不算公式。

    $$\\int_0^1 x\\,dx$$

    ---

    - [x] 读完
    - [ ] 写笔记

    最后一句，含一张没有取到的图 ![架构图](images/arch.png)。
    """

  @Test func thePhoneSetsTheSameCharactersAsTheMac() {
    let mac = ReadingText(markdown: Self.article, serif: true).original
    let phone = PhoneReadingText(markdown: Self.article).plain
    #expect(phone == mac)
  }

  @Test func aHighlightMadeOnTheMacIsFoundOnThePhoneAndTheOtherWayRound() throws {
    let mac = ReadingText(markdown: Self.article, serif: true).original
    let phone = PhoneReadingText(markdown: Self.article).plain
    for words in ["再降成 普通用户", "新的 PID 命名空间", "vm.vsock.reset(vm.cid)?;", "宿主根目录\tchroot", "最后一句"] {
      let onMac = try #require(mac.range(of: words))
      let quote = try TextQuote(quoting: onMac, in: mac)
      let onPhone = try #require(quote.range(in: phone))
      #expect(phone[onPhone] == words)
      let back = try TextQuote(quoting: onPhone, in: phone)
      #expect(back == quote)
    }
  }
}
