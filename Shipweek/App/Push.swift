import SwiftUI
import UIKit
import UserNotifications

enum AppTab: Hashable {
    case thisWeek, review, project
}

/// Push notification state shared by the app delegate and the SwiftUI views.
@MainActor
@Observable
final class Push {
    static let shared = Push()

    /// The tab MainTabView shows. Tapping a push changes it.
    var selectedTab: AppTab = .thisWeek
    private(set) var deviceToken: String?
    /// Shows PushExplainerView.
    var showExplainer = false
    @ObservationIgnored weak var store: CircleStore?

    /// Debug builds get sandbox tokens; TestFlight and App Store builds get production ones.
    static var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    /// Which tab a push of this kind opens.
    nonisolated static func tab(for kind: String?) -> AppTab? {
        switch kind {
        case "review": .review
        case "reply": .project
        case "reminder": .thisWeek
        default: nil
        }
    }

    /// After joining: explain the pushes once, if iOS hasn't asked yet. The
    /// explainer's button then triggers the system prompt.
    func offerPermission() async {
        let key = "pushExplainerShown"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        UserDefaults.standard.set(true, forKey: key)
        showExplainer = true
    }

    /// Asks for permission and registers if allowed.
    func requestPermission() async {
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// Refreshes the device token on launch if the user already allowed notifications.
    func registerIfAllowed() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus == .authorized {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func didRegister(deviceToken data: Data) {
        let token = data.map { String(format: "%02x", $0) }.joined()
        deviceToken = token
        Task { await store?.registerDevice(token: token, environment: Self.environment) }
    }

    func open(kind: String?) {
        if let tab = Self.tab(for: kind) { selectedTab = tab }
        Task { await store?.refresh() }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in Push.shared.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Push registration failed: \(error.localizedDescription)")
    }

    /// Show the banner even when the app is open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let kind = response.notification.request.content.userInfo["kind"] as? String
        await MainActor.run { Push.shared.open(kind: kind) }
    }
}
