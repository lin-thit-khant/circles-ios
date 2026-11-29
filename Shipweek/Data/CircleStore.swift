import Foundation
import Observation
import Supabase

/// Everything the app shows comes through here. Writes go through the
/// database functions, which enforce the Circle rules.
@MainActor
@Observable
final class CircleStore {
    enum Phase: Equatable {
        case loading
        case signedOut
        case needsCircle
        case ready
    }

    private(set) var phase: Phase = .loading
    private(set) var userId: UUID?
    private(set) var circle: ShipCircle?
    private(set) var members: [Profile] = []
    private(set) var projects: [Project] = []
    private(set) var updates: [WeeklyUpdate] = []
    private(set) var assignments: [ReviewAssignment] = []
    private(set) var replies: [Reply] = []
    private(set) var blockedIds: Set<UUID> = []
    var errorMessage: String?
    /// A short confirmation to show once, like after a report.
    var notice: String?

    private let client = Backend.client
    private var checkedPush = false

    // MARK: Derived state

    var currentWeek: String { Rules.weekStart() }

    var myProject: Project? { projects.first { $0.ownerId == userId } }

    var myUpdateThisWeek: WeeklyUpdate? {
        updates.first { $0.authorId == userId && $0.weekStart == currentWeek }
    }

    var myHistory: [WeeklyUpdate] {
        updates
            .filter { $0.authorId == userId && $0.weekStart != currentWeek }
            .sorted { $0.weekStart > $1.weekStart }
    }

    var thisWeeksUpdates: [WeeklyUpdate] {
        updates.filter { $0.weekStart == currentWeek }
    }

    var myAssignmentsThisWeek: [ReviewAssignment] {
        let ids = Set(thisWeeksUpdates.map(\.id))
        return assignments.filter { ids.contains($0.updateId) }
    }

    /// Someone else's update is visible to you this week.
    var othersPostedThisWeek: Bool { thisWeeksUpdates.contains { $0.authorId != userId } }

    var openReviews: Int { myAssignmentsThisWeek.filter { !$0.isDone }.count }

    /// The reply lock, mirrored from the database for the UI.
    var repliesUnlocked: Bool { myUpdateThisWeek != nil && openReviews == 0 }

    func name(of userId: UUID) -> String {
        let name = members.first { $0.id == userId }?.displayName ?? ""
        return name.isEmpty ? "Member" : name
    }

    func project(of userId: UUID) -> Project? { projects.first { $0.ownerId == userId } }

    func update(_ id: UUID) -> WeeklyUpdate? { updates.first { $0.id == id } }

    func replies(on updateId: UUID) -> [Reply] {
        replies.filter { $0.updateId == updateId }.sorted { $0.createdAt < $1.createdAt }
    }

    func myReply(on updateId: UUID) -> Reply? {
        replies.first { $0.updateId == updateId && $0.authorId == userId }
    }

    // MARK: Session

    func start() async {
        let launchedKey = "hasLaunchedBefore"
        if !UserDefaults.standard.bool(forKey: launchedKey) {
            try? await client.auth.signOut(scope: .local)
            UserDefaults.standard.set(true, forKey: launchedKey)
        }
        for await (_, session) in client.auth.authStateChanges {
            userId = session?.user.id
            if session == nil {
                reset()
                phase = .signedOut
            } else {
                await refresh()
            }
        }
    }

    func sendCode(to email: String) async -> Bool {
        await run { try await self.client.auth.signInWithOTP(email: email, shouldCreateUser: true) }
    }

    func verify(email: String, code: String) async -> Bool {
        do {
            _ = try await client.auth.verifyOTP(email: email, token: code, type: .email)
            return true
        } catch let error as AuthError where error.errorCode == .otpExpired {
            errorMessage = "That code didn't work. Check it or send a new one."
            return false
        } catch {
            errorMessage = Self.friendly(error)
            return false
        }
    }

    func signOut() async {
        if let token = Push.shared.deviceToken {
            _ = try? await client.rpc("unregister_device", params: ["p_token": token]).execute()
        }
        _ = await run { try await self.client.auth.signOut() }
    }

    /// Saves this device's push token. Failures are quiet: pushes are a bonus.
    func registerDevice(token: String, environment: String) async {
        _ = try? await client.rpc("register_device", params: ["p_token": token, "p_environment": environment]).execute()
    }

    private func reset() {
        checkedPush = false
        circle = nil
        members = []
        projects = []
        updates = []
        assignments = []
        replies = []
        blockedIds = []
    }

    // MARK: Loading

