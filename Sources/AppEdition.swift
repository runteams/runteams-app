import SwiftUI

enum AppEdition {
    static let requiresAccount = false

    static func accountAuth() -> (any AccountAuthenticating)? { nil }

    static func accountService(_ account: AccountIdentity, auth: (any AccountAuthenticating)?) -> any RunTeamsServing {
        SignedOutRunTeamsService()
    }

    static func entryView() -> some View { PairingView() }
}

private struct PairingView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                RTEmptyArtwork(illustration: .desktop, width: 224)
                    .padding(.bottom, 26)
                Text("连接电脑")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(RTTheme.ink)
                    .padding(.bottom, 16)
                ComputerLinkForm(standalone: true)
            }
            .frame(maxWidth: 420)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RTTheme.page)
    }
}
