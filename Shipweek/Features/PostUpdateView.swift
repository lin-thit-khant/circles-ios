import SwiftUI

struct PostUpdateView: View {
    @Environment(CircleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var shipped = ""
    @State private var next = ""
    @State private var ask = ""
    @State private var link = ""
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section("What I shipped") {
                    TextField("This week I shipped…", text: $shipped, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section("What's next") {
                    TextField("Optional", text: $next, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section {
                    TextField("One specific question", text: $ask, axis: .vertical)
                        .lineLimit(2...4)
                } header: {
                    Text("My ask")
                } footer: {
                    Text("Your 2 reviewers answer this. Specific gets better replies.")
                }
                Section {
                    TextField("https://testflight.apple.com/join/…", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Link")
                } footer: {
                    if Rules.isValidLink(link) {
                        Text("Optional. TestFlight, App Store or Google Play.")
                    } else {
                        Text("Use a TestFlight, App Store or Google Play link.").foregroundStyle(.red)
                    }
                }
                Section {
                    Text("You can't edit an update after posting.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Post update")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post") {
                        Task {
                            working = true
                            if await store.postUpdate(
                                shipped: trim(shipped), next: trim(next), ask: trim(ask), link: trim(link)
                            ) {
                                dismiss()
                            }
                            working = false
                        }
                    }
                    .disabled(working || !Rules.isValidUpdate(shipped: shipped, ask: ask, link: link))
                }
            }
        }
        .interactiveDismissDisabled(!shipped.isEmpty || !ask.isEmpty)
    }

    private func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
