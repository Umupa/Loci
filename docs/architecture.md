# 架构

设计的来龙去脉在 [design.md](design.md)。这一页只说代码怎么分，以及哪些是工具强制的。

## 模块

```
            Loci（Mac 应用）                      LociMobile（iPhone 应用）    LociShare（分享扩展）
           ╱            ╲                             ╱            ╲               │
       LociUI          LociHost ────────────▶ LociClient      LociMobileUI ◀───────┘
          │     ╱      │      ╲                   │                │   ▲
          │  Store   Media  LociRemote ◀──────────┘                │   │
          │     ╲      │      ╱                                    │  LociMobileGallery（截图）
          └────── LociReaderKit ───────────────────────────────────┘
                       │
                   LociModel
```

| 模块 | 职责 | 可以引用 |
|---|---|---|
| `LociModel` | 值类型、定位符、Host 协议与命令的请求和响应、线路注册表；系统框架可用 CryptoKit（`MachineID` 是公钥的指纹，邀请链接带校验和） | 无 |
| `LociStore` | 文件读写与监听、SQLite、全文索引、资料库与划线存储、模型服务与密钥目录（`SecretFolder`）、别的 Mac 传来的文件（`UploadFolder`）、配对过的手机名单（`PairedPhones`）、应用更新补丁与应用包切换；系统框架可用 CommonCrypto（解密 Chromium 浏览器的 cookie）、CoreServices（FSEvents）、CryptoKit（缓存文件名）、Darwin、Security（读其他浏览器 cookie 的密钥、迁移旧钥匙串）、Synchronization、os | `LociModel`；第三方：GRDB |
| `LociMedia` | 取回链接（yt-dlp、网页正文、PDF、播客音频）、组件管理、关注频道读取（`FollowReader`）、模型服务调用（翻译、章节、挑重点、整理排版、说话人起名）、Loci 自己的新版本检查与下载、反馈的截图上传与 GitHub issue（`GitHubToken.swift`）、本机 Whisper 语音识别、智能断句、FluidAudio 说话人区分；系统框架可用 AVFoundation、CoreMedia、CoreGraphics、CryptoKit、ImageIO、PDFKit、NaturalLanguage、WebKit（在不显示的网页里取正文；检查内置浏览器已登录站点并带着登录只发 GET 读页）、Synchronization、UniformTypeIdentifiers、os | `LociModel`；第三方：whisper、swift-markdown、FluidAudio |
| `LociRemote` | 配对、加密通道（Noise）、中继（alma-relay 协议）、局域网发现（Bonjour）与本机直连地址；系统框架可用 CryptoKit、Network、os | `LociModel` |
| `LociClient` | 作为客户端连配对过的 Mac：`PairedMacs`（名单、每台 Mac 的连接、用邀请配对、移除）、`RemoteHost`（经加密会话调那台 Mac 的 `Host`，看过的值落盘供离线读）、两端共用的 `WireCodec`、名单/缓存/离线下载（`FolderOffline`）与分享队列的文件存储 `MachineFolder`。Mac 和 iPhone 共用，能为 macOS 和 iOS 编译；系统框架可用 CryptoKit、os | `LociModel` `LociRemote` |
| `LociHost` | 命令层的实现：资料库导入、媒体任务管线、关注每小时后台检查（`FollowLine`）、阅读与划线、模型服务调用（工具模型与翻译模型）、内置浏览器登录导入、反馈提交、应用更新与数据重置；被别的 Mac 或手机打开时的 `Gateway`、配对请求与邀请（`MachinesService`，打开别的 Mac 交给 `LociClient`）；系统框架可用 IOKit（有已配对设备时阻止空闲睡眠、读机型）、OSLog（反馈带上最近的日志）、os | `LociModel` `LociStore` `LociMedia` `LociRemote` `LociClient` |
| `LociReaderKit` | Mac 和手机共用的读与听：`Player`（播放一项视频或音频、记住听到哪）和它打开的 `PlayerSource`、经别的 Mac 分段读媒体的 `RangedMedia`、一页一页翻书的 `BookReader`（带 `BookPager.js`、`BookFiles`、`BookPageStyle`）、找公式的 `FormulaText`、给代码分类着色的 `CodeWord`；不画界面，在 macOS 和 iOS 上都编译；系统框架可用 AVFoundation、UniformTypeIdentifiers、WebKit | `LociModel`；第三方：HighlightSwift |
| `LociUI` | Mac 界面与设计系统（资料库、阅读器、媒体播放器、关注、内置浏览器、模型服务、远程设置、反馈、更新）；系统框架可用 Observation、SwiftUI、AppKit、PDFKit、AVKit、AVFoundation、MediaPlayer、WebKit、UniformTypeIdentifiers、ImageIO、CoreImage、os | `LociModel` `LociReaderKit`；第三方：swift-markdown、SwiftMath |
| `LociMobileUI` | iPhone 与 iPad 的界面与设计系统：只认 Host，入口是 `MobileRoot`，没配对时是 `PairingScreen`（相机由应用传进来），分享扩展的卡片是 `ShareCard`，等着送的链接经 `WaitingLinks` 交给 `MobileRoot`；下载离线只经 `OfflineShelf` 拿到；阅读与听复用 `LociReaderKit`；在 macOS 上也编译；系统框架可用 SwiftUI、ImageIO、UIKit、AppKit、AVFoundation、AVKit、MediaPlayer、WebKit、PDFKit | `LociModel` `LociReaderKit`；第三方：swift-markdown、SwiftMath |
| `LociMobileGallery` | 只用来截图的小应用：`LociMobileUI` 的视图接在假数据上，`script/ios-snapshots` 在 iOS 模拟器里打开每个场景截亮暗两张 | `LociModel` `LociMobileUI` |
| `Loci` | Mac 应用入口，把界面接到 Host 上 | `LociModel` `LociUI` `LociHost` |
| `LociMobile` | iPhone 与 iPad 应用入口（`iOS/LociMobile`，由 `iOS/Loci.xcodeproj` 构建）：从 `Info.plist` 读中继地址，建 `PairedMacs`，把打开的 `Host`、连接状态和下载离线（`FolderOffline`）交给 `MobileRoot`；开启后台音频支持锁屏播客播放；没配对时把相机（VisionKit、AVFoundation）交给 `PairingScreen`；连上 Mac 和回到前台时送出分享队列里的链接 | `LociModel` `LociClient` `LociMobileUI` |
| `LociShare` | 分享扩展（`iOS/LociShare`，同一个 Xcode 工程的第二个 target）：从分享的链接或文字取出链接，显示 `ShareCard`，把链接写进共享容器待发队列后收起，再在 `performExpiringActivity` 里试着直接送到 Mac；那里是唯一一处按住线程等待的地方（`ExpiringDelivery`），因为系统只在那个线程被按住时让扩展继续跑；系统框架可用 SwiftUI、UIKit、UniformTypeIdentifiers | `LociModel` `LociClient` `LociMobileUI` |

