import XCTest
@testable import ResourceGuardCore

final class PathSafetyTests: XCTestCase {
    func testShellEscapeQuotes() {
        let path = "/Users/test/My Folder's data"
        let escaped = PathSafety.shellEscape(path)
        XCTAssertNotNil(escaped)
        XCTAssertTrue(escaped?.contains("'\\''") == true)
    }

    func testRejectsCommandSubstitution() {
        XCTAssertNil(PathSafety.shellEscape("/tmp/$(rm -rf /)"))
        XCTAssertNil(PathSafety.shellEscape("/tmp/`whoami`"))
    }

    func testDeduplicatedRoots() {
        let roots = PathSafety.deduplicatedRoots([
            "/Users/a/Projects",
            "/Users/a/Projects/app",
            "/Users/a/Downloads",
        ])
        XCTAssertEqual(roots.sorted(), ["/Users/a/Downloads", "/Users/a/Projects"].sorted())
    }

    func testForbiddenSystemPath() {
        XCTAssertNil(PathSafety.normalizedPath("/System/Library"))
    }

    func testUnicodePathEscape() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("rg-unicode-\(UUID().uuidString)")
        let named = root.appendingPathComponent("資料 日本語")
        try FileManager.default.createDirectory(at: named, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNotNil(PathSafety.normalizedPath(named.path))
        XCTAssertNotNil(PathSafety.shellEscape(named.path))
        XCTAssertNotNil(PathSafety.inspectionCommand(path: named.path))
    }

    func testRejectsNewlineInPath() {
        XCTAssertNil(PathSafety.shellEscape("/tmp/foo\nbar"))
    }
}

final class StorageGrowthTests: XCTestCase {
    func testIncompleteScansDoNotCompare() {
        let prev = StorageHistoryEntry(
            id: UUID(),
            recordedAt: Date().addingTimeInterval(-3600),
            diskFreeBytes: 1_000,
            mode: .quick,
            completeness: .partial,
            categoryTotals: [:],
            locationSizes: ["a": 10]
        )
        let cur = StorageHistoryEntry(
            id: UUID(),
            recordedAt: Date(),
            diskFreeBytes: 900,
            mode: .quick,
            completeness: .complete,
            categoryTotals: [:],
            locationSizes: ["a": 50]
        )
        XCTAssertNil(StorageGrowthComparator.growthRows(previous: prev, current: cur))
    }

    func testGrowthRowsSortedByDelta() {
        let date = Date()
        let prev = StorageHistoryEntry(
            id: UUID(),
            recordedAt: date.addingTimeInterval(-3600),
            diskFreeBytes: 1_000,
            mode: .deep,
            completeness: .complete,
            categoryTotals: [:],
            locationSizes: ["a": 10, "b": 5]
        )
        let cur = StorageHistoryEntry(
            id: UUID(),
            recordedAt: date,
            diskFreeBytes: 900,
            mode: .deep,
            completeness: .complete,
            categoryTotals: [:],
            locationSizes: ["a": 100, "b": 5]
        )
        let rows = StorageGrowthComparator.growthRows(previous: prev, current: cur)
        XCTAssertEqual(rows?.first?.path, "a")
        XCTAssertEqual(rows?.first?.deltaBytes, 90)
    }
}

final class DeveloperDetectionTests: XCTestCase {
    func testMongoDatabasePathBlocked() {
        XCTAssertTrue(DeveloperToolDetector.isMongoDatabasePath("/opt/homebrew/var/mongodb/data"))
        XCTAssertFalse(DeveloperToolDetector.isMongoDatabasePath(NSHomeDirectory() + "/.cache/mongodb-binaries"))
    }
}

final class DirectoryFixtureTests: XCTestCase {
    func testDirectorySizeWithSymlinkSkipped() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rg-storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("file.bin")
        try Data(count: 1024).write(to: file)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

        let analyzer = DirectoryAnalyzer()
        let volume = analyzer.volumeRoot(for: root.path) ?? "/"
        let listing = analyzer.listImmediateChildren(at: root.path, configuration: .listing, volumeRoot: volume)
        XCTAssertFalse(listing.inaccessible)
        XCTAssertGreaterThanOrEqual(listing.children.count, 1)
        XCTAssertTrue(listing.children.contains { $0.name == "file.bin" && $0.measuredBytes == 1024 })
        XCTAssertFalse(listing.children.contains { $0.name == "link" })
    }

    func testHardLinkCountedOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rg-hardlink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("original.bin")
        try Data(count: 2048).write(to: file)
        let hard = root.appendingPathComponent("hardlink.bin")
        try FileManager.default.linkItem(at: file, to: hard)

        let analyzer = DirectoryAnalyzer()
        let volume = analyzer.volumeRoot(for: root.path) ?? "/"
        let config = DirectoryAnalyzerConfiguration(maxDepth: 2, maxVisits: 50, maxConcurrency: 1, followSymbolicLinks: false, largeFileMinimumBytes: 0)
        let size = analyzer.directorySize(at: root.path, configuration: config, volumeRoot: volume)
        XCTAssertEqual(size.0, 2048)
    }

    func testInaccessibleDirectoryMarkedPartial() {
        let analyzer = DirectoryAnalyzer()
        let listing = analyzer.listImmediateChildren(at: "/var/root", configuration: .listing, volumeRoot: "/")
        XCTAssertTrue(listing.inaccessible || listing.partial || listing.children.isEmpty)
    }
}

final class RecommendationSafetyTests: XCTestCase {
    func testMongoDataNeverGetsCleanupCommand() {
        let recs = RecommendationEngine.recommendationsForPaths(paths: [
            ("/opt/homebrew/var/mongodb/data", 1_000_000, "Mongo", .appData),
        ])
        XCTAssertTrue(recs.isEmpty)
    }

    func testHighRiskInspectionOnlySkipsCleanupInUIContract() {
        let item = DetectedDeveloperItem(
            path: NSHomeDirectory() + "/Library/Developer/Xcode/Archives",
            title: "Archives",
            category: .userContent,
            ruleID: "xcode-archives",
            measuredBytes: 1_000_000,
            accessible: true
        )
        let recs = RecommendationEngine.recommendations(from: [item])
        XCTAssertEqual(recs.first?.cleanupCommand, nil)
        XCTAssertNotNil(recs.first?.reclaimableNote)
    }
}
