import Foundation

public struct DeveloperPathRule: Sendable {
    public var id: String
    public var title: String
    public var relativePaths: [String]
    public var category: StorageCategory
    public var risk: StorageRisk
    public var isRegenerable: Bool
    public var explanation: String
    public var cleanupCommandID: String?
    public var prerequisites: String?
    public var inspectionOnly: Bool

    public init(
        id: String,
        title: String,
        relativePaths: [String],
        category: StorageCategory,
        risk: StorageRisk,
        isRegenerable: Bool,
        explanation: String,
        cleanupCommandID: String? = nil,
        prerequisites: String? = nil,
        inspectionOnly: Bool
    ) {
        self.id = id
        self.title = title
        self.relativePaths = relativePaths
        self.category = category
        self.risk = risk
        self.isRegenerable = isRegenerable
        self.explanation = explanation
        self.cleanupCommandID = cleanupCommandID
        self.prerequisites = prerequisites
        self.inspectionOnly = inspectionOnly
    }
}

public enum DeveloperPathRules {
    public static func rules(home: String = NSHomeDirectory()) -> [DeveloperPathRule] {
        let library = "\(home)/Library"
        let rules: [DeveloperPathRule] = [
            DeveloperPathRule(
                id: "xcode-derived-data",
                title: "Xcode DerivedData",
                relativePaths: ["\(library)/Developer/Xcode/DerivedData"],
                category: .cache,
                risk: .moderate,
                isRegenerable: true,
                explanation: "Intermediate build products. Xcode can recreate them on the next build.",
                cleanupCommandID: nil,
                prerequisites: "Quit Xcode if you delete this manually in Finder.",
                inspectionOnly: false
            ),
            DeveloperPathRule(
                id: "xcode-device-support",
                title: "Xcode iOS DeviceSupport",
                relativePaths: ["\(library)/Developer/Xcode/iOS DeviceSupport"],
                category: .appData,
                risk: .high,
                isRegenerable: true,
                explanation: "Symbols for devices you have attached. Old versions can be large.",
                prerequisites: "Removing old versions may force Xcode to re-copy support files.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "xcode-archives",
                title: "Xcode Archives",
                relativePaths: ["\(library)/Developer/Xcode/Archives"],
                category: .userContent,
                risk: .high,
                isRegenerable: false,
                explanation: "Archived builds you created in Xcode.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "core-simulator",
                title: "Simulator data",
                relativePaths: ["\(library)/Developer/CoreSimulator"],
                category: .appData,
                risk: .high,
                isRegenerable: true,
                explanation: "Simulator devices, runtimes, and app data.",
                cleanupCommandID: "simctl-unavailable",
                prerequisites: "Quit Simulator before maintenance.",
                inspectionOnly: false
            ),
            DeveloperPathRule(
                id: "spm-cache",
                title: "Swift Package Manager caches",
                relativePaths: ["\(library)/Caches/org.swift.swiftpm", "\(library)/Developer/Xcode/DerivedData/SourcePackages"],
                category: .cache,
                risk: .moderate,
                isRegenerable: true,
                explanation: "Downloaded packages and build intermediates.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "npm-cache",
                title: "npm cache",
                relativePaths: ["\(home)/.npm"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "Downloaded npm packages. npm can refill this cache.",
                cleanupCommandID: "npm-cache-clean",
                inspectionOnly: false
            ),
            DeveloperPathRule(
                id: "pnpm-store",
                title: "pnpm store",
                relativePaths: ["\(library)/pnpm/store", "\(home)/.local/share/pnpm"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "pnpm content-addressable store.",
                cleanupCommandID: "pnpm-store-prune",
                inspectionOnly: false
            ),
            DeveloperPathRule(
                id: "yarn-cache",
                title: "Yarn cache",
                relativePaths: ["\(library)/Caches/Yarn"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "Yarn downloaded packages.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "gradle-cache",
                title: "Gradle cache",
                relativePaths: ["\(home)/.gradle/caches"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "Gradle dependency cache.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "pip-cache",
                title: "pip cache",
                relativePaths: ["\(library)/Caches/pip"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "Downloaded Python wheels.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "uv-cache",
                title: "uv cache",
                relativePaths: ["\(home)/.cache/uv", "\(library)/Caches/uv"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "uv package cache. Location may differ if configured.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "mongodb-binaries",
                title: "MongoDB binaries cache",
                relativePaths: ["\(home)/.cache/mongodb-binaries"],
                category: .cache,
                risk: .moderate,
                isRegenerable: true,
                explanation: "Cached MongoDB server binaries used by tools.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "homebrew-cache",
                title: "Homebrew cache",
                relativePaths: ["\(library)/Caches/Homebrew"],
                category: .cache,
                risk: .low,
                isRegenerable: true,
                explanation: "Downloaded bottles.",
                cleanupCommandID: "brew-cleanup",
                inspectionOnly: false
            ),
            DeveloperPathRule(
                id: "docker-data",
                title: "Docker data",
                relativePaths: ["\(library)/Containers/com.docker.docker/Data"],
                category: .appData,
                risk: .high,
                isRegenerable: false,
                explanation: "Images, containers, and volumes.",
                cleanupCommandID: "docker-system-df",
                prerequisites: "Quit Docker Desktop before deletion.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "cursor-logs",
                title: "Cursor logs",
                relativePaths: ["\(library)/Application Support/Cursor/logs"],
                category: .cache,
                risk: .moderate,
                isRegenerable: true,
                explanation: "Log files only. Not the full Cursor application data folder.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "cursor-cache",
                title: "Cursor cache",
                relativePaths: ["\(library)/Application Support/Cursor/Cache", "\(library)/Application Support/Cursor/CachedData"],
                category: .cache,
                risk: .moderate,
                isRegenerable: true,
                explanation: "Cached editor data. Quit Cursor before cleanup.",
                prerequisites: "Quit Cursor.",
                inspectionOnly: true
            ),
            DeveloperPathRule(
                id: "android-sdk",
                title: "Android SDK",
                relativePaths: ["\(library)/Android/sdk", "\(home)/.android"],
                category: .dependency,
                risk: .high,
                isRegenerable: false,
                explanation: "SDK platforms and emulator components.",
                inspectionOnly: true
            ),
        ]
        return rules
    }

    public static let mongoDataPaths: Set<String> = [
        "data/db",
        "var/mongodb",
        "mongodb",
    ]
}