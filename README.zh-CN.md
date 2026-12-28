<div align="center">

<p>
  <img src="script/resources/Loci.png" width="88" height="88" alt="Loci">
</p>

<h3>安静本身就是功能。</h3>

<p>
  <b>Loci</b> 是运行在 macOS、iPhone 与 iPad 上的原生媒体与阅读资料库，把你挑中的<b>文章</b>、<b>论文</b>、<b>视频</b>、<b>播客</b>与<b>书</b>存为本机可读文件——端上转录、双语对照、独立划线，无需账号即可跨设备端到端加密同步。
</p>

<p>
  <a href="#install"><b>下载与构建</b></a> &nbsp;·&nbsp;
  <a href="./site/index.html">官网</a> &nbsp;·&nbsp;
  <a href="#highlights">核心体验</a> &nbsp;·&nbsp;
  <a href="#storage">文件与数据</a> &nbsp;·&nbsp;
  <a href="#architecture">架构</a> &nbsp;·&nbsp;
  <a href="./docs/design.md">设计文档</a> &nbsp;·&nbsp;
  <a href="./README.md">English</a>
</p>

<p>
  <a href="#install"><img src="https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-macOS_26%2B_%C2%B7_iOS_26%2B-D98E1F?style=flat-square&labelColor=191816" alt="macOS 26+ 与 iOS 26+"></a>
  <a href="#architecture"><img src="https://img.shields.io/badge/Swift-6.2-2C2824?style=flat-square&labelColor=191816" alt="Swift 6.2"></a>
  <a href="#storage"><img src="https://img.shields.io/badge/%E5%AD%98%E5%82%A8-%E6%9C%AC%E6%9C%BA%E6%96%87%E4%BB%B6_%2B_SQLite_WAL-2C2824?style=flat-square&labelColor=191816" alt="本机可读文件与 SQLite WAL"></a>
  <a href="#sync"><img src="https://img.shields.io/badge/%E5%90%8C%E6%AD%A5-Noise_%E7%AB%AF%E5%88%B0%E7%AB%AF%E5%8A%A0%E5%AF%86-2C2824?style=flat-square&labelColor=191816" alt="Noise 端到端加密同步"></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF-%E4%B8%93%E6%9C%89-2C2824?style=flat-square&labelColor=191816" alt="专有许可"></a>
</p>

</div>

<a id="install"></a>

## 下载与构建

本机与多设备间的全部功能**无需注册账号、无云端数据库、无统计追踪**即可直接使用。