现在存在的全部模块：库模块 `LociModel`、`LociStore`、`LociMedia`、`LociRemote`、`LociClient`、`LociHost`、`LociReaderKit`、`LociUI`、`LociMobileUI`，以及可执行与应用目标 `Loci`、`LociMobileGallery`、`LociMobile`、`LociShare`。

## 三条不变量

1. **界面只认 Host 协议。** `LociUI` 和 `LociMobileUI` 引用不到 `LociStore`、`LociMedia` 或 `LociHost`，只能发命令、订阅数据。本机和远程因此是同一套界面，iPhone 和 iPad 看到的也是同一套命令。
2. **每条出口只有一个主人。** 磁盘归 `LociStore`；唯一的例外是 `Sources/LociClient/MachineFolder.swift`，客户端对配对过的 Mac 的名单、缓存、离线下载条目（`FolderOffline`，播客声音也分段写进它）以及手机分享来的链接队列（`shares.json`），因为 iPhone 上没有 `LociStore`；手机上这个文件夹在 App Group 的共享容器里，应用和分享扩展都经它读写。外部程序归 `LociMedia`，网络归 `LociMedia` 和 `LociRemote`，窗口级的 `UserDefaults` 偏好归 `LociUI`。
3. **核心不依赖界面。** 除了 `LociUI`、`Loci`、`LociMobileUI`、`LociMobileGallery`、`LociMobile`、`LociShare`，没有模块引用 SwiftUI、AppKit 或 UIKit。

第三方依赖也记在这张表里，模块只能引用它那一行列出的包；新增一个之前先问。Swift 包版本钉在 `Package.swift`，其他随包资源的来源和版本记在这里。

| 包 | 版本 | 模块 | 用在哪 |
|---|---|---|---|
| GRDB | 7.11.1 | `LociStore` | SQLite 与全文索引 |
| swift-markdown | 0.9.0 | `LociUI` `LociMobileUI` `LociMedia` | 阅读器把文章的 Markdown 解析成 TextKit 2 的文字；文章按段切开去翻译，界面按同样的段找译文 |
| HighlightSwift（swift-highlight） | 0.1.1 | `LociReaderKit` | 代码块的语法高亮，纯 Swift，不跑 JavaScript |
| SwiftMath | 1.7.3 | `LociUI` `LociMobileUI` | 公式排版 |
| whisper.cpp（`whisper.xcframework`） | b5454（校验和钉在 `Package.swift`） | `LociMedia` | 本机语音识别（Metal），逐词时间 |
| FluidAudio | 0.17.7 | `LociMedia` | 本机区分播客说话人，模型按需下载 |
| defuddle | 0.19.6 | `LociMedia`（资源） | 在不显示的网页里取正文转 Markdown。npm `defuddle@0.19.6` 的 `dist/index.full.js` 原样放在 `Sources/LociMedia/Resources/defuddle.js`，许可证在旁边；升级时换这两个文件并改这里的版本 |
| Mermaid | 12.3.0 | `LociUI`（资源） | 用官方解析器和排版引擎在隔离的 WebKit 页面离线生成图。npm `mermaid@12.3.0` 的 `dist/mermaid.min.js` 和 `LICENSE` 原样放在 `Sources/LociUI/Vendor/Mermaid`，同目录的 `THIRD-PARTY-NOTICES.txt` 随附内含组件的许可和源码地址。升级时根据官方包的源码映射更新这些文件和版本 |

