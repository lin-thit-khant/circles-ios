import SwiftUI

/// Tab bar from the handoff: This week | Review | Project.
/// Each tab is a placeholder until step 3 builds the real screens.
struct RootTabView: View {
    var body: some View {
        TabView {
            PlaceholderScreen(title: "This week")
                .tabItem { Label("This week", systemImage: "calendar") }
            PlaceholderScreen(title: "Review")
                .tabItem { Label("Review", systemImage: "text.bubble") }
            PlaceholderScreen(title: "Project")
                .tabItem { Label("Project", systemImage: "folder") }
        }
    }
}

private struct PlaceholderScreen: View {
    let title: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer", description: Text("Coming soon"))
                .navigationTitle(title)
        }
    }
}

#Preview {
    RootTabView()
}
