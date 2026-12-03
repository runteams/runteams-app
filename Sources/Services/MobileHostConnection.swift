import Foundation

struct MobileHostConnection: Codable, Equatable, Sendable, Identifiable {
    var organizationId: String? = nil
    var accessEpoch: String? = nil
    let hostId: String
    let snapshotVersion: Int64?
    let generatedAt: Date?
    let lastSeenAt: Date?

    var id: String { hostId }
}
