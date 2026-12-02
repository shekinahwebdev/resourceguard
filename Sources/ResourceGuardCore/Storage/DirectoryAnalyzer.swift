import Foundation

public struct DirectoryAnalyzerConfiguration: Sendable {
    public var maxDepth: Int
    public var maxVisits: Int
    public var maxConcurrency: Int
    public var followSymbolicLinks: Bool
    public var largeFileMinimumBytes: Int64

    public static let quick = DirectoryAnalyzerConfiguration(
        maxDepth: 2,
        maxVisits: 2_500,
        maxConcurrency: 4,
        followSymbolicLinks: false,
        largeFileMinimumBytes: 200_000_000
    )

    public static let deep = DirectoryAnalyzerConfiguration(
        maxDepth: 12,
        maxVisits: 50_000,
        maxConcurrency: 4,
        followSymbolicLinks: false,
        largeFileMinimumBytes: 50_000_000
    )

    public static let listing = DirectoryAnalyzerConfiguration(
        maxDepth: 1,
        maxVisits: 512,
        maxConcurrency: 8,
        followSymbolicLinks: false,
        largeFileMinimumBytes: 0
    )
}

public final class DirectoryAnalyzer: @unchecked Sendable {
  private let fm = FileManager.default

    public init() {}

    public func volumeRoot(for path: String) -> String? {
        guard let normalized = PathSafety.normalizedPath(path) else { return nil }
        let url = URL(fileURLWithPath: normalized)
        guard let values = try? url.resourceValues(forKeys: [.volumeURLKey]),
              let volume = values.volume else {
            return "/"
        }
        return volume.path
    }

    public func directorySize(
        at path: String,
        configuration: DirectoryAnalyzerConfiguration,
        volumeRoot: String,
        isCancelled: @Sendable () -> Bool = { false }
    ) -> (bytes: Int64, partial: Bool) {
        guard let normalized = PathSafety.normalizedPath(path) else { return (0, true) }
        guard PathSafety.isWithinVolume(normalized, root: volumeRoot) else { return (0, true) }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else {
            return (0, true)
        }

        var total: Int64 = 0
        var visits = 0
        var partial = false
        var seenFileIDs = Set<String>()
        let keys: Set<URLResourceKey> = [
            .fileSizeKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isRegularFileKey,
            .fileResourceIdentifierKey,
        ]

        func walk(_ current: String, depth: Int) {
            if isCancelled() {
                partial = true
                return
            }
            if depth > configuration.maxDepth {
                partial = true
                return
            }
            if visits >= configuration.maxVisits {
                partial = true
                return
            }
            guard let enumerator = fm.enumerator(
                at: URL(fileURLWithPath: current, isDirectory: true),
                includingPropertiesForKeys: Array(keys),
                options: [.skipsPackageDescendants]
            ) else {
                partial = true
                return
            }
            for case let url as URL in enumerator {
                if isCancelled() {
                    partial = true
                    return
                }
                visits += 1
                if visits >= configuration.maxVisits {
                    partial = true
                    return
                }
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isSymbolicLink == true {
                    if !configuration.followSymbolicLinks {
                        enumerator.skipDescendants()
                        continue
                    }
                    let dest = url.resolvingSymlinksInPath().path
                    if !PathSafety.isWithinVolume(dest, root: volumeRoot) {
                        enumerator.skipDescendants()
                        continue
                    }
                }
                if values.isRegularFile == true, let size = values.fileSize {
                    if let identifier = values.fileResourceIdentifier {
                        let token = String(describing: identifier)
                        if seenFileIDs.contains(token) {
                            continue
                        }
                        seenFileIDs.insert(token)
                    }
                    total += Int64(size)
                }
            }
        }

        walk(normalized, depth: 0)
        return (total, partial)
    }

