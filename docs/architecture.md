# 架构

设计的来龙去脉在 [design.md](design.md)。这一页只说代码怎么分，以及哪些是工具强制的。

## 模块

```
            Loci（Mac 应用）                      LociMobile（iPhone 应用）
           ╱            ╲                             ╱            ╲
       LociUI          LociHost ────────────▶ LociClient      LociMobileUI ◀── LociMobileGallery（截图）
          │     ╱   │    │    │    │   ╲          │                │
          │  Store Agents Media Code Connect   LociRemote           │
          │     ╲   │    │    │    │   ╱          │                │
          └──────────────── LociModel ◀───────────┴────────────────┘
```

| 模块 | 职责 | 可以引用 |
|---|---|---|
| `LociModel` | 值类型、定位符、Host 协议与命令的请求和响应、线路注册表；系统框架可用 CryptoKit（`MachineID` 是公钥的指纹，邀请链接带校验和） | 无 |
| `LociStore` | 文件读写与监听、SQLite、全文索引、伙伴的 `agent/` 文件夹；别的 Mac 传来的文件（`UploadFolder`）；配对过的手机和推送给它们的记录（`PairedPhones`、`PushLedger`）；系统框架可用 Security（设备私钥、读其他浏览器 cookie 的密钥）、CryptoKit（缓存文件名）、Darwin（按目录描述符访问取材缓存）、CommonCrypto（解密 Chromium 浏览器的 cookie：AES-CBC 与 PBKDF2，CryptoKit 没有） | `LociModel`；第三方：GRDB |
| `LociAgents` | 各家 agent CLI 的协议驱动、会话、权限 | `LociModel` |
| `LociMedia` | 取回链接（yt-dlp、网页正文、PDF）、组件、Loci 自己的新版本（GitHub release、挂载 dmg、核对签名）、反馈的截图上传和 issue、转录、断句、区分说话人；系统框架可用 AVFoundation、CoreMedia、CoreGraphics（PDF 元数据）、CryptoKit（给存储桶的请求签名）、PDFKit（PDF 正文）、NaturalLanguage、WebKit（在不显示的网页里取正文；内置浏览器里哪些网站已登录，带着登录只发 GET 地读；在隔离的网页里跑数据源的解析）、Synchronization | `LociModel`；第三方：swift-markdown、FluidAudio |
| `LociCode` | 符号大纲、跳转定义、查找引用 | `LociModel` |
| `LociRemote` | 配对、加密通道（Noise）、中继（alma-relay 协议）、局域网发现（Bonjour）与本机直连地址、`loci` 命令连进来的本机 unix socket；推送的钥匙与密文（`PushKey`）和发推送的通道（`PushRelay`）；系统框架可用 CryptoKit、Network | `LociModel` |
| `LociClient` | 作为客户端连配对过的 Mac：`PairedMacs`（名单、每台 Mac 的连接、用邀请配对、移除）、`RemoteHost`（经加密会话调那台 Mac 的 `Host`，看过的值落盘供离线读）、两端共用的 `WireCodec`、名单和缓存的文件 `MachineFolder`（也存这台设备自己的面板顺序 `FolderPanelOrder`）；手机打开推送（`PushOpener`）、通知动作的队列（`NextUpAction`）。Mac 和 iPhone 共用，能为 macOS 和 iOS 编译；系统框架可用 CryptoKit（缓存文件名） | `LociModel` `LociRemote` |
| `LociConnect` | 连接器：MCP 客户端（Streamable HTTP）、OAuth 2.1（发现、动态注册、PKCE、换 token 与刷新）、在 `127.0.0.1` 上接浏览器回调；本机的日历和提醒事项：伙伴只读，你批准一张批准卡后建一个事件或提醒、撤回时删掉（只在 `PersonalWrites`）；系统框架可用 CryptoKit（PKCE）、Network（回环监听）、EventKit（日历和提醒事项，经系统授权） | `LociModel` |
| `LociHost` | 命令层的实现；按 `CardDelivery` 的规则推给手机的 `PushDelivery`，网关替手机收 `RegisterPush`；被别的 Mac 打开时的 `Gateway`、配对请求与邀请（`MachinesService`，打开别的 Mac 交给 `LociClient`）；伙伴的会话、上下文拼装与每日回顾；连接器的 credential proxy；系统框架可用 IOKit（有已配对的 Mac 时阻止空闲睡眠，读机型）、OSLog（反馈带上自己最近的日志） | 以上全部 |
| `LociReaderKit` | Mac 和手机共用的读与听：`Player`（播放一项视频或音频、记住听到哪）和它打开的 `PlayerSource`、经别的 Mac 分段读媒体的 `RangedMedia`、一页一页翻书的 `BookReader`（带 `BookPager.js`、`BookFiles`、`BookPageStyle`）、找公式的 `FormulaText`、给代码分类着色的 `CodeWord`、把回复切成各自重排的段（`ReplyChunks`）和把行间公式围成代码块（`DisplayMath`）；不画界面，在 macOS 和 iOS 上都编译；系统框架可用 AVFoundation、WebKit、UniformTypeIdentifiers | `LociModel`；第三方：HighlightSwift |
| `LociUI` | 界面与设计系统、菜单栏；系统框架可用 AVKit、AVFoundation（播放）、PDFKit（论文）、WebKit（内置浏览器）、ServiceManagement（登录时打开）、Charts（面板的图表行） | `LociModel` `LociReaderKit`；第三方：swift-markdown、Textual、SwiftMath |
| `LociMobileUI` | iPhone 的界面与设计系统：只认 Host，入口是 `MobileRoot`，没配对时是 `PairingScreen`（相机由应用传进来），分享扩展的卡片是 `ShareCard`，等着送的链接（`WaitingLinks`）经 `.waitingLinks` 交给 `MobileRoot`；在 macOS 上也编译；系统框架可用 Charts（图表行）、ImageIO（把封面和头像的字节变成图）、UIKit（只在 iOS 上：条目横滑的手势，让外面的滚动等它）；本机面板顺序只经 LociModel 的 `PanelOrdering` 拿到，下载离线只经 `OfflineShelf` 拿到；颜色（`Ink`、`Tone`）用 `LociGlance` 的，自己不再写一份；资料库、阅读（`PhoneReadingText` 排出和 Mac 一字不差的文字，好让划线两边互认）、读书和播客的播放器用 `LociReaderKit` 的；系统框架另可用 AVFoundation、AVKit（AirPlay）、MediaPlayer（锁屏与控制中心）、WebKit（书） | `LociModel` `LociGlance` `LociReaderKit`；第三方：Textual、swift-markdown、SwiftMath |
| `LociGlance` | 小组件和实时活动能看到的东西：`Glance`（首页最多 6 个面板缩成小组件画得出的行、有截止时间的下一步卡片、伙伴的名字和小头像）、何时倒计时（`DeadlinePick`）和何时显示伙伴在想（`ReplyActivityRule`），以及小组件和实时活动的视图（纯 SwiftUI，在 macOS 上也编译）；手机这一侧颜色的唯一来源 `Ink` 和 `Tone`，界面、小组件、实时活动都用它。小组件扩展装不下界面模块（Textual、Charts），所以颜色放在这里，让界面依赖它，而不是反过来；系统框架可用 ImageIO（把头像缩小） | `LociModel` |
| `LociMobileGallery` | 只用来截图的小应用：`LociMobileUI` 和 `LociGlance` 的视图接在假的数据上，`script/ios-snapshots` 在 iOS 模拟器里打开每个场景截亮暗两张 | `LociModel` `LociMobileUI` `LociGlance` |
| `Loci` | 应用入口，把界面接到 Host 上 | `LociModel` `LociUI` `LociHost` |
| `LociTool` | `loci` 命令：读参数，把动词翻成 Host 命令，经本机 socket 发给应用，打印回复。打包成 `Contents/Helpers/loci` | `LociModel` `LociRemote` |
| `LociMobile` | iPhone 应用入口（`iOS/LociMobile`，由 `iOS/Loci.xcodeproj` 构建）：从 `Info.plist` 读中继地址，建 `PairedMacs`，把打开的 `Host`、连接状态、本机面板顺序和下载离线（`FolderOffline`）交给 `MobileRoot`；`Info.plist` 开了后台音频，播客锁屏后继续，回到前台时让 `PairedMacs` 立刻续接；没配对时把相机（VisionKit 的取景、AVFoundation 的授权）交给 `PairingScreen`；`GlanceKeeper` 把 `Glance` 写进共享容器、刷新小组件（WidgetKit）、发出小组件里攒下的勾选，并开始和结束实时活动（ActivityKit）；`WaitingShares` 在连上 Mac 和回到前台时送出分享来的链接，把队列交给 `MobileRoot` | `LociModel` `LociClient` `LociMobileUI` `LociGlance` |
| `LociWidgets` | 小组件扩展（`iOS/LociWidgets`，同一个 Xcode 工程的第二个 target）：面板小组件（AppIntent 选面板，`Button(intent:)` 勾条目只写进待发队列，不联网）和两个实时活动的样子；系统框架可用 WidgetKit、AppIntents、ActivityKit | `LociModel` `LociClient` `LociGlance` |
| `LociActivities` | `iOS/LociActivities`，同时编进应用和两个扩展：两个实时活动的 `ActivityAttributes`（ActivityKit 只在 iOS 上，所以不放进 `LociGlance`）和共享容器的 App Group 名 | `LociModel` |
| `LociShare` | 分享扩展（`iOS/LociShare`，Xcode 工程的第三个 target）：从分享的链接或文字取出链接，显示 `ShareCard`，把链接写进待发队列后收起，再在 `performExpiringActivity` 里试着自己送到 Mac；那里是唯一一处按住线程等待的地方（`ExpiringDelivery`），因为系统只在那个线程被按住时让扩展继续跑；系统框架可用 UIKit、UniformTypeIdentifiers | `LociModel` `LociClient` `LociMobileUI` |
| `LociNotify` | 通知服务扩展（`iOS/LociNotify`，Xcode 工程的第四个 target）：用 `PushOpener` 打开 Mac 封给这台手机的推送，填标题正文、附上伙伴头像；打不开的保持占位文字 | `LociModel` `LociClient` `LociGlance` |

