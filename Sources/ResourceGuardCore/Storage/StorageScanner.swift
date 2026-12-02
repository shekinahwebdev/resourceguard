import Foundation

public actor StorageScanner {
    private let analyzer = DirectoryAnalyzer()
    private nonisolated(unsafe) var cancelFlag = false
    private var active = false

    public init() {}

    public func cancel() {
        cancelFlag = true
    }

  private func isCancelled() -> Bool { cancelFlag }

    public func scan(
        customRoots: [String],
        mode: ScanMode,
        diskFreeBytes: Int64,
        progress: @Sendable (StorageScanProgress) -> Void = { _ in }
    ) async -> StorageScanResult {
        guard !active else {
            return emptyResult(mode: mode, diskFreeBytes: diskFreeBytes, completeness: .cancelled)
        }
        active = true
        cancelFlag = false
        defer { active = false }

        let started = Date()
        let configuration = mode == .quick ? DirectoryAnalyzerConfiguration.quick : DirectoryAnalyzerConfiguration.deep
        let defaultRoots = DeveloperToolDetector.defaultMonitoredRoots()
        let deduped = PathSafety.deduplicatedRoots(defaultRoots + customRoots)

        var locations: [StorageLocation] = []
        nonisolated(unsafe) var anyPartialMeasurement = false
        let rules = DeveloperPathRules.rules()
        let totalSteps = deduped.count + rules.count
        var step = 0

        progress(StorageScanProgress(phase: "Measuring monitored locations", completedSteps: step, totalSteps: max(1, totalSteps)))

        for root in deduped {
            if isCancelled() { break }
            step += 1
            progress(StorageScanProgress(phase: root, completedSteps: step, totalSteps: max(1, totalSteps)))
            guard let normalized = PathSafety.normalizedPath(root) else { continue }
            let volume = analyzer.volumeRoot(for: normalized) ?? "/"
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: normalized, isDirectory: &isDir)
            let measured = exists
                ? analyzer.directorySize(
                    at: normalized,
                    configuration: configuration,
                    volumeRoot: volume,
                    isCancelled: { Task.isCancelled || self.cancelFlag }
                )
                : (0, true)
            if measured.1 { anyPartialMeasurement = true }
            locations.append(StorageLocation(
                id: normalized,
                path: normalized,
                displayName: URL(fileURLWithPath: normalized).lastPathComponent,
                category: .unknown,
                measuredBytes: measured.0,
                accessible: exists && isDir.boolValue,
                ruleID: nil,
                isCustomRoot: customRoots.contains(where: { PathSafety.normalizedPath($0) == normalized })
            ))
        }

        let measure: (String) -> (Int64, Bool) = { path in
            let volume = self.analyzer.volumeRoot(for: path) ?? "/"
            let measured = self.analyzer.directorySize(
                at: path,
                configuration: configuration,
                volumeRoot: volume,
                isCancelled: { Task.isCancelled || self.cancelFlag }
            )
            if measured.1 { anyPartialMeasurement = true }
            return measured
        }

        let developerItems = DeveloperToolDetector.itemsFromRules(rules: rules, measure: measure)
        for item in developerItems {
            if isCancelled() { break }
            step += 1
            progress(StorageScanProgress(phase: item.title, completedSteps: min(step, totalSteps), totalSteps: max(1, totalSteps)))
            locations.append(StorageLocation(
                id: item.path,
                path: item.path,
                displayName: item.title,
                category: item.category,
                measuredBytes: item.measuredBytes,
                accessible: item.accessible,
                ruleID: item.ruleID,
                isCustomRoot: false
            ))
        }

        let projectRoots = deduped.filter { $0.contains("Developer") || $0.contains("Projects") }
        let venvs = DeveloperToolDetector.discoverPythonVirtualEnvs(under: projectRoots)
        let artifacts = DeveloperToolDetector.discoverBuildArtifacts(under: projectRoots)
        var extraRecPaths: [(String, Int64, String, StorageCategory)] = []
        for path in venvs + artifacts {
            if isCancelled() { break }
            let volume = analyzer.volumeRoot(for: path) ?? "/"
            let measured = analyzer.directorySize(
                at: path,
                configuration: configuration,
                volumeRoot: volume,
                isCancelled: { Task.isCancelled || self.cancelFlag }
            )
            if measured.1 { anyPartialMeasurement = true }
            let category: StorageCategory = venvs.contains(path) ? .dependency : .buildArtifact
            extraRecPaths.append((path, measured.0, URL(fileURLWithPath: path).lastPathComponent, category))
            locations.append(StorageLocation(
                id: path,
                path: path,
                displayName: URL(fileURLWithPath: path).lastPathComponent,
                category: category,
                measuredBytes: measured.0,
                accessible: true,
                ruleID: nil,
                isCustomRoot: false
            ))
        }

        let recommendations = RecommendationEngine.recommendations(from: developerItems)
            + RecommendationEngine.recommendationsForPaths(paths: extraRecPaths)

        var completeness: ScanCompleteness = .complete
        if isCancelled() || Task.isCancelled {
            completeness = .cancelled
        } else if mode == .quick || anyPartialMeasurement {
            completeness = .partial
        }

        let ended = Date()
        return StorageScanResult(
            startedAt: started,
            endedAt: ended,
            mode: mode,
            completeness: completeness,
            diskFreeBytes: diskFreeBytes,
            locations: locations,
            recommendations: recommendations,
            scannedPaths: deduped
        )
    }

    public func exploreDirectory(at path: String, mode: ScanMode) -> DirectoryListing {
        guard let normalized = PathSafety.normalizedPath(path) else {
            return DirectoryListing(path: path, measuredBytes: 0, children: [], partial: true, inaccessible: true)
        }
        let volume = analyzer.volumeRoot(for: normalized) ?? "/"
        let configuration = mode == .quick ? DirectoryAnalyzerConfiguration.listing : DirectoryAnalyzerConfiguration.deep
        return analyzer.listImmediateChildren(
            at: normalized,
            configuration: configuration,
            volumeRoot: volume,
            isCancelled: { Task.isCancelled || self.cancelFlag }
        )
    }

    public func largeFiles(in roots: [String], mode: ScanMode) -> (files: [(path: String, bytes: Int64)], partial: Bool) {
        let configuration = mode == .quick ? DirectoryAnalyzerConfiguration.quick : DirectoryAnalyzerConfiguration.deep
        let deduped = PathSafety.deduplicatedRoots(roots)
        return analyzer.largeFiles(
            in: deduped.isEmpty ? DeveloperToolDetector.defaultMonitoredRoots() : deduped,
            configuration: configuration,
            isCancelled: { Task.isCancelled || self.cancelFlag }
        )
    }

    private func emptyResult(mode: ScanMode, diskFreeBytes: Int64, completeness: ScanCompleteness) -> StorageScanResult {
        StorageScanResult(
            startedAt: Date(),
            endedAt: Date(),
            mode: mode,
            completeness: completeness,
            diskFreeBytes: diskFreeBytes,
            locations: [],
            recommendations: [],
            scannedPaths: []
        )
    }
}