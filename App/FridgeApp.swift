import SwiftUI
import UIKit
import UserNotifications

extension Notification.Name {
    static let fridgeRemoteChange = Notification.Name("fridgeRemoteChange")
}

@main
struct FridgeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { model.handle(url: $0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handle(url: url) }
                }
                .task { await model.start() }
                .onReceive(NotificationCenter.default.publisher(for: .fridgeRemoteChange)) { _ in
                    Task { await model.refresh() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // iCloud tells the app about new photos through push, even before alerts are allowed.
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        let events = (try? await CloudService.shared.refreshAll()) ?? []
        await MainActor.run { NotificationCenter.default.post(name: .fridgeRemoteChange, object: nil) }
        return events.isEmpty ? .noData : .newData
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { NotificationCenter.default.post(name: .fridgeRemoteChange, object: nil) }
        return [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { NotificationCenter.default.post(name: .fridgeRemoteChange, object: nil) }
    }
}