    public func listImmediateChildren(
        at path: String,
        configuration: DirectoryAnalyzerConfiguration = .listing,
        volumeRoot: String,
        isCancelled: @Sendable () -> Bool = { false }
    ) -> DirectoryListing {
        guard let normalized = PathSafety.normalizedPath(path) else {
            return DirectoryListing(path: path, measuredBytes: 0, children: [], partial: true, inaccessible: true)
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else {
            return DirectoryListing(path: normalized, measuredBytes: 0, children: [], partial: true, inaccessible: true)
        }

        let parentSize = directorySize(at: normalized, configuration: DirectoryAnalyzerConfiguration(
            maxDepth: 0,
            maxVisits: 256,
            maxConcurrency: 1,
            followSymbolicLinks: false,
            largeFileMinimumBytes: 0
        ), volumeRoot: volumeRoot, isCancelled: isCancelled)

        guard let contents = try? fm.contentsOfDirectory(atPath: normalized) else {
            return DirectoryListing(path: normalized, measuredBytes: parentSize.bytes, children: [], partial: true, inaccessible: true)
        }

        var children: [DirectoryChild] = []
        var partial = parentSize.partial
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey]

        for name in contents.sorted() {
            if isCancelled() {
                partial = true
                break
            }
            let childPath = (normalized as NSString).appendingPathComponent(name)
            guard let childURL = PathSafety.normalizedPath(childPath) else { continue }
            guard PathSafety.isWithinVolume(childURL, root: volumeRoot) else { continue }
            guard let values = try? URL(fileURLWithPath: childURL).resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true { continue }

            let isDirectory = values.isDirectory == true
            if isDirectory {
                let measured = directorySize(
                    at: childURL,
                    configuration: configuration,
                    volumeRoot: volumeRoot,
                    isCancelled: isCancelled
                )
                if measured.partial { partial = true }
                children.append(DirectoryChild(
                    name: name,
                    path: childURL,
                    measuredBytes: measured.bytes,
                    isDirectory: true,
                    partial: measured.partial
                ))
            } else if values.isRegularFile == true {
                let bytes = Int64(values.fileSize ?? 0)
                children.append(DirectoryChild(
                    name: name,
                    path: childURL,
                    measuredBytes: bytes,
                    isDirectory: false,
                    partial: false
                ))
            }
        }

        children.sort { $0.measuredBytes > $1.measuredBytes }
        return DirectoryListing(path: normalized, measuredBytes: parentSize.bytes, children: children, partial: partial, inaccessible: false)
    }

    public func largeFiles(
        in roots: [String],
        configuration: DirectoryAnalyzerConfiguration,
        isCancelled: @Sendable () -> Bool = { false }
    ) -> (files: [(path: String, bytes: Int64)], partial: Bool) {
        var found: [(String, Int64)] = []
        var partial = false
        var visited = 0
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        let skipNames: Set<String> = ["node_modules", ".git", "Library", "Pods", "DerivedData", ".build", "xcuserdata"]

        for root in roots {
            guard let normalized = PathSafety.normalizedPath(root) else { continue }
            let volume = volumeRoot(for: normalized) ?? "/"
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let enumerator = fm.enumerator(
                at: URL(fileURLWithPath: normalized),
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                if isCancelled() {
                    partial = true
                    break
                }
                visited += 1
                if visited >= configuration.maxVisits {
                    partial = true
                    break
                }
                if skipNames.contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                    continue
                }
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isSymbolicLink == true {
                    enumerator.skipDescendants()
                    continue
                }
                let path = url.path
                if !PathSafety.isWithinVolume(path, root: volume) {
                    enumerator.skipDescendants()
                    continue
                }
                guard values.isRegularFile == true, let size = values.fileSize else { continue }
                let bytes = Int64(size)
                guard bytes >= configuration.largeFileMinimumBytes else { continue }
                found.append((path, bytes))
            }
        }

        found.sort { $0.1 > $1.1 }
        if found.count > 40 {
            found = Array(found.prefix(40))
        }
        return (found, partial)
    }
}