现在已经存在的模块：`LociModel`、`LociStore`、`LociAgents`、`LociMedia`、`LociRemote`、`LociClient`、`LociConnect`、`LociHost`、`LociUI`、`LociReaderKit`、`LociMobileUI`、`LociGlance`、`LociMobileGallery`、`Loci`、`LociTool`、`LociMobile`、`LociWidgets`、`LociActivities`、`LociShare`、`LociNotify`。其余在用到时创建，创建时照这张表。

## 三条不变量

1. **界面只认 Host 协议。** `LociUI` 和 `LociMobileUI` 引用不到 `LociStore`、`LociAgents`，只能发命令、订阅数据。本机和远程因此是同一套界面，iPhone 看到的也是同一套命令。
2. **每条出口只有一个主人。** 磁盘归 `LociStore`；唯一的例外是 `Sources/LociClient/MachineFolder.swift`，客户端对配对过的 Mac 的名单、缓存、本机面板顺序和下载离线的条目（`FolderOffline`，播客的声音也是分段写进它），以及手机上小组件看的 `glance.json`、待发的勾选 `ticks.json`、分享来的链接 `shares.json`、通知动作 `actions.json`、推送注册 `push.json` 和打开过的推送，因为 iPhone 上没有 `LociStore`；手机上这个文件夹在 App Group 的共享容器里，应用和小组件扩展都经它读写。外部程序归 `LociAgents` 和 `LociMedia`（`gh` 的登录也由 `LociAgents` 去问），网络归 `LociMedia`、`LociRemote` 和 `LociConnect`。本机的 unix socket 也算网络：Network 框架只在 `LociRemote`，应用这头（`LociHost`）和 `loci` 命令那头（`LociTool`）都经它收发。
3. **核心不依赖界面。** 除了 `LociUI`、`Loci`、`LociMobileUI`、`LociGlance`、`LociMobileGallery`、`LociMobile`、`LociWidgets`、`LociShare`，没有模块引用 SwiftUI、AppKit 或 UIKit。关掉窗口，会话照样跑。

