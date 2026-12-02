import Foundation

public enum StorageCategory: String, Codable, Sendable, CaseIterable {
    case cache
    case dependency
    case appData
    case userContent
    case buildArtifact
    case unknown
    case systemManaged
}

public enum StorageRisk: String, Codable, Sendable, Comparable {
    case low
    case moderate
    case high
    case protected
    case unknown

    private var sortOrder: Int {
        switch self {
        case .low: 0
        case .moderate: 1
        case .high: 2
        case .unknown: 3
        case .protected: 4
        }
    }

    public static func < (lhs: StorageRisk, rhs: StorageRisk) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }
}

public enum ScanMode: String, Codable, Sendable {
    case quick
    case deep
}

public enum ScanCompleteness: String, Codable, Sendable {
    case complete
    case partial
    case cancelled
}

public struct StorageLocation: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var path: String
    public var displayName: String
    public var category: StorageCategory
    public var measuredBytes: Int64
    public var accessible: Bool
    public var ruleID: String?
    public var isCustomRoot: Bool

    public init(
        id: String,
        path: String,
        displayName: String,
        category: StorageCategory,
        measuredBytes: Int64,
        accessible: Bool,
        ruleID: String? = nil,
        isCustomRoot: Bool = false
    ) {
        self.id = id
        self.path = path
        self.displayName = displayName
        self.category = category
        self.measuredBytes = measuredBytes
        self.accessible = accessible
        self.ruleID = ruleID
        self.isCustomRoot = isCustomRoot
    }
}

public struct StorageRecommendation: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var path: String
    public var title: String
    public var category: StorageCategory
    public var measuredBytes: Int64
    public var explanation: String
    public var risk: StorageRisk
    public var isRegenerable: Bool
    public var inspectionCommand: String?
    public var cleanupCommand: String?
    public var cleanupConsequences: String?
    public var prerequisites: String?
    public var reclaimableNote: String?

    public init(
        id: String,
        path: String,
        title: String,
        category: StorageCategory,
        measuredBytes: Int64,
        explanation: String,
        risk: StorageRisk,
        isRegenerable: Bool,
        inspectionCommand: String? = nil,
        cleanupCommand: String? = nil,
        cleanupConsequences: String? = nil,
        prerequisites: String? = nil,
        reclaimableNote: String? = nil
    ) {
        self.id = id
        self.path = path
        self.title = title
        self.category = category
        self.measuredBytes = measuredBytes
        self.explanation = explanation
        self.risk = risk
        self.isRegenerable = isRegenerable
        self.inspectionCommand = inspectionCommand
        self.cleanupCommand = cleanupCommand
        self.cleanupConsequences = cleanupConsequences
        self.prerequisites = prerequisites
        self.reclaimableNote = reclaimableNote
    }
}

public struct DirectoryChild: Identifiable, Sendable, Equatable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var measuredBytes: Int64
    public var isDirectory: Bool
    public var partial: Bool

    public init(name: String, path: String, measuredBytes: Int64, isDirectory: Bool, partial: Bool) {
        self.name = name
        self.path = path
        self.measuredBytes = measuredBytes
        self.isDirectory = isDirectory
        self.partial = partial
    }
}

public struct DirectoryListing: Sendable, Equatable {
    public var path: String
    public var measuredBytes: Int64
    public var children: [DirectoryChild]
    public var partial: Bool
    public var inaccessible: Bool

    public init(path: String, measuredBytes: Int64, children: [DirectoryChild], partial: Bool, inaccessible: Bool) {
        self.path = path
        self.measuredBytes = measuredBytes
        self.children = children
        self.partial = partial
        self.inaccessible = inaccessible
    }
}

public struct StorageScanProgress: Sendable, Equatable {
    public var phase: String
    public var completedSteps: Int
    public var totalSteps: Int

    public init(phase: String, completedSteps: Int, totalSteps: Int) {
        self.phase = phase
        self.completedSteps = completedSteps
        self.totalSteps = totalSteps
    }
}

public struct StorageScanResult: Codable, Sendable, Equatable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date
    public var mode: ScanMode
    public var completeness: ScanCompleteness
    public var diskFreeBytes: Int64
    public var locations: [StorageLocation]
    public var recommendations: [StorageRecommendation]
    public var scannedPaths: [String]

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        mode: ScanMode,
        completeness: ScanCompleteness,
        diskFreeBytes: Int64,
        locations: [StorageLocation],
        recommendations: [StorageRecommendation],
        scannedPaths: [String]
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.mode = mode
        self.completeness = completeness
        self.diskFreeBytes = diskFreeBytes
        self.locations = locations
        self.recommendations = recommendations
        self.scannedPaths = scannedPaths
    }
}

public struct StorageHistoryEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var recordedAt: Date
    public var diskFreeBytes: Int64
    public var mode: ScanMode
    public var completeness: ScanCompleteness
    public var categoryTotals: [String: Int64]
    public var locationSizes: [String: Int64]

    public init(
        id: UUID,
        recordedAt: Date,
        diskFreeBytes: Int64,
        mode: ScanMode,
        completeness: ScanCompleteness,
        categoryTotals: [String: Int64],
        locationSizes: [String: Int64]
    ) {
        self.id = id
        self.recordedAt = recordedAt
        self.diskFreeBytes = diskFreeBytes
        self.mode = mode
        self.completeness = completeness
        self.categoryTotals = categoryTotals
        self.locationSizes = locationSizes
    }
}

public struct StorageGrowthRow: Identifiable, Sendable, Equatable {
    public var id: String { path }
    public var path: String
    public var previousBytes: Int64
    public var currentBytes: Int64
    public var previousDate: Date
    public var currentDate: Date

    public var deltaBytes: Int64 { currentBytes - previousBytes }

    public init(path: String, previousBytes: Int64, currentBytes: Int64, previousDate: Date, currentDate: Date) {
        self.path = path
        self.previousBytes = previousBytes
        self.currentBytes = currentBytes
        self.previousDate = previousDate
        self.currentDate = currentDate
    }
}

public enum CommandLibraryCategory: String, Codable, Sendable, CaseIterable {
    case storageInspection
    case developerDiagnostics
    case cacheMaintenance
    case systemDiagnostics
    case storageVerification
}

public struct CommandDefinition: Identifiable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var command: String
    public var category: CommandLibraryCategory
    public var purpose: String
    public var explanation: String
    public var risk: StorageRisk
    public var prerequisites: String?
    public var expectedOutput: String
    public var consequences: String?

    public init(
        id: String,
        title: String,
        command: String,
        category: CommandLibraryCategory,
        purpose: String,
        explanation: String,
        risk: StorageRisk,
        prerequisites: String? = nil,
        expectedOutput: String,
        consequences: String? = nil
    ) {
        self.id = id
        self.title = title
        self.command = command
        self.category = category
        self.purpose = purpose
        self.explanation = explanation
        self.risk = risk
        self.prerequisites = prerequisites
        self.expectedOutput = expectedOutput
        self.consequences = consequences
    }
}