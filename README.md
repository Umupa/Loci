<img src="script/resources/Loci.png" width="96" height="96" alt="Loci app icon">

# Loci

A native media and reading library for macOS 26+ and iOS 26+, built in Swift.

Loci keeps your articles, papers, videos, podcasts, and books in one calm place—with on-device transcription, bilingual translation, highlights, channel following, a built-in browser, and end-to-end encrypted access from your other Macs, iPhone, and iPad.

## What it does

**One library for everything you read, watch, and listen to.** Paste a link or drop a file to save articles, PDF papers, videos, podcasts, and EPUB/TXT books. Browse as a gallery or list, note why you saved an item, pause or resume downloads, stream online or free local disk space while keeping transcripts and notes.

**Articles and papers.** Read web articles in a TextKit 2 serif reader and papers in PDFKit, with four-mode bilingual translation (original, original-first, translation-first, translation-only), layout tidying, offline Mermaid diagrams, SwiftMath formulas, scrollable tables, and cover lookup. Keep highlights and thoughts right beside the text.

**Videos and podcasts.** Managed `yt-dlp`, `FFmpeg`, and `QuickJS` fetch media when needed. On-device Whisper transcription (7 model sizes) and FluidAudio speaker diarization run locally on your Mac, with smart sentence segmentation, chapters, key points and focus-folding, customizable subtitles, Picture in Picture, and a native podcast player with a sidebar playback bar and floating controls.

**Books.** Read EPUB 2/3 and TXT books in WebKit with automatic two-column paging, single-page, or continuous scroll modes, table of contents, progress scrubbing, and synced reading position across devices.

**Follows.** Follow YouTube channels, Xiaoyuzhou shows, Apple Podcasts, and RSS/Atom feeds. A lightweight background checker fetches new episodes hourly over read-only GET requests so you can pick what enters your library.

**Built-in browser.** Multi-tab WebKit browser with customizable start sites, Chromium sign-in import, and one-click saving to the library for pages behind a login.

**Model services.** Configure your own providers and API keys for tool models (chapters, key points, tidying, speaker naming) and translation models, with custom prompts and local translation caching.

**Your other Macs, iPhone, and iPad.** Pair devices over your local network with a 4-digit code, QR code, or invite link. Sessions are end-to-end encrypted with Noise, connecting directly over LAN or tunnels such as Tailscale and falling back to an encrypted relay. On iPhone and iPad, read your library, listen to podcasts in the background, highlight passages, download items for offline reading, switch between paired Macs, and send links via Share to Loci.

## Build

Requires Xcode 27 or later.

```sh
script/test    # build and test targets affected by local changes
script/run     # build and open Loci (Beta)
```

`script/run --root <folder>` runs against a separate data folder instead of `~/Loci-Beta`.

## Read more

- What is being built, and in what order: [docs/roadmap.md](docs/roadmap.md)
- Product, visual, data, and remote design: [docs/design.md](docs/design.md)
- Feature vocabulary and scenarios: [docs/features.md](docs/features.md)
- Module boundaries and architecture: [docs/architecture.md](docs/architecture.md)
- Workflow and rules for working in this repository: [AGENTS.md](AGENTS.md)

Versions 0.2 to 0.11 were a Tauri app. Its code is kept at the `tauri` tag.

## License

Proprietary. All rights reserved; see [LICENSE](LICENSE) and [NOTICE](NOTICE).
