import Foundation
import UserNotifications
import ResourceGuardCore

final class NotificationService: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let storageCategoryID = "resourceguard.storage"
    static let openStorageActionID = "resourceguard.open-storage"

    var onOpenStorageIntelligence: (@Sendable () -> Void)?

    func install() {
        UNUserNotificationCenter.current().delegate = self
        let open = UNNotificationAction(
            identifier: Self.openStorageActionID,
            title: "Open Storage Intelligence",
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: Self.storageCategoryID,
            actions: [open],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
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

    /// Delivers a harmless banner so you can verify Notification Center uses the app icon.
    func sendTestBanner() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized else { return false }
        let content = UNMutableNotificationContent()
        content.title = "ResourceGuard test"
        content.body = "This is a safe test notification. Monitoring thresholds and cooldowns were not changed."
        content.threadIdentifier = "resourceguard"
        let request = UNNotificationRequest(
            identifier: "resourceguard.icon-test-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    func deliver(_ alerts: [ResourceAlert]) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized else { return false }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body + " Open Storage Intelligence from the banner action to investigate."
            content.threadIdentifier = "resourceguard"
            content.categoryIdentifier = Self.storageCategoryID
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

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == Self.openStorageActionID {
            onOpenStorageIntelligence?()
        }
        completionHandler()
    }

    func sendStorageScanComplete(mode: ScanMode, completeness: ScanCompleteness, sound: Bool) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "Storage scan finished"
        let modeLabel = mode == .quick ? "Quick" : "Deep"
        content.body = "\(modeLabel) scan ended (\(completeness.rawValue)). Open Storage Intelligence for details."
        content.threadIdentifier = "resourceguard"
        content.categoryIdentifier = Self.storageCategoryID
        if sound { content.sound = .default }
        let request = UNNotificationRequest(identifier: "resourceguard.scan-\(UUID().uuidString)", content: content, trigger: nil)
        try? await center.add(request)
    }

    func sendStorageGrowthNotice(path: String, deltaBytes: Int64, sound: Bool) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "Storage growth observed"
        let formatter = ByteCountFormatter()
        formatter.countStyle = .decimal
        let delta = formatter.string(fromByteCount: deltaBytes)
        let name = URL(fileURLWithPath: path).lastPathComponent
        content.body = "\(name) measured \(delta) larger than the previous comparable scan. This does not prove what changed system-wide free space."
        content.threadIdentifier = "resourceguard"
        content.categoryIdentifier = Self.storageCategoryID
        if sound { content.sound = .default }
        let request = UNNotificationRequest(identifier: "resourceguard.growth-\(UUID().uuidString)", content: content, trigger: nil)
        try? await center.add(request)
    }
}
