import Foundation

public struct DetectedDeveloperItem: Sendable, Identifiable, Equatable {
    public var id: String { path }
    public var path: String
    public var title: String
    public var category: StorageCategory
    public var ruleID: String?
    public var measuredBytes: Int64
    public var accessible: Bool
}

public enum DeveloperToolDetector {
    private static let buildArtifactNames: Set<String> = [
        "build", "dist", "target", ".next", ".nuxt", "out"
    ]

    public static func defaultMonitoredRoots(home: String = NSHomeDirectory()) -> [String] {
        let library = "\(home)/Library"
        return [
            "\(library)/Developer",
            "\(home)/Developer",
            "\(home)/Projects",
            "\(home)/Downloads",
            "\(home)/Documents",
        ].filter { FileManager.default.fileExists(atPath: $0) }
    }

    public static func isMongoDatabasePath(_ path: String) -> Bool {
        let lower = path.lowercased()
        for marker in DeveloperPathRules.mongoDataPaths {
            if lower.hasSuffix("/\(marker)") || lower.contains("/\(marker)/") {
                return true
            }
        }
        if lower.contains("mongodata") || lower.contains("/data/db") {
            return true
        }
        return false
    }

    public static func discoverPythonVirtualEnvs(
        under roots: [String],
        maxResults: Int = 20,
        maxDepth: Int = 4
    ) -> [String] {
        var found: [String] = []
        for root in roots {
            scanForVenv(at: root, depth: 0, maxDepth: maxDepth, found: &found, maxResults: maxResults)
            if found.count >= maxResults { break }
        }
        return found
    }

    private static func scanForVenv(at path: String, depth: Int, maxDepth: Int, found: inout [String], maxResults: Int) {
        guard depth <= maxDepth, found.count < maxResults else { return }
        guard let normalized = PathSafety.normalizedPath(path) else { return }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else { return }

        let cfg = (normalized as NSString).appendingPathComponent("pyvenv.cfg")
        if fm.fileExists(atPath: cfg) {
            found.append(normalized)
            return
        }

        guard depth < maxDepth, let children = try? fm.contentsOfDirectory(atPath: normalized) else { return }
        let skip: Set<String> = [".git", "node_modules", "Library", "DerivedData", "Pods"]
        for child in children where !skip.contains(child) {
            let childPath = (normalized as NSString).appendingPathComponent(child)
            var childDir: ObjCBool = false
            guard fm.fileExists(atPath: childPath, isDirectory: &childDir), childDir.boolValue else { continue }
            scanForVenv(at: childPath, depth: depth + 1, maxDepth: maxDepth, found: &found, maxResults: maxResults)
            if found.count >= maxResults { return }
        }
    }

    public static func discoverBuildArtifacts(
        under roots: [String],
        maxResults: Int = 30
    ) -> [String] {
        var found: [String] = []
        let fm = FileManager.default
        for root in roots {
            guard let normalized = PathSafety.normalizedPath(root) else { continue }
            guard let children = try? fm.contentsOfDirectory(atPath: normalized) else { continue }
            for child in children where buildArtifactNames.contains(child) {
                let path = (normalized as NSString).appendingPathComponent(child)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                    found.append(path)
                }
                if found.count >= maxResults { return found }
            }
        }
        return found
    }

    public static func itemsFromRules(
        rules: [DeveloperPathRule] = DeveloperPathRules.rules(),
        measure: (String) -> (Int64, Bool)
    ) -> [DetectedDeveloperItem] {
        var items: [DetectedDeveloperItem] = []
        for rule in rules {
            for path in rule.relativePaths {
                guard !isMongoDatabasePath(path) else { continue }
                var isDir: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
                let (bytes, _) = exists ? measure(path) : (0, true)
                items.append(DetectedDeveloperItem(
                    path: path,
                    title: rule.title,
                    category: rule.category,
                    ruleID: rule.id,
                    measuredBytes: bytes,
                    accessible: exists
                ))
            }
        }
        return items
    }
}