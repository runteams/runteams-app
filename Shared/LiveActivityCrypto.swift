import CryptoKit
import Foundation
import OSLog
import Security

private struct LiveActivityItemPayload: Decodable {
    let kind: String?
    let title: String?
    let pipeline: String?
    let stage: String?
    let position: String?
    let count: Int?
}

enum LiveActivityKeyStore {
    private static let service = "ai.runteams.mobile.liveactivity-keys"
    // App and extension use one explicitly entitled shared group.
    private static var sharedAccessGroup: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "RunTeamsLiveActivityKeychainGroup") as? String,
              !group.isEmpty, !group.contains("$(") else { return nil }
        return group
    }
    private static let logger = Logger(
        subsystem: "ai.runteams.mobile", category: "LiveActivityKeyStore"
    )

    static func save(_ key: Data, hostId: String) throws {
        guard key.count == 32, let sharedAccessGroup else { throw CocoaError(.coderInvalidValue) }
        try save(key, hostId: hostId, accessGroup: sharedAccessGroup)
        guard read(hostId: hostId, accessGroup: sharedAccessGroup) == key else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    private static func save(_ key: Data, hostId: String, accessGroup: String) throws {
        let query = baseQuery(hostId: hostId, accessGroup: accessGroup)
        let values: [String: Any] = [
            kSecValueData as String: key,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var item = query
            values.forEach { item[$0.key] = $0.value }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw statusError(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw statusError(updateStatus)
        }
    }

    static func read(hostId: String) -> Data? {
        guard let sharedAccessGroup else { return nil }
        return read(hostId: hostId, accessGroup: sharedAccessGroup)
    }

    private static func read(hostId: String, accessGroup: String) -> Data? {
        var query = baseQuery(hostId: hostId, accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status == errSecSuccess, let data = value as? Data, data.count == 32 else {
            if status != errSecItemNotFound {
                logger.error("Shared Live Activity key read failed: \(status, privacy: .public)")
            }
            return nil
        }
        return data
    }

    static func clearAll() {
        guard let sharedAccessGroup else { return }
        var query = baseQuery(hostId: nil, accessGroup: sharedAccessGroup)
        query.removeValue(forKey: kSecAttrAccount as String)
        SecItemDelete(query as CFDictionary)
    }

    private static func baseQuery(hostId: String?, accessGroup: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let hostId { query[kSecAttrAccount as String] = hostId }
        query[kSecAttrAccessGroup as String] = accessGroup
        return query
    }

    private static func statusError(_ status: OSStatus) -> NSError {
        logger.error("Shared Live Activity key write failed: \(status, privacy: .public)")
        return NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}

enum LiveActivityCrypto {
    static func decrypt(
        _ item: RunTeamsActivitySealedItem,
        hostId: String
    ) -> RunTeamsActivityDisplayItem? {
        guard let keyData = LiveActivityKeyStore.read(hostId: hostId) else { return nil }
        return decrypt(item, hostId: hostId, keyData: keyData)
    }

    static func decrypt(
        _ item: RunTeamsActivitySealedItem,
        hostId: String,
        keyData: Data
    ) -> RunTeamsActivityDisplayItem? {
        guard keyData.count == 32,
              let nonceData = decodeBase64URL(item.nonce), nonceData.count == 12,
              let sealed = decodeBase64URL(item.ciphertext), sealed.count > 16 else { return nil }
        do {
            let box = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: nonceData),
                ciphertext: sealed.dropLast(16),
                tag: sealed.suffix(16)
            )
            let aad = Data(
                "runteams-live-item-v1|\(hostId)|\(item.ref)|\(item.snapshotVersion)".utf8
            )
            let plaintext = try AES.GCM.open(
                box, using: SymmetricKey(data: keyData), authenticating: aad
            )
            let payload = try JSONDecoder().decode(LiveActivityItemPayload.self, from: plaintext)
            if payload.kind == "terminal" {
                return RunTeamsActivityDisplayItem(
                    id: item.ref,
                    title: "",
                    pipeline: "",
                    stage: "",
                    status: item.status,
                    kind: "terminal"
                )
            }
            if payload.kind == "position" {
                guard let pipeline = payload.pipeline, let position = payload.position else {
                    return nil
                }
                return RunTeamsActivityDisplayItem(
                    id: item.ref,
                    title: position,
                    pipeline: pipeline,
                    stage: position,
                    status: item.status,
                    kind: "position",
                    count: payload.count ?? 1
                )
            }
            guard let title = payload.title,
                  let pipeline = payload.pipeline,
                  let stage = payload.stage else { return nil }
            return RunTeamsActivityDisplayItem(
                id: item.ref,
                title: title,
                pipeline: pipeline,
                stage: stage,
                status: item.status
            )
        } catch {
            return nil
        }
    }

    private static func decodeBase64URL(_ value: String) -> Data? {
        var normalized = value.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        normalized += String(repeating: "=", count: (4 - normalized.count % 4) % 4)
        return Data(base64Encoded: normalized)
    }
}
