import Foundation
import CryptoKit

enum MobileDeployment {
    static var pushEnvironment: String {
        value("RunTeamsPushEnvironment")
    }

    static func value(_ key: String) -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.contains("$(") ? "" : raw
    }
    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static func validateURL(_ url: URL) throws {
        guard url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { throw RunTeamsServiceError.invalidServerURL }
        #if DEBUG
        if url.scheme == "http", ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host!.lowercased()) { return }
        #endif
        guard url.scheme == "https" else { throw RunTeamsServiceError.insecureServerURL }
    }
}
