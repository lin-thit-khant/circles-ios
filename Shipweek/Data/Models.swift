import Foundation

struct Profile: Codable, Identifiable, Hashable {
    let id: UUID
    var displayName: String

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }
}

struct ShipCircle: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let maxMembers: Int

    enum CodingKeys: String, CodingKey {
        case id, name
        case maxMembers = "max_members"
    }
}

struct Membership: Codable, Hashable {
    let userId: UUID
    let circleId: UUID

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case circleId = "circle_id"
    }
}

struct Project: Codable, Identifiable, Hashable {
    let id: UUID
    let ownerId: UUID
    let name: String
    let platforms: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, platforms
        case ownerId = "owner_id"
    }
}

struct WeeklyUpdate: Codable, Identifiable, Hashable {
    let id: UUID
    let authorId: UUID
    let projectId: UUID
    /// Monday of the update's week, "yyyy-MM-dd", UTC.
    let weekStart: String
    let shipped: String
    let next: String?
    let ask: String
    let link: String?
    let status: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, shipped, next, ask, link, status
        case authorId = "author_id"
        case projectId = "project_id"
        case weekStart = "week_start"
        case createdAt = "created_at"
    }
}

struct ReviewAssignment: Codable, Identifiable, Hashable {
    let id: UUID
    let updateId: UUID
    let dueAt: Date
    let completedAt: Date?

    var isDone: Bool { completedAt != nil }

    enum CodingKeys: String, CodingKey {
        case id
        case updateId = "update_id"
        case dueAt = "due_at"
        case completedAt = "completed_at"
    }
}

struct Reply: Codable, Identifiable, Hashable {
    let id: UUID
    let updateId: UUID
    let authorId: UUID
    let body: String
    var helpful: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body, helpful
        case updateId = "update_id"
        case authorId = "author_id"
        case createdAt = "created_at"
    }
}

enum Platform: String, CaseIterable, Identifiable {
    case ios
    case android
    case flutter
    case reactNative = "react-native"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ios: "iOS"
        case .android: "Android"
        case .flutter: "Flutter"
        case .reactNative: "React Native"
        }
    }
}
