import Foundation

public enum RecommendationEngine {
    public static func recommendations(
        from items: [DetectedDeveloperItem],
        rules: [DeveloperPathRule] = DeveloperPathRules.rules()
    ) -> [StorageRecommendation] {
        let ruleMap = Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0) })
        var output: [StorageRecommendation] = []

        for item in items {
            guard item.accessible, item.measuredBytes > 0 else { continue }
            guard !DeveloperToolDetector.isMongoDatabasePath(item.path) else { continue }

            let rule = item.ruleID.flatMap { ruleMap[$0] }
            let risk = rule?.risk ?? adjustedRisk(for: item)
            let inspection = PathSafety.inspectionCommand(path: item.path)
            var cleanup: String?
            var consequences: String?
            if let rule, !rule.inspectionOnly, risk != .protected && risk != .high {
                if let cleanupID = rule.cleanupCommandID {
                    cleanup = CommandLibrary.resolvedCleanup(id: cleanupID, path: nil)
                    consequences = CommandLibrary.command(id: cleanupID)?.consequences
                }
            }

            let title = rule?.title ?? item.title
            let explanation = rule?.explanation ?? "Developer-related storage at this location."
            let regenerable = rule?.isRegenerable ?? (item.category == .cache)

            output.append(StorageRecommendation(
                id: item.ruleID ?? item.path,
                path: item.path,
                title: title,
                category: item.category,
                measuredBytes: item.measuredBytes,
                explanation: explanation,
                risk: risk,
                isRegenerable: regenerable,
                inspectionCommand: inspection,
                cleanupCommand: cleanup,
                cleanupConsequences: consequences,
                prerequisites: rule?.prerequisites,
                reclaimableNote: risk == .high || rule?.inspectionOnly == true
                    ? "Inspection only. Review contents before any manual cleanup."
                    : (regenerable ? "Often safe to regenerate, but confirm no active tools are using it." : nil)
            ))
        }

        output.sort { $0.measuredBytes > $1.measuredBytes }
        return output
    }

    public static func recommendationsForPaths(
        paths: [(path: String, bytes: Int64, title: String, category: StorageCategory)]
    ) -> [StorageRecommendation] {
        paths.compactMap { entry in
            guard !DeveloperToolDetector.isMongoDatabasePath(entry.path) else { return nil }
            let risk: StorageRisk = entry.category == .cache ? .moderate : .high
            return StorageRecommendation(
                id: entry.path,
                path: entry.path,
                title: entry.title,
                category: entry.category,
                measuredBytes: entry.bytes,
                explanation: "Detected project build or environment folder.",
                risk: risk,
                isRegenerable: entry.category == .cache || entry.category == .buildArtifact,
                inspectionCommand: PathSafety.inspectionCommand(path: entry.path),
                cleanupCommand: nil,
                cleanupConsequences: nil,
                prerequisites: "Quit related tools before removing build output.",
                reclaimableNote: "Inspection only."
            )
        }
    }

    private static func adjustedRisk(for item: DetectedDeveloperItem) -> StorageRisk {
        if item.category == .userContent || item.category == .appData {
            return .high
        }
        if item.category == .cache {
            return .moderate
        }
        return .unknown
    }
}