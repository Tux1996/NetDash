import NetDashUI
import SwiftUI
import UserNotifications

@main
struct NetDashApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView {
                StatusView().tabItem { Label("Status", systemImage: "waveform.path.ecg") }
                SettingsView().tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                LogView().tabItem { Label("Log", systemImage: "list.bullet") }
            }
            .modifier(ShortcutRunner())
            .environment(model)
            .preferredColorScheme(.dark)
            .tint(model.settings.accentHex == nil ? Color(red: 0.92, green: 0.32, blue: 0.15)
                  : Theme.named(model.settings.theme, accent: model.settings.accentHex).accent)
        }
        .onChange(of: phase) { _, new in
            if new == .active {
                if model.settings.usesLocation { LocationPermission.shared.request() }
                Task { await model.refresh(maxAge: 30) }
            }
        }
    }
}

/// Shows alerts as banners while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
