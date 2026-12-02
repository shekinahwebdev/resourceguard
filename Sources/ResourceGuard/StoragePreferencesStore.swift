import Foundation
import ResourceGuardCore

struct CustomScanLocation: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var path: String
    var displayName: String

    init(id: String = UUID().uuidString, path: String, displayName: String) {
        self.id = id
        self.path = path
        self.displayName = displayName
    }
}

struct StoragePreferences: Equatable, Codable, Sendable {
    var customLocations: [CustomScanLocation] = []
    var notifyOnScanComplete: Bool = false
    var notifyOnStorageGrowth: Bool = false
    var alertSoundEnabled: Bool = true
    var lastOpenedExplorerPath: String?

    func normalized() -> StoragePreferences {
        var copy = self
        copy.customLocations = copy.customLocations.compactMap { loc in
            guard let path = PathSafety.normalizedPath(loc.path) else { return nil }
            var item = loc
            item.path = path
            if item.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                item.displayName = URL(fileURLWithPath: path).lastPathComponent
            }
            return item
        }
        return copy
    }
}

enum StoragePreferencesStore {
    private static let key = "local.resourceguard.storage"

    static func load() -> StoragePreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(StoragePreferences.self, from: data) else {
            return StoragePreferences()
        }
        return decoded.normalized()
    }

    static func save(_ preferences: StoragePreferences) {
        let normalized = preferences.normalized()
        guard let data = try? JSONEncoder().encode(normalized) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}