    func refresh() async {
        guard let userId else { return }
        do {
            let memberships: [Membership] = try await client.from("circle_members")
                .select().eq("user_id", value: userId).execute().value
            guard let membership = memberships.first else {
                reset()
                phase = .needsCircle
                return
            }
            let circleId = membership.circleId
            let client = self.client

            async let circles: [ShipCircle] = client.from("circles").select()
                .eq("id", value: circleId).execute().value
            async let circleMembers: [Membership] = client.from("circle_members").select()
                .eq("circle_id", value: circleId).execute().value
            async let projects: [Project] = client.from("projects").select()
                .eq("circle_id", value: circleId).execute().value
            async let updates: [WeeklyUpdate] = client.from("updates").select()
                .eq("circle_id", value: circleId).order("created_at").execute().value
            async let assignments: [ReviewAssignment] = client.from("review_assignments").select()
                .eq("reviewer_id", value: userId).execute().value
            async let replies: [Reply] = client.from("replies").select().execute().value
            async let blocks: [BlockRow] = client.from("blocks").select("blocked_id").execute().value

            let memberIds = try await circleMembers.map(\.userId)
            let profiles: [Profile] = try await client.from("profiles").select()
                .in("id", values: memberIds).execute().value

            circle = try await circles.first
            members = profiles
            self.projects = try await projects
            self.updates = try await updates
            self.assignments = try await assignments
            self.replies = try await replies
            blockedIds = try await Set(blocks.map(\.blockedId))
            phase = .ready
            if !checkedPush {
                checkedPush = true
                await Push.shared.registerIfAllowed()
            }
        } catch {
            errorMessage = error.localizedDescription
            if phase == .loading { phase = .ready }
        }
    }

    // MARK: Actions

    func join(inviteCode: String, projectName: String, platforms: Set<Platform>, displayName: String) async -> Bool {
        let ok = await run {
            try await self.client.rpc("update_profile", params: ["p_display_name": displayName]).execute()
            try await self.client.rpc("join_circle", params: JoinParams(
                p_invite_code: inviteCode,
                p_project_name: projectName,
                p_platforms: platforms.map(\.rawValue).sorted()
            )).execute()
        }
        if ok {
            await refresh()
            await Push.shared.requestPermission()  // ask right after joining, not at first launch
        }
        return ok
    }

    func postUpdate(shipped: String, next: String, ask: String, link: String) async -> Bool {
        let ok = await run {
            try await self.client.rpc("post_update", params: PostParams(
                p_shipped: shipped, p_ask: ask,
                p_next: next.isEmpty ? nil : next,
                p_link: link.isEmpty ? nil : link
            )).execute()
        }
        if ok { await refresh() }
        return ok
    }

    func reply(to updateId: UUID, body: String) async -> Bool {
        let ok = await run {
            try await self.client.rpc("submit_reply", params: ReplyParams(p_update_id: updateId, p_body: body)).execute()
        }
        if ok { await refresh() }
        return ok
    }

    /// Replies on your own update, counting ones hidden from you. 0 on failure.
    func replyCount(_ updateId: UUID) async -> Int {
        (try? await client.rpc("my_reply_count", params: ["p_update_id": updateId]).execute().value) ?? 0
    }

    func setHelpful(_ reply: Reply, _ helpful: Bool) async {
        let ok = await run {
            try await self.client.rpc("set_reply_helpful", params: HelpfulParams(p_reply_id: reply.id, p_helpful: helpful)).execute()
        }
        if ok, let index = replies.firstIndex(where: { $0.id == reply.id }) {
            replies[index].helpful = helpful
        }
    }

    func report(updateId: UUID? = nil, replyId: UUID? = nil, reason: String) async {
        let ok = await run {
            try await self.client.rpc("report_content", params: ReportParams(
                p_reason: reason, p_update_id: updateId, p_reply_id: replyId
            )).execute()
        }
        if ok {
            await refresh()  // first, so a screen showing the hidden content can close
            notice = "Reported. Your host will review it."
        }
    }

    func block(_ userId: UUID) async {
        let ok = await run { try await self.client.rpc("block_user", params: ["p_user_id": userId]).execute() }
        if ok { await refresh() }
    }

    func unblock(_ userId: UUID) async {
        let ok = await run { try await self.client.rpc("unblock_user", params: ["p_user_id": userId]).execute() }
        if ok { await refresh() }
    }

    // MARK: Helpers

    /// Runs a call and turns a failure into `errorMessage`. Returns success.
    private func run(_ work: @escaping () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch {
            errorMessage = Self.friendly(error)
            return false
        }
    }

    /// Database functions raise plain-English messages; show those as-is.
    static func friendly(_ error: Error) -> String {
        if let error = error as? PostgrestError { return error.message.prefix(1).uppercased() + error.message.dropFirst() }
        return error.localizedDescription
    }
}

private struct BlockRow: Decodable {
    let blockedId: UUID
    enum CodingKeys: String, CodingKey { case blockedId = "blocked_id" }
}

private struct JoinParams: Encodable {
    let p_invite_code: String
    let p_project_name: String
    let p_platforms: [String]
}

private struct PostParams: Encodable {
    let p_shipped: String
    let p_ask: String
    let p_next: String?
    let p_link: String?
}

private struct ReplyParams: Encodable {
    let p_update_id: UUID
    let p_body: String
}

private struct HelpfulParams: Encodable {
    let p_reply_id: UUID
    let p_helpful: Bool
}

private struct ReportParams: Encodable {
    let p_reason: String
    let p_update_id: UUID?
    let p_reply_id: UUID?
}