第三方依赖也记在这张表里，模块只能引用它那一行列出的包；新增一个之前先问。Swift 包版本钉在 `Package.swift`，其他随包资源的来源和版本记在这里。

| 包 | 版本 | 模块 | 用在哪 |
|---|---|---|---|
| GRDB | 7.11.1 | `LociStore` | SQLite 与全文索引 |
| swift-markdown | 0.9.0 | `LociUI` `LociMobileUI` `LociMedia` | 阅读器把文章的 Markdown 解析成 TextKit 2 的文字；文章按段切开去翻译，界面按同样的段找译文 |
| Textual | 0.5.0 | `LociUI` `LociMobileUI` | 对话里伙伴的回复、划线里的回答（流式 Markdown） |
| HighlightSwift（swift-highlight） | 0.1.1 | `LociReaderKit` | 代码块的语法高亮，纯 Swift，不跑 JavaScript |
| SwiftMath | 1.7.3 | `LociUI` `LociMobileUI` | 公式排版 |
| whisper.cpp（`whisper.xcframework`） | b5454（与 v1.9.5 同一次构建，校验和钉在 `Package.swift`） | `LociMedia` | 本机语音识别（Metal），逐词时间 |
| FluidAudio | 0.17.7 | `LociMedia` | 本机区分播客说话人，模型按需下载 |
| defuddle | 0.19.6 | `LociMedia`（资源） | 在不显示的网页里取正文转 Markdown。npm `defuddle@0.19.6` 的 `dist/index.full.js` 原样放在 `Sources/LociMedia/Resources/defuddle.js`，许可证在旁边；升级时换这两个文件并改这里的版本 |
| Mermaid | 12.3.0 | `LociUI`（资源） | 用官方解析器和排版引擎在隔离的 WebKit 页面离线生成图。npm `mermaid@12.3.0` 的 `dist/mermaid.min.js` 和 `LICENSE` 原样放在 `Sources/LociUI/Vendor/Mermaid`，同目录的 `THIRD-PARTY-NOTICES.txt` 随附内含组件的许可和源码地址。升级时根据官方包的源码映射更新这些文件和版本。 |

