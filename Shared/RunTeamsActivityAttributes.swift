import ActivityKit
import Foundation

struct RunTeamsActivityDisplayItem: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var pipeline: String
    var stage: String
    var status: String
    var kind: String
    var count: Int

    private enum CodingKeys: String, CodingKey {
        case id, title, pipeline, stage, status, kind, count
    }

    init(
        id: String,
        title: String,
        pipeline: String,
        stage: String,
        status: String,
        kind: String = "task",
        count: Int = 1
    ) {
        self.id = id
        self.title = title
        self.pipeline = pipeline
        self.stage = stage
        self.status = status
        self.kind = kind
        self.count = max(1, count)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        pipeline = try values.decode(String.self, forKey: .pipeline)
        stage = try values.decode(String.self, forKey: .stage)
        status = try values.decode(String.self, forKey: .status)
        kind = try values.decodeIfPresent(String.self, forKey: .kind) ?? "task"
        count = max(1, try values.decodeIfPresent(Int.self, forKey: .count) ?? 1)
    }
}

struct RunTeamsActivitySealedItem: Codable, Hashable, Identifiable {
    var ref: String
    var status: String
    var snapshotVersion: Int64
    var nonce: String
    var ciphertext: String

    var id: String { ref }
}

struct RunTeamsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var status: String
        var updatedAt: Int
        var snapshotVersion: Int64
        var activeCount: Int = 0
        var completedCount: Int = 0
        var overflowCount: Int = 0
        var items: [RunTeamsActivitySealedItem] = []
        var localItems: [RunTeamsActivityDisplayItem]? = nil

        private enum CodingKeys: String, CodingKey {
            case status, updatedAt, snapshotVersion, activeCount, completedCount
            case overflowCount, items, localItems
        }

        init(
            status: String,
            updatedAt: Int,
            snapshotVersion: Int64,
            activeCount: Int = 0,
            completedCount: Int = 0,
            overflowCount: Int = 0,
            items: [RunTeamsActivitySealedItem] = [],
            localItems: [RunTeamsActivityDisplayItem]? = nil
        ) {
            self.status = status
            self.updatedAt = updatedAt
            self.snapshotVersion = snapshotVersion
            self.activeCount = activeCount
            self.completedCount = completedCount
            self.overflowCount = overflowCount
            self.items = items
            self.localItems = localItems
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            status = try values.decode(String.self, forKey: .status)
            updatedAt = try values.decode(Int.self, forKey: .updatedAt)
            snapshotVersion = try values.decode(Int64.self, forKey: .snapshotVersion)
            activeCount = try values.decodeIfPresent(Int.self, forKey: .activeCount) ?? 0
            completedCount = try values.decodeIfPresent(Int.self, forKey: .completedCount) ?? 0
            overflowCount = try values.decodeIfPresent(Int.self, forKey: .overflowCount) ?? 0
            items = try values.decodeIfPresent([RunTeamsActivitySealedItem].self, forKey: .items) ?? []
            localItems = try values.decodeIfPresent(
                [RunTeamsActivityDisplayItem].self, forKey: .localItems
            )
        }

        var totalCount: Int { max(activeCount + completedCount, (localItems ?? []).count + overflowCount) }

        var label: String {
            if status == "attention" { return MobileLocalization.live("live.status.l023", "需要处理") }
            if activeCount > 0 { return MobileLocalization.live("live.status.l024", "%lld 项进行中", activeCount) }
            if completedCount > 0 { return MobileLocalization.live("live.status.l025", "%lld 项已完成", completedCount) }
            return statusLabel(status)
        }

        var systemImage: String {
            switch status {
            case "paused": return "pause.circle.fill"
            case "attention": return "exclamationmark.triangle.fill"
            case "completed", "succeeded": return "checkmark.circle.fill"
            case "failed", "cancelled": return "xmark.circle.fill"
            default: return "bolt.horizontal.circle.fill"
            }
        }

        func displayItems(hostId: String) -> [RunTeamsActivityDisplayItem] {
            if let localItems { return localItems }
            return items.compactMap { item in
                LiveActivityCrypto.decrypt(item, hostId: hostId)
            }
        }
    }

    var hostId: String
    var targetRef: String
    var startedAt: Int

    var deepLink: URL? {
        var components = URLComponents()
        components.scheme = "runteams"
        components.host = "activity"
        components.queryItems = [
            URLQueryItem(name: "host_id", value: hostId),
            URLQueryItem(name: "target_ref", value: targetRef),
        ]
        return components.url
    }
}

func statusLabel(_ status: String) -> String {
    switch status {
    case "queued": return MobileLocalization.live("live.status.l026", "准备运行")
    case "running": return MobileLocalization.live("live.status.l028", "运行中")
    case "pausing": return MobileLocalization.live("live.status.l029", "正在暂停")
    case "paused": return MobileLocalization.live("live.status.l030", "已暂停")
    case "cancelling": return MobileLocalization.live("live.status.l031", "正在终止")
    case "attention": return MobileLocalization.live("live.status.l032", "需要处理")
    case "completed", "succeeded": return MobileLocalization.live("live.status.l033", "已完成")
    case "failed": return MobileLocalization.live("live.status.l034", "运行失败")
    case "cancelled": return MobileLocalization.live("live.status.l035", "已终止")
    default: return MobileLocalization.live("live.status.l036", "状态更新")
    }
}
