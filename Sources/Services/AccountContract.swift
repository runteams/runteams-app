import Foundation

struct AccountIdentity: Equatable, Sendable {
    let id: String
    let email: String
    let name: String
    let plan: String
}

protocol AccountAuthenticating: Sendable {
    func restoreSession() async throws -> AccountIdentity?
    func requestOTP(email: String) async throws -> String
    func verifyOTP(email: String, code: String) async throws -> AccountIdentity
    func validAccessToken() async throws -> String
    func logout() async
}
