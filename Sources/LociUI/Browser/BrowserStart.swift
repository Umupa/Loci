import LociModel
import SwiftUI

/// A tab before any page: one field that takes an address or a search, sites to start from, and, until the
/// reader answers, the sign-ins of the browser they use.
struct BrowserStart: View {
  let session: BrowserSession
  @State private var text = ""
  @FocusState private var focused: Bool

  private var columns: [GridItem] {
    [GridItem(.adaptive(minimum: 84, maximum: Size.siteTile + 30), spacing: 12, alignment: .top)]
  }

  private var gridMaxWidth: CGFloat {
    let count = CGFloat(min(session.startSites.all.count + 1, 6))
    return count * (Size.siteTile + 30) + max(0, count - 1) * 12
  }

  var body: some View {
    VStack(spacing: 34) {
      HStack(spacing: Spacing.s) {
        Image(systemName: Symbols.search).font(.system(size: 15)).foregroundStyle(Palette.inkFaint)
        TextField(text: $text, prompt: Text(.loci("browser.prompt")).foregroundStyle(Palette.inkFaint)) {
          Text(.loci("browser.prompt"))
        }
        .textFieldStyle(.plain)
        .font(.system(size: 16))
        .focused($focused)
        .onSubmit {
          session.go(to: text)
          text = ""
        }
      }
      .padding(.horizontal, 20)
      .frame(maxWidth: Size.browserField.width)
      .frame(height: Size.browserField.height)
      .background(
        Capsule().fill(Palette.surface)
          .shadow(color: Color(nsColor: NSColor(rgb: 0x281905)).opacity(0.1), radius: 22, y: 14)
          .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
      )
      .overlay(
        Capsule(style: .circular)
          .strokeBorder(focused ? Palette.accentLine : Palette.lineStrong, lineWidth: focused ? 1 : Size.hairline)
      )
      .padding(.horizontal, Spacing.l)
      LazyVGrid(columns: columns, alignment: .center, spacing: 22) {
        ForEach(session.startSites.all, id: \.address) { site in
          StartSiteTile(site: site, sites: session.startSites) { session.go(to: site.address.absoluteString) }
            .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
        AddStartSite(sites: session.startSites)
      }
      .frame(maxWidth: gridMaxWidth)
      .padding(.horizontal, Spacing.l)
      if let browser = session.signInOffer {
        SignInOffer(browser: browser) {
          Task { await session.acceptSignIns(from: browser) }
        } decline: {
          Task { await session.declineSignIns() }
        }
        .transition(.opacity)
      }
    }
    .padding(.bottom, 80)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(Motion.quick, value: session.signInOffer)
    .animation(Motion.quick, value: session.startSites.all)
    .onChange(of: session.addressFocus, initial: true) { focused = true }
  }
}

/// One line offering the sign-ins of the browser the reader uses, with a way to say no.
private struct SignInOffer: View {
  let browser: SignInBrowser
  let accept: () -> Void
  let decline: () -> Void

  var body: some View {
    HStack(spacing: Spacing.xxs) {
      Button(action: accept) {
        HStack(spacing: 6) {
          Image(systemName: Symbols.signIn).font(.system(size: 12, weight: .medium))
          Text(.loci("browser.useSignIns \(browser.name)"))
        }
        .font(Typography.button)
        .foregroundStyle(Palette.accentInk)
        .padding(.leading, 14)
        .padding(.trailing, Spacing.xxs)
        .frame(height: Size.primaryHeight)
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      IconButton(symbol: Symbols.cancel, title: .loci("browser.declineSignIns"), size: 24, symbolSize: 10) {
        decline()
      }
      .padding(.trailing, 4)
    }
    .background(Capsule().fill(Palette.surface))
    .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
  }
}
