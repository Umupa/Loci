import SwiftUI

/// One site on the start page: its mark on a tile and its name. A click opens it; the menu names or removes it;
/// dragging it onto another site moves it there, and a link dropped on it joins the start page in its place.
struct StartSiteTile: View {
  let site: StartSite
  let sites: StartSites
  let open: () -> Void
  @State private var naming = false
  @State private var name = ""
  @State private var targeted = false

  var body: some View {
    Button(action: open) {
      VStack(spacing: Spacing.xs) {
        StartTileFace(lit: targeted) { StartSiteMark(site: site) }
        StartSiteName(site: site)
          .font(.system(size: 12))
          .foregroundStyle(Palette.inkMuted)
          .lineLimit(1)
          .truncationMode(.tail)
          .frame(width: Size.siteTile + 30)
      }
    }
    .buttonStyle(PressStyle())
    .draggable(site.address)
    .dropDestination(for: URL.self) { urls, _ in
      for url in urls { sites.place(url, at: site.address) }
      return !urls.isEmpty
    } isTargeted: {
      targeted = $0
    }
    .contextMenu {
      Button {
        name = site.name ?? ""
        naming = true
      } label: {
        Text(.loci("browser.site.rename"))
      }
      Button(role: .destructive) {
        withAnimation(Motion.quick) { sites.remove(site.address) }
      } label: {
        Text(.loci("browser.site.remove"))
      }
    }
    .popover(isPresented: $naming, arrowEdge: .bottom) {
      StartSiteField(text: $name, prompt: .loci("browser.site.namePrompt")) {
        sites.rename(site.address, to: name)
        naming = false
      }
    }
  }
}

/// The last place on the start page: a quiet plus that takes an address, or a link dropped on it.
struct AddStartSite: View {
  let sites: StartSites
  @State private var adding = false
  @State private var text = ""
  @State private var targeted = false
  @State private var hovering = false

  var body: some View {
    Button {
      text = ""
      adding = true
    } label: {
      StartTileFace(lit: targeted, quiet: true) {
        Image(systemName: Symbols.add)
          .font(.system(size: 18, weight: .regular))
          .foregroundStyle(hovering || targeted ? Palette.ink : Palette.inkFaint)
      }
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(.loci("browser.site.add")))
    .accessibilityLabel(Text(.loci("browser.site.add")))
    .dropDestination(for: URL.self) { urls, _ in
      withAnimation(Motion.quick) { for url in urls { sites.add(url) } }
      return !urls.isEmpty
    } isTargeted: {
      targeted = $0
    }
    .popover(isPresented: $adding, arrowEdge: .bottom) {
      StartSiteField(text: $text, prompt: .loci("browser.site.addressPrompt")) {
        guard let url = BrowserSession.address(of: text) else { return }
        withAnimation(Motion.quick) { sites.add(url) }
        adding = false
      }
    }
  }
}

/// The rounded tile a start page site sits on; lit while something is dragged over it.
private struct StartTileFace<Mark: View>: View {
  var lit = false
  var quiet = false
  @ViewBuilder let mark: () -> Mark

  var body: some View {
    let tile = RoundedRectangle(cornerRadius: 15, style: .continuous)
    mark()
      .frame(width: Size.siteTile, height: Size.siteTile)
      .background(quiet && !lit ? Color.clear : Palette.surface, in: tile)
      .overlay(
        tile.strokeBorder(
          lit ? Palette.accent : Palette.lineStrong,
          style: StrokeStyle(lineWidth: lit ? 1.5 : Size.hairline, dash: quiet && !lit ? [3, 3] : []))
      )
      .animation(Motion.quick, value: lit)
  }
}

/// One line taking a name or an address, committed with Return.
private struct StartSiteField: View {
  @Binding var text: String
  let prompt: LocalizedStringResource
  let commit: () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    TextField(text: $text, prompt: Text(prompt).foregroundStyle(Palette.inkFaint)) { Text(prompt) }
      .textFieldStyle(.plain)
      .font(.system(size: 13))
      .focused($focused)
      .onSubmit(commit)
      .frame(width: 240)
      .padding(.horizontal, 14)
      .padding(.vertical, 10)
      .onAppear { focused = true }
  }
}

/// A site's own mark: the symbol of a site Loci knows, otherwise the first letter of its name.
private struct StartSiteMark: View {
  let site: StartSite

  var body: some View {
    if let known = KnownSite(site.address) {
      Image(systemName: known.symbol)
        .font(.system(size: 24, weight: .medium))
        .foregroundStyle(known.ink)
        .accessibilityHidden(true)
    } else {
      Text(verbatim: StartSiteName.plain(site).prefix(1).uppercased())
        .font(.system(size: 24, weight: .semibold, design: .serif))
        .foregroundStyle(Palette.inkMuted)
        .accessibilityHidden(true)
    }
  }
}

/// The name the reader gave a site, else the name of a site Loci knows, else its host.
private struct StartSiteName: View {
  let site: StartSite

  var body: some View {
    if let name = site.name {
      Text(verbatim: name)
    } else if let known = KnownSite(site.address) {
      Text(known.name)
    } else {
      Text(verbatim: Self.plain(site))
    }
  }

  static func plain(_ site: StartSite) -> String {
    site.name ?? (site.address.host() ?? site.address.absoluteString).replacing(/^www\./, with: "")
  }
}

/// A site whose mark and name Loci draws itself.
private struct KnownSite {
  let name: LocalizedStringResource
  let symbol: String
  var ink = Palette.inkMuted

  init?(_ url: URL) {
    switch url.host()?.lowercased().replacing(/^www\./, with: "") {
    case "youtube.com":
      self.init(.loci("site.youtube"), "play.rectangle.fill", Color(dark: 0xFF7973, light: 0xCA211F))
    case "bilibili.com":
      self.init(.loci("site.bilibili"), "tv", Color(dark: 0x7DCAEB, light: 0x16749F))
    case "xiaoyuzhoufm.com":
      self.init(.loci("site.xiaoyuzhou"), "circle.circle")
    case "arxiv.org":
      self.init(.loci("site.arxiv"), "text.book.closed", Color(dark: 0xE49283, light: 0xA83C2F))
    default:
      return nil
    }
  }

  private init(_ name: LocalizedStringResource, _ symbol: String, _ ink: Color = Palette.inkMuted) {
    self.name = name
    self.symbol = symbol
    self.ink = ink
  }
}
