import SwiftUI

struct ProjectView: View {
    @Environment(CircleStore.self) private var store

    var body: some View {
        NavigationStack {
            List {
                if let project = store.myProject {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project.name).font(.title2.bold())
                            Text(platformLabel(project)).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("This week") {
                    if let mine = store.myUpdateThisWeek {
                        NavigationLink { UpdateDetailView(updateId: mine.id) } label: {
                            UpdateSummary(update: mine)
                        }
                    } else {
                        Text("You haven't posted this week.").foregroundStyle(.secondary)
                    }
                }
                Section("History") {
                    if store.myHistory.isEmpty {
                        Text("Past weeks will stack up here.").foregroundStyle(.secondary)
                    }
                    ForEach(store.myHistory) { update in
                        NavigationLink { UpdateDetailView(updateId: update.id) } label: {
                            UpdateSummary(update: update)
                        }
                    }
                }
                Section {
                    NavigationLink("Blocked members") { BlockedView() }
                    Button("Sign out", role: .destructive) { Task { await store.signOut() } }
                }
            }
            .navigationTitle("Project")
            .refreshable { await store.refresh() }
        }
    }

    private func platformLabel(_ project: Project) -> String {
        let labels = project.platforms.compactMap { Platform(rawValue: $0)?.label }
        return labels.isEmpty ? "No platforms set" : labels.formatted(.list(type: .and))
    }
}

private struct UpdateSummary: View {
    let update: WeeklyUpdate
    @Environment(CircleStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(update.shipped).lineLimit(2)
            Text("Week of \(weekLabel(update.weekStart))").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Your own update and the replies on it, behind the reply lock.
struct UpdateDetailView: View {
    let updateId: UUID
    @Environment(CircleStore.self) private var store
    /// All replies on this update, including ones hidden from you.
    @State private var totalReplies = 0

    var body: some View {
        List {
            if let update = store.update(updateId) {
                Section {
                    UpdateCard(update: update, showsAuthor: false)
                    if update.status != "visible" {
                        Label("Hidden while the host reviews a report", systemImage: "eye.slash")
                            .foregroundStyle(.orange)
                    }
                }
                repliesSection(for: update)
            }
        }
        .navigationTitle("Your update")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .task(id: store.replies(on: updateId).count) { totalReplies = await store.replyCount(updateId) }
    }

    @ViewBuilder
    private func repliesSection(for update: WeeklyUpdate) -> some View {
        let isThisWeek = update.weekStart == store.currentWeek
        let replies = store.replies(on: update.id).filter { !store.blockedIds.contains($0.authorId) }
        Section("Replies") {
            if isThisWeek && !store.repliesUnlocked {
                Label("Finish your \(store.openReviews) review\(store.openReviews == 1 ? "" : "s") to unlock replies",
                      systemImage: "lock.fill")
            } else if replies.isEmpty {
                Text(totalReplies > 0 ? "No replies to show." : "No replies yet. You'll get 2 within 48 hours.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(replies) { reply in
                    ReplyRow(reply: reply)
                }
            }
        }
    }
}

private struct ReplyRow: View {
    let reply: Reply
    @Environment(CircleStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(store.name(of: reply.authorId)).font(.headline)
                Spacer()
                ModerationMenu(authorId: reply.authorId, replyId: reply.id)
            }
            Text(reply.body)
            Button {
                Task { await store.setHelpful(reply, !reply.helpful) }
            } label: {
                Label(reply.helpful ? "Helpful" : "Mark helpful",
                      systemImage: reply.helpful ? "hand.thumbsup.fill" : "hand.thumbsup")
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }
}

private struct BlockedView: View {
    @Environment(CircleStore.self) private var store

    var body: some View {
        List {
            if store.blockedIds.isEmpty {
                Text("You haven't blocked anyone.").foregroundStyle(.secondary)
            }
            ForEach(Array(store.blockedIds), id: \.self) { id in
                HStack {
                    Text(store.name(of: id))
                    Spacer()
                    Button("Unblock") { Task { await store.unblock(id) } }
                }
            }
        }
        .navigationTitle("Blocked")
    }
}
