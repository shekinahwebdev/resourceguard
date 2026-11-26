import Foundation
import ResourceGuardCore

struct AppSettings: Equatable, Codable, Sendable {
    var notificationsEnabled: Bool = true
    var intervalSeconds: Double = 20
    var cooldownMinutes: Double = 30
    var diskWarningGB: Double = 10
    var diskCriticalGB: Double = 5
    var cpuWarningPercent: Double = 80
    var sustainedSamples: Int = 3
    var swapHighlightGB: Double = 2
    var snoozedUntil: Date?

    var thresholds: AlertThresholds {
        let value = normalized()
        return AlertThresholds(
            diskWarningBytes: Int64(value.diskWarningGB * 1_000_000_000),
            diskCriticalBytes: Int64(value.diskCriticalGB * 1_000_000_000),
            cpuWarningFraction: value.cpuWarningPercent / 100,
            sustainedSamples: value.sustainedSamples,
            swapHighlightBytes: Int64(value.swapHighlightGB * 1_000_000_000),
            cooldown: value.cooldownMinutes * 60
        )
    }

    var sustainedWindowSeconds: Int {
        Int((normalized().intervalSeconds * Double(normalized().sustainedSamples)).rounded())
    }

    func normalized() -> AppSettings {
        var copy = self
        copy.intervalSeconds = min(300, max(10, intervalSeconds))
        copy.cooldownMinutes = min(240, max(5, cooldownMinutes))
        copy.diskWarningGB = min(500, max(2, diskWarningGB)).rounded()
        copy.diskCriticalGB = min(copy.diskWarningGB - 1, max(1, diskCriticalGB)).rounded()
        copy.cpuWarningPercent = min(99, max(50, cpuWarningPercent)).rounded()
        copy.sustainedSamples = min(10, max(2, sustainedSamples))
        copy.swapHighlightGB = min(128, max(0.5, (swapHighlightGB * 2).rounded() / 2))
        return copy
    }
}

enum SettingsStore {
    private static let key = "local.resourceguard.settings"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded.normalized()
    }

    static func save(_ settings: AppSettings) {
        let normalized = settings.normalized()
        guard let data = try? JSONEncoder().encode(normalized) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
