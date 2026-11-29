import SwiftUI

struct ThisWeekView: View {
    @Environment(CircleStore.self) private var store
    @State private var posting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let mine = store.myUpdateThisWeek {
                        Label("You posted this week", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        NavigationLink("See your update") { UpdateDetailView(updateId: mine.id) }
                    } else {
                        Text("Post what you shipped and ask one specific question. You'll get 2 updates to reply to.")
                        Button("Post update") { posting = true }
                            .buttonStyle(.borderedProminent)
                    }
                } header: {
                    Text("Week of \(weekLabel)")
                }

                if store.myUpdateThisWeek != nil {
                    Section("Your reviews") {
                        let total = store.myAssignmentsThisWeek.count
                        if total == 0 {
                            Text("Nobody else has posted yet. Your replies are already unlocked.")
                        } else {
                            LabeledContent("Done", value: "\(total - store.openReviews) of \(total)")
                            if store.openReviews > 0 {
                                Text("Finish your reviews to read the replies on your update.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Circle") {
                    ForEach(store.members) { member in
                        let posted = store.thisWeeksUpdates.contains { $0.authorId == member.id }
                        HStack {
                            VStack(alignment: .leading) {
                                Text(member.id == store.userId ? "You" : store.name(of: member.id))
                                if let project = store.project(of: member.id) {
                                    Text(project.name).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: posted ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(posted ? .green : .secondary)
                                .accessibilityLabel(posted ? "Posted" : "Not posted yet")
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .navigationTitle(store.circle?.name ?? "This week")
            .refreshable { await store.refresh() }
            .sheet(isPresented: $posting) { PostUpdateView() }
        }
    }

    private var weekLabel: String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: store.currentWeek) else { return store.currentWeek }
        return date.formatted(.dateTime.month().day())
    }
}
