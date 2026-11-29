import SwiftUI

struct ReviewView: View {
    @Environment(CircleStore.self) private var store

    var body: some View {
        NavigationStack {
            List {
                if store.myUpdateThisWeek == nil {
                    ContentUnavailableView(
                        "Post first",
                        systemImage: "square.and.pencil",
                        description: Text("Posting your update assigns you 2 updates to reply to.")
                    )
                } else if store.myAssignmentsThisWeek.isEmpty {
                    ContentUnavailableView(
                        "Nothing to review yet",
                        systemImage: "tray",
                        description: Text(store.othersPostedThisWeek
                                          ? "You have no reviews to do right now. Your host may add one later."
                                          : "You posted first this week. Your host may add a review for you later.")
                    )
                } else {
                    ForEach(store.myAssignmentsThisWeek) { assignment in
                        if let update = store.update(assignment.updateId) {
                            NavigationLink {
                                ReplyView(assignment: assignment, update: update)
                            } label: {
                                ReviewRow(assignment: assignment, update: update)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Review")
            .refreshable { await store.refresh() }
        }
    }
}

private struct ReviewRow: View {
    let assignment: ReviewAssignment
    let update: WeeklyUpdate
    @Environment(CircleStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(store.name(of: update.authorId)).font(.headline)
                Spacer()
                if assignment.isDone {
                    Label("Done", systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.green)
                }
            }
            Text(update.ask).lineLimit(2).foregroundStyle(.secondary)
            if !assignment.isDone {
                Text("Due \(assignment.dueAt.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(assignment.dueAt < .now ? .red : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ReplyView: View {
    let assignment: ReviewAssignment
    let update: WeeklyUpdate
    @Environment(CircleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var body_ = ""
    @State private var working = false

    var body: some View {
        Form {
            Section {
                UpdateCard(update: update)
            }
            if let reply = store.myReply(on: update.id) {
                Section("Your reply") {
                    Text(reply.body)
                }
            } else {
                Section {
                    TextField("Answer their ask. Blunt is fine.", text: $body_, axis: .vertical)
                        .lineLimit(4...12)
                } header: {
                    Text("Your reply")
                } footer: {
                    let needed = Rules.charactersStillNeeded(body_)
                    Text(needed > 0 ? "\(needed) more characters" : "Ready to send")
                }
                Section {
                    Button("Send reply") {
                        Task {
                            working = true
                            if await store.reply(to: update.id, body: body_.trimmingCharacters(in: .whitespacesAndNewlines)) {
                                dismiss()
                            }
                            working = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(working || !Rules.isValidReply(body_))
                }
            }
        }
        .navigationTitle(store.name(of: update.authorId))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.update(update.id) == nil) { _, hidden in
            if hidden { dismiss() }  // reported, or its author was blocked
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ModerationMenu(authorId: update.authorId, updateId: update.id)
            }
        }
    }
}