GCD 只允许出现在 `Sources/LociStore/FileEvents.swift` 和 `Sources/LociReaderKit/RangedMedia.swift`：FSEvents 和 AVAssetResourceLoader 只能把回调交给一个队列，接到回调后立刻转成 `AsyncStream` 或交给主线程。

这三条都由 `Tests/ArchitectureTests` 检查。那里的 `Architecture.swift` 是这张表的可执行版本，两处一起改。

## 目录

```
Package.swift                 目标和依赖
Sources/<模块>/                一个文件一个类型或一件事
iOS/                          iPhone/iPad 应用：Loci.xcodeproj、LociMobile/、LociShare/、Config/
Tests/<模块>Tests/             模块的行为
Tests/ArchitectureTests/      架构规则和它自己的测试
Tests/LociUITests/Snapshot    把界面渲染成图
script/                       check · test · affected · format · bundle · run · ios · ios-snapshots · ios-e2e · release · measure-launch
docs/                         路线、设计、架构、功能地图、发布
docs/agents/                  派活、审阅、黑盒测试的说明
docs/spikes/                  验证的结论
output/                       构建产物、截图、日志（不提交）
```

## 工程选择

- **Mac 版只用 SwiftPM，没有 Xcode 工程。** 工程文件在多个 worktree 并行时总是冲突，也没法审阅。应用包由 `script/bundle` 和 `script/run` 组装。
- **iPhone/iPad 应用是一个引用这个包的薄 Xcode 工程（`iOS/Loci.xcodeproj`），由 `script/ios` 构建。** 分享扩展要嵌进应用，TestFlight 要带 provisioning profile 签名、archive、导出，这些 xcodebuild 都做好了。为了不冲突：源码在同步文件夹里，加删文件不改 `project.pbxproj`；构建设置都在 `iOS/Config/Loci.xcconfig`；`project.pbxproj` 只在加删 target 时改。它也不能是包里的可执行目标：`swift build` 会在 macOS 上编它。
- **Swift 6 语言模式，警告即错误。** 并发问题在编译期解决。
- **测试用 Swift Testing。**
- **格式用工具链自带的 `swift format`**，配置在 `.swift-format`。
- **架构规则写成测试**，不依赖额外的 lint 工具，报错信息直接给出改法。

## 测试分层

| 层 | 测什么 | 在哪 |
|---|---|---|
| 行为 | 一个模块对外承诺的事，不碰真实磁盘、网络、外部程序 | `Tests/<模块>Tests` |
| 架构 | 边界、禁用写法与文档一致性 | `Tests/ArchitectureTests` |
| 界面 | 渲染成图，亮暗两套 | `Tests/LociUITests`；iPhone/iPad 的在模拟器里截（`script/ios-snapshots`） |
| 场景 | `features.md` 里的场景，经 Host 走完整条路 | `Tests/LociHostTests` |
| iPhone 端到端 | 真实的 iPhone 应用在模拟器里，经真实中继连一台无头 Mac，按 `IP-S` 场景操作 | `iOS/LociE2E`；Mac 一侧是 `Tests/LociHostTests/PhoneHarness`（`script/ios-e2e`） |
| 黑盒 | 不读源码，只按场景操作真实应用 | 按 [agents/blackbox.md](agents/blackbox.md) 派出去做 |

真实网络和真实外部服务只出现在端到端与黑盒测试里，`script/check` 不依赖它们。

`script/ios-e2e` 是唯一连真实中继的测试，`script/check` 不跑它。它的几处安排：

- Mac 一侧是 `PhoneHarness`，平时跳过，`LOCI_E2E_DIR` 和中继的 `LOCI_RELAY_URL`、`LOCI_RELAY_KEY` 都有时才跑：在临时数据文件夹里种好测试资料库。UI 测试经那个文件夹发命令（`commands/`、`replies/`）。
- 专用模拟器 `Loci E2E iPhone`（`LOCI_E2E_DEVICE` 可换），系统语言中文、只有英文键盘，打的字原样进去；只用 `simctl` 启动，不开 Simulator.app。从别的应用粘贴的许可在模拟器里不会询问，脚本在每次安装后把它设成允许。
- 剪贴板由测试写 `clipboard.txt`，脚本用 `simctl pbcopy` 放进模拟器。
