import Foundation
import UserNotifications
import ResourceGuardCore

final class NotificationService: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    func currentAuthorization() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func requestAuthorizationIfNeeded() async -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings().authorizationStatus
        if current == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        return await center.notificationSettings().authorizationStatus
    }

    func deliver(_ alerts: [ResourceAlert]) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized else { return false }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.threadIdentifier = "resourceguard"
            if alert.severity == .critical {
                content.sound = .default
            }
            let request = UNNotificationRequest(
                identifier: alert.kind.rawValue,
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