Textual 自带 swiftui-math、swift-concurrency-extras 两个传递依赖。GCD 只允许出现在 `Sources/LociStore/FileEvents.swift` 和 `Sources/LociReaderKit/RangedMedia.swift`：FSEvents 和 AVAssetResourceLoader 只能把回调交给一个队列，接到回调后立刻转成 `AsyncStream` 或交给主线程。

这三条都由 `Tests/ArchitectureTests` 检查。那里的 `Architecture.swift` 是这张表的可执行版本，两处一起改。

## 目录

```
Package.swift                 目标和依赖
Sources/<模块>/                一个文件一个类型或一件事
iOS/                          iPhone 应用：Loci.xcodeproj、LociMobile/ 的源码与资源、Config/ 的 xcconfig 和 Info.plist
Tests/<模块>Tests/             模块的行为
Tests/ArchitectureTests/      架构规则和它自己的测试
Tests/LociUITests/Snapshot    把界面渲染成图
script/                       check · test · affected · format · bundle · run · ios · ios-snapshots · ios-e2e · release · measure-launch
docs/                         路线、设计、架构、功能地图、agent、发布
docs/agents/                  派活、审阅、黑盒测试的说明
docs/spikes/                  验证的结论
output/                       构建产物、截图、日志（不提交）
```

## 工程选择

- **Mac 版只用 SwiftPM，没有 Xcode 工程。** 工程文件在多个 worktree 并行时总是冲突，也没法审阅。应用包由 `script/run` 组装。
- **iPhone 应用是一个引用这个包的薄 Xcode 工程（`iOS/Loci.xcodeproj`），由 `script/ios` 构建。** 通知、小组件、分享扩展要嵌进应用，TestFlight 要带 provisioning profile 签名、archive、导出，这些 xcodebuild 都做好了，手拼要每加一个扩展重写一遍。为了不冲突：源码在同步文件夹里，加删文件不改 `project.pbxproj`；构建设置都在 `iOS/Config/Loci.xcconfig`；`project.pbxproj` 只在加 target 时改。它也不能是包里的可执行目标：`swift build` 会在 macOS 上编它。
- **Swift 6 语言模式，警告即错误。** 并发问题在编译期解决。
- **测试用 Swift Testing。**
- **格式用工具链自带的 `swift format`**，配置在 `.swift-format`。
- **架构规则写成测试**，不依赖额外的 lint 工具，报错信息直接给出改法。

