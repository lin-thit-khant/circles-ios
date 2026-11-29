import SwiftUI

@main
struct ShipweekApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = CircleStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task {
                    Push.shared.store = store
                    await store.start()
                }
        }
    }
}

struct RootView: View {
    @Environment(CircleStore.self) private var store

    var body: some View {
        Group {
            switch store.phase {
            case .loading:
                ProgressView()
            case .signedOut:
                SignInView()
            case .needsCircle:
                JoinView()
            case .ready:
                MainTabView()
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .alert(store.notice ?? "", isPresented: Binding(
            get: { store.notice != nil },
            set: { if !$0 { store.notice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }
}

struct MainTabView: View {
    @Environment(CircleStore.self) private var store
    @Bindable private var push = Push.shared

    var body: some View {
        TabView(selection: $push.selectedTab) {
            ThisWeekView()
                .tabItem { Label("This week", systemImage: "calendar") }
                .tag(AppTab.thisWeek)
            ReviewView()
                .tabItem { Label("Review", systemImage: "text.bubble") }
                .badge(store.openReviews)
                .tag(AppTab.review)
            ProjectView()
                .tabItem { Label("Project", systemImage: "folder") }
                .tag(AppTab.project)
        }
        .sheet(isPresented: $push.showExplainer) { PushExplainerView() }
    }
}
