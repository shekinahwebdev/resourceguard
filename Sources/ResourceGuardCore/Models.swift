import Foundation

public enum SystemHealth: Int, Comparable, Sendable {
    case healthy = 0
    case warning = 1
    case critical = 2

    public static func < (lhs: SystemHealth, rhs: SystemHealth) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .healthy: "Looks stable"
        case .warning: "Needs attention"
        case .critical: "Save your work"
        }
    }
}

public enum MemoryPressureLevel: Int, Comparable, Sendable {
    case unknown = 0
    case normal = 1
    case warning = 2
    case urgent = 4
    case critical = 8

    public static func < (lhs: MemoryPressureLevel, rhs: MemoryPressureLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .unknown: "Unavailable"
        case .normal: "Normal"
        case .warning: "Warning"
        case .urgent: "Urgent"
        case .critical: "Critical"
        }
    }

    public static func fromKernelLevel(_ level: Int32) -> MemoryPressureLevel {
        switch level {
        case 1: .normal
        case 2: .warning
        case 4: .urgent
        case 8: .critical
        default:
            level > 8 ? .critical : .unknown
        }
    }
}

public enum ProcessKind: String, Sendable, Equatable {
    case application
    case browser
    case developmentServer
    case simulator
    case other
}

public struct DiskStatus: Equatable, Sendable {
    public var availableBytes: Int64
    public var totalBytes: Int64
    public var usedBytes: Int64

    public init(availableBytes: Int64, totalBytes: Int64, usedBytes: Int64) {
        self.availableBytes = availableBytes
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
    }
}

public struct MemoryStatus: Equatable, Sendable {
    public var totalBytes: UInt64
    public var usedBytes: UInt64
    public var compressedBytes: UInt64
    public var swapUsedBytes: UInt64
    public var swapTotalBytes: UInt64
    public var pressure: MemoryPressureLevel

    public init(
        totalBytes: UInt64,
        usedBytes: UInt64,
        compressedBytes: UInt64,
        swapUsedBytes: UInt64,
        swapTotalBytes: UInt64,
        pressure: MemoryPressureLevel
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.compressedBytes = compressedBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressure = pressure
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(usedBytes) / Double(totalBytes))
    }
}

public struct CPUStatus: Equatable, Sendable {
    public var usageFraction: Double
    public var isValid: Bool

    public init(usageFraction: Double, isValid: Bool) {
        self.usageFraction = usageFraction
        self.isValid = isValid
    }
}

public struct AppUsage: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var bundleIdentifier: String?
    public var pid: Int32
    public var memoryBytes: UInt64
    /// Share of a single CPU core since the previous sample. Nil until a second sample exists.
    public var cpuFractionOfOneCore: Double?
    public var kind: ProcessKind
    public var canRequestQuit: Bool

    public init(
        id: String,
        name: String,
        bundleIdentifier: String?,
        pid: Int32,
        memoryBytes: UInt64,
        cpuFractionOfOneCore: Double?,
        kind: ProcessKind,
        canRequestQuit: Bool
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.pid = pid
        self.memoryBytes = memoryBytes
        self.cpuFractionOfOneCore = cpuFractionOfOneCore
        self.kind = kind
        self.canRequestQuit = canRequestQuit
    }
}

public struct ResourceSnapshot: Equatable, Sendable {
    public var capturedAt: Date
    public var disk: DiskStatus
    public var memory: MemoryStatus
    public var cpu: CPUStatus
    public var applications: [AppUsage]
    public var selfUsage: AppUsage?
    public var sampleDuration: TimeInterval
    public var frontmostPID: Int32?

    public init(
        capturedAt: Date,
        disk: DiskStatus,
        memory: MemoryStatus,
        cpu: CPUStatus,
        applications: [AppUsage],
        selfUsage: AppUsage?,
        sampleDuration: TimeInterval,
        frontmostPID: Int32?
    ) {
        self.capturedAt = capturedAt
        self.disk = disk
        self.memory = memory
        self.cpu = cpu
        self.applications = applications
        self.selfUsage = selfUsage
        self.sampleDuration = sampleDuration
        self.frontmostPID = frontmostPID
    }
}

public struct KnownApp: Equatable, Sendable {
    public var name: String
    public var bundleIdentifier: String?
    public var pid: Int32
    public var bundlePath: String
    public var isRegular: Bool

    public init(
        name: String,
        bundleIdentifier: String?,
        pid: Int32,
        bundlePath: String,
        isRegular: Bool
    ) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.pid = pid
        self.bundlePath = bundlePath
        self.isRegular = isRegular
    }
}

public struct AlertThresholds: Equatable, Sendable {
    public var diskWarningBytes: Int64
    public var diskCriticalBytes: Int64
    public var cpuWarningFraction: Double
    public var sustainedSamples: Int
    public var swapHighlightBytes: Int64
    public var cooldown: TimeInterval

    public init(
        diskWarningBytes: Int64,
        diskCriticalBytes: Int64,
        cpuWarningFraction: Double,
        sustainedSamples: Int,
        swapHighlightBytes: Int64,
        cooldown: TimeInterval
    ) {
        self.diskWarningBytes = diskWarningBytes
        self.diskCriticalBytes = diskCriticalBytes
        self.cpuWarningFraction = cpuWarningFraction
        self.sustainedSamples = max(1, sustainedSamples)
        self.swapHighlightBytes = swapHighlightBytes
        self.cooldown = cooldown
    }
}

public enum AlertKind: String, Sendable, Equatable, CaseIterable {
    case diskWarning
    case diskCritical
    case cpuSustained
    case memoryPressureWarning
    case memoryPressureCritical
}

public enum AlertSeverity: Sendable, Equatable {
    case warning
    case critical
}

public struct ResourceAlert: Equatable, Sendable {
    public var kind: AlertKind
    public var severity: AlertSeverity
    public var title: String
    public var body: String

    public init(kind: AlertKind, severity: AlertSeverity, title: String, body: String) {
        self.kind = kind
        self.severity = severity
        self.title = title
        self.body = body
    }
}

public struct Recommendation: Identifiable, Equatable, Sendable {
    public var id: String
    public var message: String

    public init(id: String, message: String) {
        self.id = id
        self.message = message
    }
}

public enum Format {
    public static func bytes(_ value: Int64, style: ByteCountFormatter.CountStyle = .decimal) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = style
        formatter.includesActualByteCount = false
        return formatter.string(fromByteCount: max(0, value))
    }

    public static func bytes(_ value: UInt64, style: ByteCountFormatter.CountStyle = .decimal) -> String {
        bytes(Int64(clamping: value), style: style)
    }

    /// Matches Activity Monitor, which labels memory in GB using 1024-based units.
    public static func memory(_ value: UInt64) -> String {
        bytes(value, style: .memory)
    }

    /// Matches System Settings, which reports disk space in decimal GB.
    public static func disk(_ value: Int64) -> String {
        bytes(value, style: .decimal)
    }

    public static func percent(_ fraction: Double) -> String {
        let rounded = Int((fraction * 100).rounded())
        return "\(rounded)%"
    }

    public static func gigabytes(_ bytes: Int64) -> Double {
        Double(bytes) / 1_000_000_000
    }
}
