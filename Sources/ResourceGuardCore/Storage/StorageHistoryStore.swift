import Foundation

public enum StorageGrowthComparator {
    public static func growthRows(
        previous: StorageHistoryEntry,
        current: StorageHistoryEntry
    ) -> [StorageGrowthRow]? {
        guard previous.completeness == .complete, current.completeness == .complete else { return nil }
        guard previous.mode == current.mode else { return nil }

        var rows: [StorageGrowthRow] = []
        let paths = Set(previous.locationSizes.keys).union(current.locationSizes.keys)
        for path in paths {
            let prev = previous.locationSizes[path] ?? 0
            let cur = current.locationSizes[path] ?? 0
            guard cur != prev else { continue }
            rows.append(StorageGrowthRow(
                path: path,
                previousBytes: prev,
                currentBytes: cur,
                previousDate: previous.recordedAt,
                currentDate: current.recordedAt
            ))
        }
        rows.sort { abs($0.deltaBytes) > abs($1.deltaBytes) }
        return Array(rows.prefix(15))
    }

    public static func comparablePair(from history: [StorageHistoryEntry]) -> (StorageHistoryEntry, StorageHistoryEntry)? {
        let complete = history.filter { $0.completeness == .complete }
        guard complete.count >= 2 else { return nil }
        let sorted = complete.sorted { $0.recordedAt < $1.recordedAt }
        guard let last = sorted.last, let prev = sorted.dropLast().last else { return nil }
        return (prev, last)
    }
}

public enum StorageHistoryStore {
    public static let maxEntries = 20
    private static let fileName = "storage-history.json"

    public static func fileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let folder = base.appendingPathComponent("ResourceGuard", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(fileName)
    }

    public static func load() -> [StorageHistoryEntry] {
        let url = fileURL()
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([StorageHistoryEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    public static func append(from result: StorageScanResult) {
        var history = load()
        let categoryTotals = Dictionary(
            grouping: result.locations,
            by: { $0.category.rawValue }
        ).mapValues { locations in
            locations.reduce(Int64(0)) { $0 + $1.measuredBytes }
        }
        let locationSizes = Dictionary(uniqueKeysWithValues: result.locations.map { ($0.path, $0.measuredBytes) })
        let entry = StorageHistoryEntry(
            id: result.id,
            recordedAt: result.endedAt,
            diskFreeBytes: result.diskFreeBytes,
            mode: result.mode,
            completeness: result.completeness,
            categoryTotals: categoryTotals,
            locationSizes: locationSizes
        )
        history.append(entry)
        if history.count > maxEntries {
            history = Array(history.suffix(maxEntries))
        }
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: fileURL(), options: .atomic)
    }
}