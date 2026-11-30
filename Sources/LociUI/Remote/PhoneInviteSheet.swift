import LociModel
import SwiftUI

/// This Mac's invite as a code for an iPhone to scan. A fresh code takes its place when it expires, and the
/// sheet closes once a new phone is in the roster.
struct PhoneInviteSheet: View {
  @Environment(\.standIns) private var standIns
  let machines: any Machines
  let go: (RemoteSheetState?) -> Void
  @State private var invite: Invite?
  @State private var issued = Date.now

  var body: some View {
    Group {
      SheetTitle(text: Text(.loci("remote.addPhoneTitle")))
      InviteCode(link: invite?.link)
        .frame(maxWidth: .infinity)
      HStack(spacing: 10) {
        TimelineView(.periodic(from: .now, by: standIns == nil ? 1 : 3600)) { context in
          TimeLeftRing(left: invite?.left(at: context.date, issued: issued) ?? 1)
        }
        Spacer(minLength: 0)
        Button {
          go(nil)
        } label: {
          Text(.loci("remote.done"))
        }
        .buttonStyle(AmberButtonStyle())
      }
    }
    .remoteSheet(close: { go(nil) })
    .task {
      do throws(PairingFailure) {
        try await renewInvites(from: machines) { next in
          invite = next
          issued = .now
        }
      } catch {
        go(.ended(error))
      }
    }
    .task {
      var known: Set<PhoneID>?
      for await roster in machines.roster() {
        let phones = Set(roster.phones.map(\.id))
        if let known, !phones.isSubset(of: known) { return go(nil) }
        known = phones
      }
    }
  }
}

/// The link drawn as a QR code: dark modules on a light tile in both appearances, so a camera reads it.
private struct InviteCode: View {
  let link: String?

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: Radius.group, style: .continuous).fill(Self.paper)
      if let image = link.flatMap(QRCode.image(of:)) {
        Image(decorative: image, scale: 1)
          .interpolation(.none)
          .resizable()
          .padding(Spacing.s)
          .accessibilityLabel(Text(.loci("remote.inviteCode")))
      } else {
        Spinner()
      }
    }
    .frame(width: Self.side, height: Self.side)
    .overlay {
      RoundedRectangle(cornerRadius: Radius.group, style: .continuous).strokeBorder(
        Palette.lineStrong, lineWidth: Size.hairline)
    }
  }

  static let side: CGFloat = 212
  static let paper = Color(nsColor: NSColor(rgb: 0xFFFDF8))
}
