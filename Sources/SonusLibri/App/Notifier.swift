import AppKit
import UserNotifications
import AudiobookCore
import PlatformMac

/// macOS notifications, such as "disc 2 is done, insert disc 3". They only work when the app
/// runs as an .app bundle: the notification centre refuses (and crashes) a bare executable,
/// so the self-test and `swift run` skip them.
///
/// Permission is asked at launch (while notifications are on in Settings → CDs), not only when
/// the Import CD window opens: discs of a set rip by themselves without the window, and a
/// notification posted before permission was ever asked never shows. When macOS says no, the
/// Dock icon bounces instead and Settings explains where to turn them on.
@MainActor
@Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// Why the last notification didn't show, for Settings → CDs; nil when it did.
    private(set) var problem: String?

    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
    }

    /// Called once at launch so notifications also show while the app is in front.
    func start() {
        center?.delegate = self
        if AppSettings.shared.notifiesAnything { requestPermission() }
        // Notifications switched on in System Settings are seen on coming back, so Settings
        // stops saying they are off.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if AppSettings.shared.notifiesAnything { Notifier.shared.requestPermission() }
            }
        }
    }

    /// Asks for permission when it hasn't been given or refused yet, and notes what macOS answers.
    func requestPermission() {
        guard let center else { return }
        Task {
            let granted = await authorize(center)
            AppSettings.shared.notificationsDenied = !granted
            if granted { problem = nil }
        }
    }

    func post(title: String, body: String) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task {
            guard await authorize(center) else {
                AppSettings.shared.notificationsDenied = true
                // Still a sign the disc is done: the Dock icon bounces and the chime plays.
                NSApp.requestUserAttention(.informationalRequest)
                AppSettings.shared.play(AppSettings.shared.addedSound)
                return
            }
            AppSettings.shared.notificationsDenied = false
            do {
                try await center.add(request)
                problem = nil
            } catch {
                problem = "macOS didn't show the notification: \(error.localizedDescription)"
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
    }

    /// Whether notifications may show: asks the first time, then goes by the answer given.
    /// When macOS won't even ask, its reason is kept for Settings.
    private func authorize(_ center: UNUserNotificationCenter) async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                problem = "macOS didn't let SonusLibri ask to show notifications: \(error.localizedDescription)"
                return false
            }
        @unknown default: return true
        }
    }

    /// Opens System Settings at the app's notifications.
    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        let page = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")
            ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
        NSWorkspace.shared.open(page)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { NSApp.activate() }
        completionHandler()
    }
}
