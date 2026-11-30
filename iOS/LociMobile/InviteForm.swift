import LociClient
import LociModel
import SwiftUI

/// Pairs with the Mac whose invite link is pasted here.
struct InviteForm: View {
  let paired: PairedMacs
  @State private var link = ""
  @State private var failure: LocalizedStringResource?
  @State private var isConnecting = false

  var body: some View {
    VStack(spacing: 16) {
      TextField("remote.invitePlaceholder", text: $link)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textFieldStyle(.roundedBorder)
        .onSubmit(connect)
      if let failure {
        Text(failure).foregroundStyle(.secondary)
      }
      Button(action: connect) {
        if isConnecting { ProgressView() } else { Text("remote.connect") }
      }
      .buttonStyle(.borderedProminent)
      .disabled(link.isEmpty || isConnecting)
    }
    .padding(24)
    .frame(maxHeight: .infinity)
  }

  private func connect() {
    guard let invite = Invite(pasted: link) else {
      failure = "remote.inviteInvalid"
      return
    }
    failure = nil
    isConnecting = true
    Task {
      do throws(PairingFailure) {
        _ = try await paired.accept(invite)
      } catch {
        failure = Self.message(for: error)
      }
      isConnecting = false
    }
  }

  static func message(for failure: PairingFailure) -> LocalizedStringResource {
    switch failure {
    case .expired: "remote.inviteExpired"
    case .used: "remote.inviteUsed"
    case .selfInvite: "remote.inviteSelf"
    case .declined: "remote.declined"
    case .unreachable: "remote.unreachable"
    case .cancelled: "remote.cancelled"
    }
  }
}
