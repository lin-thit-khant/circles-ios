import SwiftUI

/// One weekly update: what shipped, what's next, the ask and the link.
struct UpdateCard: View {
    let update: WeeklyUpdate
    var showsAuthor = true
    @Environment(CircleStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsAuthor {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(of: update.authorId)).font(.headline)
                    if let project = store.project(of: update.authorId) {
                        Text(project.name).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            field("Shipped", update.shipped)
            if let next = update.next { field("Next", next) }
            field("Ask", update.ask)
                .padding(10)
                .background(Color.accentColor.opacity(0.1), in: .rect(cornerRadius: 8))
            if let link = update.link, let url = URL(string: link) {
                Link(destination: url) {
                    Label("Try the build", systemImage: "arrow.up.forward.app")
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func field(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            Text(text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Report or block another member's content.
struct ModerationMenu: View {
    let authorId: UUID
    var updateId: UUID?
    var replyId: UUID?
    @Environment(CircleStore.self) private var store
    @State private var confirmingBlock = false
    @State private var confirmingReport = false

    var body: some View {
        Menu {
            Button("Report", systemImage: "flag") { confirmingReport = true }
            Button("Block \(store.name(of: authorId))", systemImage: "hand.raised", role: .destructive) {
                confirmingBlock = true
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel("More options for \(store.name(of: authorId))")
        }
        .confirmationDialog("Report this?", isPresented: $confirmingReport, titleVisibility: .visible) {
            Button("Report", role: .destructive) {
                Task { await store.report(updateId: updateId, replyId: replyId, reason: "Reported from app") }
            }
        } message: {
            Text("It's hidden until your host reviews it.")
        }
        .confirmationDialog("Block \(store.name(of: authorId))?", isPresented: $confirmingBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { await store.block(authorId) } }
        } message: {
            Text("You won't see each other's updates or replies.")
        }
    }
}
