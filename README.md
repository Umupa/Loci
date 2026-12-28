<div align="center">

<p>
  <img src="script/resources/Loci.png" width="88" height="88" alt="Loci">
</p>

<h3>Quiet is a feature.</h3>

<p>
  <b>Loci</b> is a native library for <b>articles</b>, <b>papers</b>, <b>videos</b>, <b>podcasts</b>, and <b>books</b> on macOS, iPhone, and iPad — stored as plain files on your Mac, transcribed on-device, and synced end-to-end encrypted without an account.
</p>

<p>
  <a href="#install"><b>Download &amp; Build</b></a> &nbsp;·&nbsp;
  <a href="./site/index.html">Website</a> &nbsp;·&nbsp;
  <a href="#highlights">Highlights</a> &nbsp;·&nbsp;
  <a href="#storage">Plain Files</a> &nbsp;·&nbsp;
  <a href="#architecture">Architecture</a> &nbsp;·&nbsp;
  <a href="./docs/design.md">Design</a> &nbsp;·&nbsp;
  <a href="./README.zh-CN.md">简体中文</a>
</p>

<p>
  <a href="#install"><img src="https://img.shields.io/badge/platform-macOS_26%2B_%C2%B7_iOS_26%2B-D98E1F?style=flat-square&labelColor=191816" alt="macOS 26+ and iOS 26+"></a>
  <a href="#architecture"><img src="https://img.shields.io/badge/Swift-6.2-2C2824?style=flat-square&labelColor=191816" alt="Swift 6.2"></a>
  <a href="#storage"><img src="https://img.shields.io/badge/storage-plain_files_%2B_SQLite_WAL-2C2824?style=flat-square&labelColor=191816" alt="Plain files and SQLite WAL"></a>
  <a href="#sync"><img src="https://img.shields.io/badge/sync-Noise_E2EE-2C2824?style=flat-square&labelColor=191816" alt="Noise end-to-end encrypted sync"></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-Proprietary-2C2824?style=flat-square&labelColor=191816" alt="Proprietary license"></a>
</p>

</div>

<a id="install"></a>

## Download & Build

Everything on your Macs, iPhone, and iPad works **without an account, cloud database, or telemetry**.