## 测试分层

| 层 | 测什么 | 在哪 |
|---|---|---|
| 行为 | 一个模块对外承诺的事，不碰真实磁盘、网络、外部程序 | `Tests/<模块>Tests` |
| 架构 | 边界与禁用写法 | `Tests/ArchitectureTests` |
| 界面 | 渲染成图，亮暗两套 | `Tests/LociUITests`；iPhone 的在模拟器里截（`script/ios-snapshots`） |
| 场景 | `features.md` 里的场景，经 Host 走完整条路 | `Tests/LociHostTests`（模块出现后） |
| iPhone 端到端 | 真实的 iPhone 应用在模拟器里，经真实中继连一台无头 Mac，按 `IP-S` 场景操作 | `iOS/LociE2E`；Mac 一侧是 `Tests/LociHostTests/PhoneHarness`（`script/ios-e2e`） |
| 黑盒 | 不读源码，只按场景操作真实应用 | 按 [agents/blackbox.md](agents/blackbox.md) 派出去做 |

真实的 agent CLI、真实的网络只出现在评测和黑盒里，`script/check` 不依赖它们。

`script/ios-e2e` 是唯一连真实中继的测试，`script/check` 不跑它。它的几处安排：

- Mac 一侧是 `PhoneHarness`，平时跳过，`LOCI_E2E_DIR` 和中继的 `LOCI_RELAY_URL`、`LOCI_RELAY_KEY` 都有时才跑：临时数据、`FakeAgent` 回答、`HarnessSeed` 和 `HarnessLibrary` 种好的数据。UI 测试经那个文件夹发命令（`commands/`、`replies/`），命令列在 `HarnessCommand`。
- Mac 发的推送写成 `.apns` 文件，脚本用 `simctl push` 投给模拟器。模拟器这样收到的推送不经通知服务扩展，打开密文的场景（IP-S61、IP-S62、IP-S65）在这里跳过，并写明原因。
- 专用模拟器 `Loci E2E iPhone`（`LOCI_E2E_DEVICE` 可换），系统语言中文、只有英文键盘，打的字原样进去；只用 `simctl` 启动，不开 Simulator.app。从别的应用粘贴的许可在模拟器里不会询问，脚本在每次安装后把它设成允许。
- 剪贴板由测试写 `clipboard.txt`，脚本用 `simctl pbcopy` 放进模拟器。

以下例外都在 `Tests/LociAgentsTests`：

- `SystemLauncherTests` 会启动 `/bin/cat` 和 `/bin/sh`。把管道接成 `AsyncStream` 的那一层只有对着真实进程才测得出问题（退出与最后一块输出的先后、写给已经退出的进程），这两个程序每台 Mac 都有，不碰网络。别的测试不启动程序。
- `PiLiveTests` 对着真实的 pi 跑，默认跳过，`LOCI_PI=<pi 的路径>` 时才跑，会花一点额度。加上 `LOCI_PI_RECORD=<目录>`，它把每段对话录成 fixture；`PiReplayTests` 在 `script/check` 里回放这些录音。pi 升级后重录一遍，就知道协议变了没有。
- `OmpLiveTests` 同样默认跳过，用 `LOCI_OMP=<omp 的路径>` 开启、`LOCI_OMP_RECORD=<目录>` 录制；`OmpReplayTests` 离线回放 omp 的真实录音。

`LoopbackTests`（`Tests/LociConnectTests`）在 `127.0.0.1` 上开真实的监听，用本机的 HTTP 请求模拟浏览器回来；只走回环，不碰网络。连接器的其他测试都用内存里假的 MCP 服务器和授权服务器。

另外，`LocalSocketTests`（`Tests/LociRemoteTests`）和 `ToolScenarioTests`（`Tests/LociHostTests`）在 `/tmp` 下开真实的 unix socket：socket 路径最长 104 字节，系统的临时文件夹太深。不碰网络。
