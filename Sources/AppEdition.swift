import SwiftUI

enum AppEdition {
    static func accountAuth() -> (any AccountAuthenticating)? { nil }

    static func accountService(_ account: AccountIdentity, auth: (any AccountAuthenticating)?) -> any RunTeamsServing {
        SignedOutRunTeamsService()
    }

    static func loginView() -> some View { EmptyView() }
}