| Platform | Target & Requirements | Distribution & Build |
| :--- | :--- | :--- |
| **macOS** | Apple silicon & Intel universal · macOS 26+ · SwiftUI + AppKit (`TextKit 2`, `PDFKit`, `AVKit`, `WebKit`) | [**`Loci (Beta).dmg`**](https://loci-dl.kumi.im/loci/Loci-Beta-1.8.31.dmg) · [`latest.json`](https://loci-dl.kumi.im/loci/latest.json) · `script/run` |
| **iPhone & iPad** | Native SwiftUI + UIKit · iOS & iPadOS 26+ · `LociMobile` + `LociShare` extension _(pairs with a Mac)_ | Private **TestFlight** (`script/ios-release`) · USB install (`script/ios --phone`) |

**Build from source on macOS** (requires **Xcode 27** or later):

```sh
script/test    # build and run tests affected by local changes
script/run     # build and open output/Loci (Beta).app
```

<details>
<summary><b>Isolated data root, iPhone USB install &amp; binary delta updates</b></summary>

<br>

**Run against a separate data directory** (instead of `~/Loci-Beta`):

```sh
script/run --root /tmp/loci-sandbox
```

**Install on your own iPhone over USB** (works with a free personal Apple ID signed into Xcode):

```sh
script/ios --phone                     # build, sign, install on "iPhone", and launch
script/ios --phone --device <name>     # target a specific device from `xcrun devicectl list devices`
```

**Package a signed macOS `.dmg` & benchmark cold launch**:

```sh
LOCI_ARCHS="arm64 x86_64" script/release
script/measure-launch --app "output/Loci (Beta).app"
```

macOS builds distribute outside the Mac App Store so Loci can manage `yt-dlp`, `FFmpeg`, and `QuickJS` inside `~/Library/Application Support/Loci/`. Current beta builds are signed with the `Loci Signing` certificate (on first launch, approve under **System Settings › Privacy & Security › Open Anyway**). In-app updates download `bsdiff` binary patches (~14.5 MB) from `loci-dl.kumi.im` in the background, verify every patched file by SHA-256 and `codesign --verify --deep --strict`, and run a 30-second launch watchdog that rolls back automatically if a new build exits before its window appears. See [docs/releasing.md](docs/releasing.md).

</details>

<a id="highlights"></a>

## Highlights

- **One library for every medium**: Paste a link (`⌘V`) or drop a file to keep articles, PDF papers, videos, podcasts, and EPUB 2/3 or TXT books. Browse as a uniform `16:10` cover gallery (with generated site-seal paper covers when artwork is absent) or a sortable list, note *why you saved an item*, pause or resume multi-stage jobs from the floating `TaskDock`, and free local video or audio disk space to stream online while preserving transcripts, translations, chapters, key points, and highlights.
- **Highlights & thoughts that never touch source files**: Mark a sentence, an image, a spoken timestamp, or one whole-item thought at the top of the right-hand inspector. Every mark is appended to `notes/library/<id>.jsonl` outside the item folder and addressed by a unified `loci://library/<id>#...` locator — resilient to re-fetching, layout tidying, and font resizing.

### Reading — TextKit 2, PDFKit & WebKit

- **Native serif prose (`TextKit 2`)**: Web articles render in `New York` (Latin) and `Songti SC` (`宋体`, CJK) with explicit run assignment that eliminates full-width punctuation gaps — alongside offline **Mermaid** (`12.3.0`) diagrams matched to the page theme, **SwiftMath** formulas, pure-Swift **HighlightSwift** code blocks, horizontally scrollable tables, and inline `⌘F` search.
- **Four-mode bilingual translation & one-pass tidying**: Switch between *Original*, *Translation-first*, *Original-first*, and *Translation-only* (shared with video subtitles), with the secondary language set a step smaller and tighter like marginalia. Translating a web article surveys and tidies structural clutter (byline noise, stray navigation, flattened long-form lists) in the same pass without rewriting a single word of the author's prose. Highlights anchor to the original text and pinpoint exact sub-phrases selected inside translations.
- **Papers (`PDFKit`) & Books (`WebKit`)**: Read academic PDFs in `PDFKit` beside your highlights, and open EPUB 2/3 or TXT books (including `GB18030` chapter detection) in **Automatic** two-column spreads, centered 36-character **Single Page**, or continuous **Scroll** mode — with table of contents, footnote jump-back, and layout-independent reading positions (`BookSpot`) synced across devices.

### Watching & Listening — On-Device Metal Media

- **Managed media components & progressive pipeline**: `yt-dlp`, `FFmpeg`, and `QuickJS` live under `~/Library/Application Support/Loci/` (reusing system `yt-dlp` from Homebrew when available, untouched if you only read text). Items advance through `Fetch → Transcribe → Segment → Translate → Chapters`, becoming playable right after fetch while each completed stage lights up incrementally on the `StageRuler`.
- **Local `whisper.cpp` & `FluidAudio` speaker diarization**: Speech recognition runs 100% on your Mac with Metal-accelerated `whisper.cpp` across **7 on-device models** (`Tiny` through `Large v3`, defaulting to compressed `Large v3 Turbo`) with word-level timestamps. Podcasts separate speakers locally via `FluidAudio`, with automatic speaker naming and one-click inline renaming across the episode.
- **Two-column Episode Page, Key Points & persistent `PlayBar`**: Podcast episodes scroll cover, metadata, and chapters on the left independently of the speaker-grouped transcript on the right. Extract **Key Points** (`keypoints.json`) on demand — guided by *why you saved the item* — and toggle **Only Key Points** (`FoldOthers`) to fold or skip everything else. Videos support live bilingual `SubtitleStyle` presets, a draggable four-corner `VideoCorner`, and system Picture in Picture, while the bottom `PlayBar` card and `MPNowPlayingInfoCenter` follow playback across every page.

### Calm Intake & Bring-Your-Own Models

<table>
  <tr>
    <td width="50%" valign="top">
      <b>Calm Follows (<code>GET</code>-Only)</b><br><br>
      Follow YouTube channels, Xiaoyuzhou shows, Apple Podcasts, and RSS/Atom feeds. A lightweight background reader (<code>FollowLine</code>) checks once an hour over cookie-free, read-only <code>GET</code> requests with <code>304</code> caching and marks unseen episodes with a quiet ink dot. Nothing auto-downloads and nothing interrupts your screen — only episodes you explicitly pick enter your library.
    </td>
    <td width="50%" valign="top">
      <b>Built-In Browser &amp; BYO Model Services</b><br><br>
      Save login-walled articles, papers, and linked videos in one click from a multi-tab <code>WKWebView</code> browser with customizable start sites, <code>WebOverlay</code> link previews, and one-time local PBKDF2/AES import of Chromium sign-ins. Configure OpenAI, Anthropic, OpenRouter, DeepSeek, Kimi, Zhipu, Qwen, SiliconFlow, Volcengine, MiniMax, or custom endpoints for your <b>Tool Model</b> and <b>Translation Model</b> — with API keys stored as <code>0600</code> files in local <code>secrets/</code>, never inside <code>~/Loci</code>.
    </td>
  </tr>
</table>

<a id="sync"></a>

### Everywhere You Go — Zero-Account Noise E2EE

- **Public-key trust**: Pair Macs bidirectionally or link an iPhone or iPad as a client via a 4-digit Bonjour LAN code, VisionKit QR scan, or single-use `loci://pair/…` invite link. Trust comes solely from exchanged public keys stored on each device; removing a device revokes its handshake immediately.
- **Automatic route upgrade (`LAN → Tunnel → Relay`)**: Sessions run over **Noise** end-to-end encryption split into separate control and ranged-media (`RangedMedia`) connections so scrubbing large videos or PDFs never blocks UI interactions. Clients dial local Bonjour (`_loci._tcp`) first, upgrade seamlessly to **Tailscale or VPN direct addresses** (`100.x` / MagicDNS) across networks, and fall back within `1.5 s` to an encrypted `alma-relay` — or stay strictly off-relay in **Direct Only** mode.
- **Native iPhone & iPad app (`LociMobile` + `LociShare`)**: Borderless serif reading (`New York` and `Songti SC`, tap center for `ReaderChrome`, table of contents, progress scrubbing, and `Aa`), bidirectional highlights, background podcast playback with lock-screen controls, AirPlay, and the `ListenRing` progress ring, per-item offline downloads (`OfflineShelf`), instant switching across paired Macs in `CompanionHub`, and system-wide **Share to Loci** (`LociShare` queuing links offline and delivering in the background via `performExpiringActivity`).

<a id="storage"></a>

## Plain Files & Fluency Budget

Content lives as readable files in `~/Loci`. Fast state and full-text search live in `loci.sqlite` (SQLite WAL) and rebuild cleanly from disk if deleted.

```text
~/Loci/
├─ library/<slug>-<uuidv7>/
│  ├─ item.json               kind, title, author, source URL, language, duration, content hash, why saved
│  ├─ import.json             local vs. stream, quality, subtitle source, transcription & translation choices
│  ├─ content.md / .pdf       article Markdown or academic paper PDF
│  ├─ book.epub / .txt        original EPUB 2/3 archive or plain-text book
│  ├─ images/ · cover.*       extracted article figures and cover artwork
│  ├─ media.*                 local video or podcast audio (removable to stream online)
│  ├─ transcript.json         sentences, timestamps, speakers, word-level timings
│  ├─ translations/           aligned paragraph or sentence translations
│  ├─ outline.json            time-coded or structural chapters
│  └─ keypoints.json          on-demand key points with titles and rationale
├─ notes/library/<id>.jsonl   append-only highlights and thoughts, kept outside item folders
├─ follows.json               followed channels and podcast feeds
├─ settings.json              preferences and model providers (no API keys)
└─ loci.sqlite                rebuildable WAL mirror, FTS5 search index, reading positions & job queue
```

<details>
<summary><b>Unified <code>loci://</code> locators across prose, PDFs, books, and audio/video</b></summary>

<br>

Every highlight, citation, and reading position shares a single durable URI scheme:

```text
loci://library/<id>#t=204.1,207.8                             audio & video: start/end seconds
loci://library/<id>#quote=<text>&pre=<before>&post=<after>    articles: quote + surrounding context
loci://library/<id>#page=3&rect=…                             PDF papers: page number & bounding rect
loci://library/<id>#chapter=3&node=1.0.8&char=51&share=4231   books: DOM path, char offset & 1/10000 share
loci://library/<id>                                           whole-item thought
```

Article highlights match by quote and context rather than fragile character offsets, surviving layout tidying and re-fetches; book positions avoid page numbers so resizing text or windows keeps your exact sentence in view.

</details>

### Fluency Budget

| Metric | Target Budget |
| :--- | :--- |
| **Cold launch to interactive library** | `< 0.5 s` (verified via `script/measure-launch`) |
| **Long article & transcript scrolling** | `120 fps` sustained in foreground |
| **Cached item first frame** | `< 100 ms` |
| **Idle memory footprint** | `< 200 MB` |

<a id="architecture"></a>

## Architecture & Documentation

Loci is written in **Swift 6.2** (`warnings-as-errors`, `@Observable`, structured concurrency without ad-hoc locks or raw GCD). macOS builds directly from `Package.swift` with SwiftPM; iPhone and iPad use a thin `iOS/Loci.xcodeproj` wrapper for `LociMobile` and `LociShare`. Architectural boundaries and document accuracy are enforced as executable Swift Testing suites in `Tests/ArchitectureTests/`:

1. **UI speaks only `Host`**: `LociUI` and `LociMobileUI` cannot import `LociStore`, `LociMedia`, or `LociHost`. Local in-process calls and Noise-encrypted remote sessions run the exact same `Host` command and subscription protocol.
2. **One owner per exit**: Only `LociStore` touches disk on macOS (paired with `MachineFolder` on iOS); only `LociMedia` spawns external processes; only `LociMedia` and `LociRemote` use the network.
3. **UI-free core**: `LociModel`, `LociStore`, `LociMedia`, `LociRemote`, `LociClient`, `LociHost`, and `LociReaderKit` compile without SwiftUI, AppKit, or UIKit.

<details>
<summary><b>View all 13 Swift modules</b></summary>

<br>

| Module | Role |
| :--- | :--- |
| `LociModel` | Value types, `loci://` locators, `Host` command/subscription contracts, wire registry (`CryptoKit` only) |
| `LociStore` | Plain-file I/O, `FSEvents`, `GRDB` SQLite WAL + FTS5 index, `SecretFolder` (`0700`/`0600`), Chromium cookie decryption, `bspatch` delta updates |
| `LociMedia` | `yt-dlp` / `FFmpeg` / `QuickJS` orchestration, `defuddle` extraction, `FollowReader`, model provider streaming, Metal `whisper.cpp`, `FluidAudio` diarization |
| `LociRemote` | Noise E2EE handshake & transport, `alma-relay` protocol, Bonjour (`_loci._tcp`) LAN discovery, direct address advertising |
| `LociClient` | Cross-platform (`macOS` + `iOS`) `RemoteHost`, `PairedMacs`, `WireCodec`, offline cache & `FolderOffline` downloads |
| `LociHost` | `Host` implementation, media job pipeline, hourly `FollowLine`, `Gateway` for incoming devices, IOKit sleep assertions |
| `LociReaderKit` | Shared `macOS` + `iOS` playback (`Player`, `RangedMedia`), `BookReader` WebKit pager, `FormulaText`, `HighlightSwift` syntax coloring |
| `LociUI` | macOS 26 interface & warm obsidian / warm paper design system (`TextKit 2`, `PDFKit`, `AVKit`, `WebKit`, offline `Mermaid`, `SwiftMath`) |
| `LociMobileUI` | iOS & iPadOS 26 interface (`MobileRoot`, `PairingScreen`, borderless readers, `ListenPage`, `CompanionHub`, `ShareCard`) |
| `LociMobileGallery` | Headless snapshot harness rendering light and dark iOS scenes via `script/ios-snapshots` |
| `Loci` · `LociMobile` · `LociShare` | macOS app entry point, iPhone/iPad app entry point, and iOS system Share Extension |

</details>

### Read More

| Document | Contents |
| :--- | :--- |
| [docs/design.md](docs/design.md) | Product, visual palette, plain-file data layout, follows, and Noise remote design |
| [docs/features.md](docs/features.md) | Domain vocabulary (1:1 with Swift types) and numbered verification scenarios |
| [docs/architecture.md](docs/architecture.md) | Module dependency graph, approved third-party packages, and test layers |
| [docs/roadmap.md](docs/roadmap.md) | Shipped milestones and current 2.0 focus |
| [docs/releasing.md](docs/releasing.md) | Versioning, signing, Cloudflare R2 `bsdiff` delta updates, and TestFlight packaging |
| [CHANGELOG.md](CHANGELOG.md) | User-visible changes by release |
| [AGENTS.md](AGENTS.md) | Workflow, design principles, and engineering rules for working in this repository |

_(Versions `0.2` through `0.11` were an earlier Tauri application; that code remains archived at the `tauri` Git tag.)_

<a id="license"></a>

## License

Proprietary. Copyright (c) 2026 Umupa. All rights reserved — see [LICENSE](LICENSE) and [NOTICE](NOTICE).
