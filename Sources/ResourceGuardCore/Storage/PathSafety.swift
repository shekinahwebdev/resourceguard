import Foundation

public enum PathSafety {
    private static let forbiddenPrefixes = [
        "/System",
        "/private/var/db",
    ]

    public static func normalizedPath(_ path: String) -> String? {
        guard !path.isEmpty, !path.contains("\0"), !path.contains("\n") else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        guard url.isFileURL else { return nil }
        let resolved = url.path
        if resolved.contains("..") { return nil }
        for forbidden in forbiddenPrefixes where resolved == forbidden || resolved.hasPrefix(forbidden + "/") {
            return nil
        }
        return resolved
    }

    public static func isWithinVolume(_ path: String, root: String) -> Bool {
        guard let normalized = normalizedPath(path), let rootPath = normalizedPath(root) else { return false }
        if rootPath == "/" { return normalized.hasPrefix("/") }
        return normalized == rootPath || normalized.hasPrefix(rootPath + "/")
    }

    public static func shellEscape(_ path: String) -> String? {
        guard normalizedPath(path) != nil else { return nil }
        guard !path.contains("$("), !path.contains("`"), !path.contains("\n") else { return nil }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func inspectionCommand(path: String) -> String? {
        guard let escaped = shellEscape(path) else { return nil }
        return "du -sh \(escaped)"
    }

    public static func openCommand(path: String) -> String? {
        guard let escaped = shellEscape(path) else { return nil }
        return "open \(escaped)"
    }

    public static func deduplicatedRoots(_ paths: [String]) -> [String] {
        let normalized = paths.compactMap(normalizedPath)
        var kept: [String] = []
        for candidate in normalized.sorted(by: { $0.count < $1.count }) {
            if kept.contains(where: { candidate.hasPrefix($0 + "/") || candidate == $0 }) {
                continue
            }
            kept.removeAll(where: { $0.hasPrefix(candidate + "/") })
            kept.append(candidate)
        }
        return kept
    }
}