| 平台 | 架构与系统要求 | 获取与构建方式 |
| :--- | :--- | :--- |
| **macOS** | Apple 芯片 & Intel 通用包 · macOS 26+ · SwiftUI + AppKit（`TextKit 2`、`PDFKit`、`AVKit`、`WebKit`） | [**`Loci (Beta).dmg`**](https://loci-dl.kumi.im/loci/Loci-Beta-1.8.31.dmg) · [`latest.json`](https://loci-dl.kumi.im/loci/latest.json) · `script/run` |
| **iPhone & iPad** | 原生 SwiftUI + UIKit · iOS / iPadOS 26+ · `LociMobile` + `LociShare` 分享扩展 _（配对 Mac 使用）_ | 内部 **TestFlight**（`script/ios-release`） · 数据线直装（`script/ios --phone`） |

**在 macOS 上从源码构建**（需 **Xcode 27** 及以上）：

```sh
script/test    # 构建并运行受当前改动影响的测试目标
script/run     # 构建并启动 output/Loci (Beta).app
```

<details>
<summary><b>独立数据目录、iPhone 真机直装与增量更新机制</b></summary>

<br>

**指定独立的数据文件夹运行**（不读写默认的 `~/Loci-Beta`）：

```sh
script/run --root /tmp/loci-sandbox
```

**用免费 Apple ID 经数据线装到自己的 iPhone**（在 Xcode 登录个人团队即可签名）：

```sh
script/ios --phone                     # 构建、签名，安装到名为 iPhone 的设备并启动
script/ios --phone --device <设备名>    # 设备名取自 `xcrun devicectl list devices`
```

**打包签名版 macOS `.dmg` 与冷启动实测**：

```sh
LOCI_ARCHS="arm64 x86_64" script/release
script/measure-launch --app "output/Loci (Beta).app"
```

macOS 版因需按需管理 `yt-dlp`、`FFmpeg` 与 `QuickJS`（统一置于 `~/Library/Application Support/Loci/`），不在 Mac App Store 分发。当前测试版使用 `Loci Signing` 证书签名（首次打开请在**系统设置 › 隐私与安全性**中点**仍要打开**）。应用内更新在后台从 `loci-dl.kumi.im` 下载约 14.5 MB 的 `bsdiff` 二进制补丁，逐文件核对 SHA-256 与 `codesign --verify --deep --strict`，并由 30 秒启动守护进程在启动异常时自动回滚至旧版。详见 [docs/releasing.md](docs/releasing.md)。

</details>

<a id="highlights"></a>

## 核心体验

- **统一资料库，每一份都是你挑的**：`⌘V` 粘贴链接或拖入文件，即可收进文章、PDF 论文、视频、播客与 EPUB 2/3 或 TXT 电子书。支持统一 `16:10` 封面的画廊（无图资料自动绘制站点首字印章纸面封面）与资料列表、记录「为什么收它」、从底部任务胶囊（`TaskDock`）暂停或继续多阶段任务，以及一键释放本地音视频空间改为在线看，同时完整留存文稿、译文、章节、重点与划线。
- **不改写原始资料的划线与想法**：无论是一句话、一张配图、一段音视频时间，还是右栏顶部的「整篇的想法」，都以只追加的形式独立写入资料目录外的 `notes/library/<id>.jsonl`，由统一的 `loci://library/<id>#...` 定位符寻址——重新抓取、整理排版或调整字号都不会丢失位置。

### 阅读：TextKit 2、PDFKit 与 WebKit

- **原生衬线排版（`TextKit 2`）**：文章正文采用 `New York`（西文）与 `宋体`（`Songti SC`，中文）混排，精细收紧全角标点字距；支持贴合阅读器亮暗配色的离线 **Mermaid**（`12.3.0`）图表、**SwiftMath** 数学公式、纯 Swift **HighlightSwift** 代码着色、横向滚动圆角表格与 `⌘F` 页内搜索。
- **四档双语对照与一键整理排版**：在「原文、译文在上、原文在上、只要译文」四档间随时切换（与视频字幕共用选择），次语言自动缩小字号、收紧行距，如页边注般主次分明。翻译网页文章时同步完成整理排版——模型只指出站点带入的杂讯块、标题层级与代码语言，正文一字不改。在译文上选词划线同样挂在原文段落上，切换语言档位依然精准高亮。
- **论文（`PDFKit`）与书（`WebKit`）**：在文章分类中直接用 `PDFKit` 阅读学术论文并对照右栏划线；EPUB 2/3 与 TXT 电子书（支持 `GB18030` 自动切章）提供**自动双栏**、居中 36 字宽**单页**与连续**滚动**三种阅读模式，具备书的目录、脚注跳转返回与跨设备同步的锚点位置（`BookSpot`）。

### 视听：端上 Metal 转录与双栏播客

- **受管媒体组件与渐进管线**：`yt-dlp`、`FFmpeg` 与 `QuickJS` 独立收纳于 `~/Library/Application Support/Loci/`（优先复用本机 Homebrew `yt-dlp`，纯文本阅读无需下载）。音视频依次流经「取回 → 转录 → 断句 → 翻译 → 章节」，取回后即可播放，后续每完成一步即时在阶段尺（`StageRuler`）与页面点亮。
- **本机 `whisper.cpp` 与 `FluidAudio` 说话人区分**：语音识别完全在 Mac 本机经 Metal 加速运行，提供从 `Tiny` 到 `Large v3` 共 **7 款按需下载的语音模型**（默认 `Large v3 Turbo` 压缩版）与逐词时间戳；播客由 `FluidAudio` 在本机离线区分说话人，支持自动识名与整集内联改名。
- **双栏单集页、按需挑重点与全局播放条**：播客单集页左栏（封面、信息、章节）与右栏（按说话人分段文稿）各自独立滚动。点击「挑重点」可结合收进时写下的理由生成带标题与理由的重点段落（`keypoints.json`），开启「只看重点」（`FoldOthers`）即可折叠或跳过其余部分。视频支持实时双语字幕样式（`SubtitleStyle`）、四角吸附视频小窗（`VideoCorner`）与系统画中画；页面下方的播放条（`PlayBar`）与系统正在播放跨页常驻。

### 克制的关注与自备模型服务

<table>
  <tr>
    <td width="50%" valign="top">
      <b>克制的关注（只读 <code>GET</code>）</b><br><br>
      关注 YouTube 频道、小宇宙节目、Apple 播客与 RSS/Atom 源。轻量的 <code>FollowLine</code> 每小时在后台发起无 Cookie 只读 <code>GET</code> 请求（支持 <code>304</code> 缓存校验），新一期仅在视频与播客画廊上方的头像旁亮起一枚安静的小墨点——不自动下载、不打断阅读，只有你在关注页点选并经导入卡片确认的单集才会进入资料库。
    </td>
    <td width="50%" valign="top">
      <b>内置多标签浏览器与模型服务</b><br><br>
      内置共享登录态的多标签 <code>WKWebView</code> 浏览器，支持自定义起始页常用站点、正文链接网页浮层（<code>WebOverlay</code>）、一次性本机 PBKDF2/AES 解密导入 Chromium 系浏览器登录态，以及地址栏右侧资料库按钮一键收藏正文、关联视频与论文。模型服务支持同时配置 OpenAI、Anthropic、OpenRouter、DeepSeek、Kimi、智谱、通义千问、硅基流动、火山方舟、MiniMax 或自定义兼容接口，分别指定<b>工具模型</b>与<b>翻译模型</b>；密钥以 <code>0600</code> 权限独立存于本机 <code>secrets/</code>，绝不写入 <code>~/Loci</code>。
    </td>
  </tr>
</table>

<a id="sync"></a>

### 跨设备随行：无账号 Noise 端到端加密

- **公钥信任，不绑云账号**：多台 Mac 之间支持双向配对，iPhone 与 iPad 作为纯粹的客户端连回所选 Mac；支持同一局域网 Bonjour 发现后 4 位码核对、VisionKit 扫描二维码，或粘贴一次性 `loci://pair/…` 邀请链接。信任完全建立在设备间交换的公钥之上，移除设备立即吊销握手并断开连接。
- **自动无感升级线路（`局域网直连 → 隧道直连 → 加密中继`）**：通信全程运行在 **Noise** 端到端加密之上，拆分为独立的控制连接与分段媒体数据连接（`RangedMedia`），拖动大视频或阅读 PDF 不阻塞界面响应。客户端优先走局域网 Bonjour（`_loci._tcp`）直连，跨网络时自动拨号升级至 **Tailscale / VPN 隧道直连地址**（`100.x` / MagicDNS），不通时在 `1.5 秒` 内回落至只见密文的 `alma-relay` 中继；也可按设备设为**仅直连**。
- **原生 iPhone 与 iPad 端（`LociMobile` + `LociShare`）**：打开文章、论文与书时全屏只留排好版的正文（`New York` 与 `宋体`），轻点屏幕中央唤出阅读栏、书的目录、进度拖动与 `Aa`；划线与阅读位置双向同步；播客支持后台与锁屏播放、AirPlay 及右上角琥珀色播放环（`ListenRing`）；支持单条资料下载离线（`OfflineShelf`）、在移动中枢（`CompanionHub`）一键切换正在看的 Mac，以及从系统分享菜单「分享到 Loci」（`LociShare` 离线排队并在 `performExpiringActivity` 内后台直达 Mac）。

<a id="storage"></a>

## 文件结构与流畅度预算

内容是 `~/Loci` 下的可读文件，状态与全文检索是 `loci.sqlite`（SQLite WAL 模式）；删掉数据库文件，一切仍可从磁盘文件完整重建。

```text
~/Loci/
├─ library/<短名>-<uuidv7>/
│  ├─ item.json               种类、标题、作者、来源链接、语言、时长、内容哈希、为什么收它
│  ├─ import.json             保存到本地或在线看、画质、字幕来源、语音识别与翻译选择
│  ├─ content.md / .pdf       文章 Markdown 正文，或学术论文 PDF
│  ├─ book.epub / .txt        原样保存的 EPUB 2/3 或 TXT 书
│  ├─ images/ · cover.*       正文配图与封面
│  ├─ media.*                 本地音视频文件（释放空间后可改为在线播放）
│  ├─ transcript.json         逐句文稿、起止时间、说话人编号与逐词时间
│  ├─ translations/           按段或按句对齐的译文
│  ├─ outline.json            章节大纲
│  └─ keypoints.json          按需挑出的重点段落、标题与理由
├─ notes/library/<id>.jsonl   只追加的划线与想法，独立存于资料文件夹之外
├─ follows.json               关注的频道与播客源
├─ settings.json              应用偏好与模型服务商配置（不含密钥）
└─ loci.sqlite                可重建的 WAL 镜像、FTS5 全文索引、阅读进度与任务队列
```

<details>
<summary><b>跨文章、论文、电子书与音视频统一的 <code>loci://</code> 定位符</b></summary>

<br>

划线、引文与阅读位置共用同一套持久化定位符：

```text
loci://library/<id>#t=204.1,207.8                             音视频：起止秒数
loci://library/<id>#quote=<原文>&pre=<前文>&post=<后文>        文章：引文加上下文锚定
loci://library/<id>#page=3&rect=…                             PDF 论文：页码与矩形区域
loci://library/<id>#chapter=3&node=1.0.8&char=51&share=4231   电子书：节点路径、字符偏移与全书万分比
loci://library/<id>                                           整篇的想法
```

文章划线采用引文与前后文匹配而非脆弱的字符偏移，整理排版或重抓正文后仍能精准归位；电子书不存页码，改变字号或窗口宽度后打开依然停在同一句。

</details>

### 流畅度预算

| 指标 | 预算 |
| :--- | :--- |
| **冷启动到资料库首屏显示** | `< 0.5 秒`（由 `script/measure-launch` 实测） |
| **长文章与长文稿连续滚动** | 前台 `120 fps` 不掉帧 |
| **打开一份已缓存的资料** | `< 100 毫秒` 出首屏 |
| **空闲内存占用** | `< 200 MB` |

<a id="architecture"></a>

## 架构与文档

Loci 全部以 **Swift 6.2** 语言模式编写（警告即错误、`@Observable`、结构化并发，无裸锁与随意 GCD）。macOS 端完全由 `Package.swift` 经 SwiftPM 构建，无 Xcode 工程文件冲突；iPhone 与 iPad 端使用薄壳 `iOS/Loci.xcodeproj` 组装 `LociMobile` 与 `LociShare`。所有模块边界与文档一致性均写成 `Tests/ArchitectureTests/` 中的可执行测试：

1. **界面只认 `Host` 协议**：`LociUI` 与 `LociMobileUI` 无法引用 `LociStore`、`LociMedia` 或 `LociHost`；本机进程内调用与远程 Noise 加密连接运行同一套命令与订阅协议。
2. **每条出口只有一个主人**：macOS 上只有 `LociStore` 读写磁盘（iOS 客户端由 `MachineFolder` 管理缓存与离线条目），只有 `LociMedia` 启动外部程序，只有 `LociMedia` 与 `LociRemote` 访问网络。
3. **核心不依赖界面**：`LociModel`、`LociStore`、`LociMedia`、`LociRemote`、`LociClient`、`LociHost` 与 `LociReaderKit` 均不引入 SwiftUI、AppKit 或 UIKit。

<details>
<summary><b>查看全部 13 个 Swift 模块</b></summary>

<br>

| 模块 | 职责 |
| :--- | :--- |
| `LociModel` | 值类型、`loci://` 定位符、`Host` 命令与订阅协议、线路注册表（仅依赖 `CryptoKit`） |
| `LociStore` | 文件读写与 `FSEvents` 监听、`GRDB` SQLite WAL 与 FTS5 全文索引、`SecretFolder`（`0700`/`0600`）、Chromium 登录解密、`bspatch` 增量补丁 |
| `LociMedia` | `yt-dlp` / `FFmpeg` / `QuickJS` 调度、`defuddle` 正文提取、`FollowReader`、模型服务流式调用、Metal `whisper.cpp`、`FluidAudio` 说话人区分 |
| `LociRemote` | Noise 端到端加密握手与传输、`alma-relay` 协议、Bonjour（`_loci._tcp`）局域网发现与直连地址广播 |
| `LociClient` | 跨 `macOS` 与 `iOS` 共用的 `RemoteHost`、`PairedMacs`、`WireCodec`、离线缓存与 `FolderOffline` 离线下载 |
| `LociHost` | `Host` 命令层实现、媒体任务管线、每小时 `FollowLine`、接收远程连接的 `Gateway`、IOKit 电源防休眠断言 |
| `LociReaderKit` | `macOS` 与 `iOS` 共用的播放器（`Player`、`RangedMedia`）、WebKit 翻页器 `BookReader`、`FormulaText` 与 `HighlightSwift` 代码着色 |
| `LociUI` | macOS 26 界面与暖黑 / 暖白设计系统（`TextKit 2`、`PDFKit`、`AVKit`、`WebKit`、离线 `Mermaid`、`SwiftMath`） |
| `LociMobileUI` | iOS / iPadOS 26 界面（`MobileRoot`、`PairingScreen`、沉浸式阅读页、`ListenPage`、`CompanionHub`、`ShareCard`） |
| `LociMobileGallery` | 供 `script/ios-snapshots` 在模拟器中渲染亮暗双色快照的独立入口 |
| `Loci` · `LociMobile` · `LociShare` | macOS 应用入口、iPhone/iPad 应用入口与 iOS 系统分享扩展 |

</details>

### 延伸阅读

| 文档 | 内容 |
| :--- | :--- |
| [docs/design.md](docs/design.md) | 产品形态、视觉色板、本机文件目录、关注机制与 Noise 远程设计 |
| [docs/features.md](docs/features.md) | 领域词汇表（与 Swift 类型名一一对应）及带编号验收场景 |
| [docs/architecture.md](docs/architecture.md) | 模块依赖图、已批准的第三方依赖表与测试分层 |
| [docs/roadmap.md](docs/roadmap.md) | 已发布里程碑与 2.0 聚焦方向 |
| [docs/releasing.md](docs/releasing.md) | 版本号、代码签名、Cloudflare R2 `bsdiff` 增量更新与 TestFlight 打包 |
| [CHANGELOG.md](CHANGELOG.md) | 按版本记录的用户可见变化 |
| [AGENTS.md](AGENTS.md) | 在本仓库工作的协作准则、设计原则与工程纪律 |

_（`0.2` 至 `0.11` 版本为早期的 Tauri 应用，其代码归档在 `tauri` 标签上。）_

<a id="license"></a>

## 许可

专有软件（Proprietary）。Copyright (c) 2026 Umupa. 保留所有权利——详见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)。
