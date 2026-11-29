import SwiftUI

struct JoinView: View {
    @Environment(CircleStore.self) private var store
    @State private var inviteCode = ""
    @State private var displayName = ""
    @State private var projectName = ""
    @State private var platforms: Set<Platform> = []
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Invite code", text: $inviteCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } header: {
                    Text("Invite code")
                } footer: {
                    Text("Your host sent you this code.")
                }
                Section("You") {
                    TextField("Your name", text: $displayName)
                        .textContentType(.name)
                }
                Section {
                    TextField("App name", text: $projectName)
                    ForEach(Platform.allCases) { platform in
                        Toggle(platform.label, isOn: Binding(
                            get: { platforms.contains(platform) },
                            set: { isOn in
                                if isOn { platforms.insert(platform) } else { platforms.remove(platform) }
                            }
                        ))
                    }
                } header: {
                    Text("Your project")
                } footer: {
                    Text("The one app you'll post about each week. Pick every platform it runs on.")
                }
                Section {
                    Button("Join circle") {
                        Task {
                            working = true
                            _ = await store.join(
                                inviteCode: inviteCode.trimmingCharacters(in: .whitespaces),
                                projectName: projectName.trimmingCharacters(in: .whitespaces),
                                platforms: platforms,
                                displayName: displayName.trimmingCharacters(in: .whitespaces)
                            )
                            working = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(working || inviteCode.isEmpty || projectName.isEmpty || displayName.isEmpty)
                }
                Section {
                    Button("Sign out", role: .destructive) { Task { await store.signOut() } }
                }
            }
            .navigationTitle("Join a circle")
            .refreshable { await store.refresh() }
        }
    }
}
