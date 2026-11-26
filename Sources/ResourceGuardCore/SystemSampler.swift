import Darwin
import Foundation

@_silgen_name("proc_listpids")
private func proc_listpids(
    _ type: UInt32,
    _ typeinfo: UInt32,
    _ buffer: UnsafeMutableRawPointer?,
    _ buffersize: Int32
) -> Int32

@_silgen_name("proc_pidinfo")
private func proc_pidinfo(
    _ pid: Int32,
    _ flavor: Int32,
    _ arg: UInt64,
    _ buffer: UnsafeMutableRawPointer?,
    _ buffersize: Int32
) -> Int32

@_silgen_name("proc_name")
private func proc_name(
    _ pid: Int32,
    _ buffer: UnsafeMutableRawPointer?,
    _ buffersize: UInt32
) -> Int32

@_silgen_name("proc_pidpath")
private func proc_pidpath(
    _ pid: Int32,
    _ buffer: UnsafeMutableRawPointer?,
    _ buffersize: UInt32
) -> Int32

@_silgen_name("proc_pid_rusage")
private func proc_pid_rusage(
    _ pid: Int32,
    _ flavor: Int32,
    _ buffer: UnsafeMutableRawPointer?
) -> Int32

@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func responsibility_get_pid_responsible_for_pid(_ pid: Int32) -> Int32

private let procAllPIDs: UInt32 = 1
private let procPIDTaskInfo: Int32 = 4
private let rusageInfoV4: Int32 = 4
private let rusageFootprintOffset = 72
private let rusageUserTimeOffset = 16
private let rusageSystemTimeOffset = 24
private let rusageBufferSize = 512

private struct ProcTaskInfo {
    var virtualSize: UInt64 = 0
    var residentSize: UInt64 = 0
    var totalUser: UInt64 = 0
    var totalSystem: UInt64 = 0
    var threadsUser: UInt64 = 0
    var threadsSystem: UInt64 = 0
    var policy: Int32 = 0
    var faults: Int32 = 0
    var pageins: Int32 = 0
    var cowFaults: Int32 = 0
    var messagesSent: Int32 = 0
    var messagesReceived: Int32 = 0
    var syscallsMach: Int32 = 0
    var syscallsUnix: Int32 = 0
    var contextSwitches: Int32 = 0
    var threadCount: Int32 = 0
    var runningThreads: Int32 = 0
    var priority: Int32 = 0
}

private struct CPUTicks {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    func busyFraction(since previous: CPUTicks) -> Double {
        let totalDelta = wrappingDelta(user, previous.user)
            + wrappingDelta(system, previous.system)
            + wrappingDelta(idle, previous.idle)
            + wrappingDelta(nice, previous.nice)
        let idleDelta = wrappingDelta(idle, previous.idle)
        guard totalDelta > 0 else { return 0 }
        let busy = totalDelta > idleDelta ? totalDelta - idleDelta : 0
        return min(1, Double(busy) / Double(totalDelta))
    }
}

private func wrappingDelta(_ current: UInt32, _ previous: UInt32) -> UInt64 {
    UInt64(current &- previous)
}

public enum ProcessLookup {
    public static func name(pid: Int32) -> String? {
        readProcessName(pid)
    }

    public static func path(pid: Int32) -> String? {
        readProcessPath(pid)
    }
}

public final class SystemSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var previousCPU: CPUTicks?
    private var previousCPUFraction: Double?
    private var previousProcessCPU: [Int32: UInt64] = [:]
    private var previousSampleDate: Date?

    public init() {}

    public func capture(
        knownApps: [KnownApp],
        frontmostPID: Int32?,
        selfPID: Int32,
        now: Date = Date()
    ) -> ResourceSnapshot {
        lock.lock()
        defer { lock.unlock() }

        let started = Date()
        let disk = readDisk()
        let memory = readMemory()
        let ticks = readCPUTicks()
        let wall = previousSampleDate.map { now.timeIntervalSince($0) }
        let cpu = consumeCPUSample(ticks: ticks, wall: wall)
        let applications = readApplications(
            knownApps: knownApps,
            selfPID: selfPID,
            wall: wall
        )
        if wall == nil || (wall ?? 0) >= 0.4 {
            previousSampleDate = now
        }
        let selfUsage = applications.selfUsage
        let duration = Date().timeIntervalSince(started)

        return ResourceSnapshot(
            capturedAt: now,
            disk: disk,
            memory: memory,
            cpu: cpu,
            applications: applications.apps,
            selfUsage: selfUsage,
            sampleDuration: duration,
            frontmostPID: frontmostPID
        )
    }

    private func consumeCPUSample(ticks: CPUTicks?, wall: TimeInterval?) -> CPUStatus {
        guard let ticks else {
            return CPUStatus(usageFraction: previousCPUFraction ?? 0, isValid: false)
        }
        guard let previous = previousCPU, let wall, wall >= 0.4 else {
            if previousCPU == nil {
                previousCPU = ticks
            }
            if let previousCPUFraction {
                return CPUStatus(usageFraction: previousCPUFraction, isValid: true)
            }
            return CPUStatus(usageFraction: 0, isValid: false)
        }
        let fraction = ticks.busyFraction(since: previous)
        previousCPU = ticks
        previousCPUFraction = fraction
        return CPUStatus(usageFraction: fraction, isValid: true)
    }

    private func readApplications(
        knownApps: [KnownApp],
        selfPID: Int32,
        wall: TimeInterval?
    ) -> (apps: [AppUsage], selfUsage: AppUsage?) {
        var knownByPath: [String: KnownApp] = [:]
        var knownByPID: [Int32: KnownApp] = [:]
        for app in knownApps where !app.bundlePath.isEmpty {
            knownByPath[app.bundlePath] = app
            knownByPID[app.pid] = app
        }
        let knownPIDs = Set(knownByPID.keys)
        let elapsed = wall ?? 0
        let canComputeCPU = elapsed >= 0.4
        let wallNanos = elapsed * 1_000_000_000

        struct Accrual {
            var name: String
            var bundleIdentifier: String?
            var pid: Int32
            var memory: UInt64 = 0
            var cpu: Double = 0
            var cpuKnown = false
            var kind: ProcessKind
            var containsSelf = false
        }

        var groups: [String: Accrual] = [:]
        var nextCPU: [Int32: UInt64] = [:]
        let pids = listPIDs()

        for pid in pids {
            guard let usage = readUsage(pid: pid) else { continue }
            nextCPU[pid] = usage.cpuNanos
            let name = readProcessName(pid) ?? "Process \(pid)"
            let path = readProcessPath(pid) ?? ""
            let include = usage.footprint >= 1_000_000
                || pid == selfPID
                || knownPIDs.contains(pid)
                || isDevelopmentServer(name: name, path: path)
                || isSimulatorPath(path)
            guard include else { continue }
            // A homebrew/user server should stay individually stoppable, even when Terminal owns it.
            let directBundle = appBundlePath(path)
            let standaloneServer = directBundle == nil && isDevelopmentServer(name: name, path: path)
            let bundlePath = standaloneServer ? nil : owningBundle(
                pid: pid,
                path: path,
                knownByPID: knownByPID
            )
            let known = bundlePath.flatMap { knownByPath[$0] }

            let key = bundlePath.map { "app:\($0)" } ?? "pid:\(pid)"
            let kind = classify(
                name: known?.name ?? name,
                bundleIdentifier: known?.bundleIdentifier,
                path: path,
                bundlePath: bundlePath,
                isRegular: known?.isRegular ?? false
            )
            var group = groups[key] ?? Accrual(
                name: known?.name ?? displayName(name: name, path: path, bundlePath: bundlePath),
                bundleIdentifier: known?.bundleIdentifier,
                pid: known?.pid ?? pid,
                kind: kind
            )
            if let known {
                group.name = known.name
                group.bundleIdentifier = known.bundleIdentifier
                group.pid = known.pid
                group.kind = kind
            } else if let bundlePath, isMainExecutable(path: path, bundlePath: bundlePath) {
                group.name = displayName(name: name, path: path, bundlePath: bundlePath)
                group.pid = pid
                group.kind = kind
            }
            group.memory += usage.footprint
            if pid == selfPID {
                group.containsSelf = true
            }
            if canComputeCPU, let previous = previousProcessCPU[pid], usage.cpuNanos >= previous {
                group.cpu += Double(usage.cpuNanos - previous) / wallNanos
                group.cpuKnown = true
            }
            groups[key] = group
        }

        let helperSuffix = " Helper"
        var merges: [(helper: String, owner: String)] = []
        for (key, group) in groups {
            guard key.hasPrefix("pid:"), let range = group.name.range(of: helperSuffix) else { continue }
            let ownerName = String(group.name[..<range.lowerBound])
            guard let ownerKey = groups.first(where: { $0.key != key && $0.value.name == ownerName })?.key else { continue }
            merges.append((key, ownerKey))
        }
        for merge in merges {
            guard let helper = groups[merge.helper], var owner = groups[merge.owner] else { continue }
            owner.memory += helper.memory
            if helper.cpuKnown {
                owner.cpu += helper.cpu
                owner.cpuKnown = true
            }
            groups[merge.owner] = owner
            groups.removeValue(forKey: merge.helper)
        }

        if canComputeCPU || wall == nil {
            previousProcessCPU = nextCPU
        }

        let coreCap = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
        var apps: [AppUsage] = []
        var selfUsage: AppUsage?
        for (key, group) in groups {
            let cpu = group.cpuKnown ? min(coreCap, max(0, group.cpu)) : nil
            let usage = AppUsage(
                id: key,
                name: group.name,
                bundleIdentifier: group.bundleIdentifier,
                pid: group.pid,
                memoryBytes: group.memory,
                cpuFractionOfOneCore: cpu,
                kind: group.kind,
                canRequestQuit: QuitPolicy.allowsQuit(
                    bundleIdentifier: group.bundleIdentifier,
                    pid: group.pid,
                    selfPID: selfPID,
                    kind: group.kind
                )
            )
            if group.containsSelf {
                selfUsage = usage
            } else {
                apps.append(usage)
            }
        }

        apps.sort { lhs, rhs in
            if lhs.memoryBytes == rhs.memoryBytes {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            return lhs.memoryBytes > rhs.memoryBytes
        }

        let top = Array(apps.prefix(8))
        let extras = apps.filter { app in
            (app.kind == .developmentServer || app.kind == .simulator)
                && !top.contains(where: { $0.id == app.id })
        }
        return (top + extras, selfUsage)
    }
}

private struct ProcessUsage {
    var footprint: UInt64
    var cpuNanos: UInt64
}

private func readUsage(pid: Int32) -> ProcessUsage? {
    if let rusage = readRUsage(pid) {
        return rusage
    }
    return readTaskUsage(pid)
}

private func readRUsage(_ pid: Int32) -> ProcessUsage? {
    var buffer = [UInt8](repeating: 0, count: rusageBufferSize)
    let result = buffer.withUnsafeMutableBytes { raw -> Int32 in
        guard let base = raw.baseAddress else { return -1 }
        return proc_pid_rusage(pid, rusageInfoV4, base)
    }
    guard result == 0 else { return nil }
    let footprint = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: rusageFootprintOffset, as: UInt64.self) }
    let user = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: rusageUserTimeOffset, as: UInt64.self) }
    let system = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: rusageSystemTimeOffset, as: UInt64.self) }
    guard footprint > 0 || user > 0 || system > 0 else { return nil }
    return ProcessUsage(footprint: footprint, cpuNanos: user &+ system)
}

private func readTaskUsage(_ pid: Int32) -> ProcessUsage? {
    var info = ProcTaskInfo()
    let written = withUnsafeMutablePointer(to: &info) { pointer -> Int32 in
        proc_pidinfo(pid, procPIDTaskInfo, 0, pointer, Int32(MemoryLayout<ProcTaskInfo>.size))
    }
    guard written >= MemoryLayout<ProcTaskInfo>.size else { return nil }
    return ProcessUsage(footprint: info.residentSize, cpuNanos: info.totalUser &+ info.totalSystem)
}

private func listPIDs() -> [Int32] {
    let initial = proc_listpids(procAllPIDs, 0, nil, 0)
    guard initial > 0 else { return [] }
    let count = Int(initial) / MemoryLayout<Int32>.size + 64
    var buffer = [Int32](repeating: 0, count: count)
    let written = buffer.withUnsafeMutableBytes { raw -> Int32 in
        proc_listpids(procAllPIDs, 0, raw.baseAddress, Int32(raw.count))
    }
    guard written > 0 else { return [] }
    let pidCount = min(buffer.count, Int(written) / MemoryLayout<Int32>.size)
    return Array(buffer.prefix(pidCount)).filter { $0 > 0 }
}

private func readProcessName(_ pid: Int32) -> String? {
    var buffer = [UInt8](repeating: 0, count: 256)
    let written = buffer.withUnsafeMutableBytes { raw -> Int32 in
        proc_name(pid, raw.baseAddress, UInt32(raw.count))
    }
    guard written > 0 else { return nil }
    return buffer.withUnsafeBytes { raw in
        let text = String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        return text.isEmpty ? nil : text
    }
}

private func readProcessPath(_ pid: Int32) -> String? {
    var buffer = [UInt8](repeating: 0, count: 4096)
    let written = buffer.withUnsafeMutableBytes { raw -> Int32 in
        proc_pidpath(pid, raw.baseAddress, UInt32(raw.count))
    }
    guard written > 0 else { return nil }
    return buffer.withUnsafeBytes { raw in
        let text = String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        return text.isEmpty ? nil : text
    }
}

private func readDisk() -> DiskStatus {
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let keys: Set<URLResourceKey> = [
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeAvailableCapacityKey,
        .volumeTotalCapacityKey
    ]
    let values = try? home.resourceValues(forKeys: keys)
    let available = values?.volumeAvailableCapacityForImportantUsage
        ?? values?.volumeAvailableCapacity.map(Int64.init)
        ?? 0
    let total = Int64(values?.volumeTotalCapacity ?? 0)
    let used = total > available ? total - available : 0
    return DiskStatus(availableBytes: max(0, available), totalBytes: max(0, total), usedBytes: used)
}

private func readMemory() -> MemoryStatus {
    let total = ProcessInfo.processInfo.physicalMemory
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(
        MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
    )
    let result = withUnsafeMutablePointer(to: &stats) { pointer -> kern_return_t in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
            host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
        }
    }

    let pageSize = UInt64(getpagesize())
    var used: UInt64 = 0
    var compressed: UInt64 = 0
    if result == KERN_SUCCESS {
        let appPages = stats.internal_page_count > stats.purgeable_count
            ? UInt64(stats.internal_page_count - stats.purgeable_count)
            : 0
        let wired = UInt64(stats.wire_count)
        let compressor = UInt64(stats.compressor_page_count)
        used = min(total, (appPages + wired + compressor) * pageSize)
        compressed = min(total, compressor * pageSize)
    }

    let swap = readSwap()
    return MemoryStatus(
        totalBytes: total,
        usedBytes: used,
        compressedBytes: compressed,
        swapUsedBytes: swap.used,
        swapTotalBytes: swap.total,
        pressure: readPressure()
    )
}

private func readPressure() -> MemoryPressureLevel {
    var level: Int32 = 0
    var size = MemoryLayout<Int32>.size
    let result = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
    guard result == 0 else { return .unknown }
    return MemoryPressureLevel.fromKernelLevel(level)
}

private func readSwap() -> (used: UInt64, total: UInt64) {
    var swap = SwapUsage()
    var size = MemoryLayout<SwapUsage>.stride
    let result = withUnsafeMutablePointer(to: &swap) { pointer -> Int32 in
        sysctlbyname("vm.swapusage", pointer, &size, nil, 0)
    }
    guard result == 0 else { return (0, 0) }
    return (swap.used, swap.total)
}

private struct SwapUsage {
    var total: UInt64 = 0
    var available: UInt64 = 0
    var used: UInt64 = 0
    var pageSize: UInt32 = 0
    var encrypted: UInt32 = 0
}

private func readCPUTicks() -> CPUTicks? {
    var cpuCount: natural_t = 0
    var info: processor_info_array_t?
    var infoCount: mach_msg_type_number_t = 0
    let result = host_processor_info(
        mach_host_self(),
        PROCESSOR_CPU_LOAD_INFO,
        &cpuCount,
        &info,
        &infoCount
    )
    guard result == KERN_SUCCESS, let info else { return nil }
    defer {
        let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), size)
    }

    let states = max(Int(CPU_STATE_MAX), 4)
    var ticks = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
    for cpu in 0..<Int(cpuCount) {
        let base = cpu * states
        guard base + Int(CPU_STATE_NICE) < Int(infoCount) else { break }
        ticks.user &+= UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
        ticks.system &+= UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
        ticks.idle &+= UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
        ticks.nice &+= UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
    }
    return ticks
}

private func owningBundle(
    pid: Int32,
    path: String,
    knownByPID: [Int32: KnownApp]
) -> String? {
    if let direct = appBundlePath(path) {
        return direct
    }
    if let known = knownByPID[pid] {
        return known.bundlePath
    }
    let responsible = responsibility_get_pid_responsible_for_pid(pid)
    if responsible > 1, responsible != pid {
        if let known = knownByPID[responsible] {
            return known.bundlePath
        }
        if let responsiblePath = readProcessPath(responsible), let bundle = appBundlePath(responsiblePath) {
            return bundle
        }
    }
    var current = pid
    var seen: Set<Int32> = [pid]
    for _ in 0..<8 {
        guard let parent = readParentPID(current), parent > 1, seen.insert(parent).inserted else {
            return nil
        }
        if let known = knownByPID[parent] {
            return known.bundlePath
        }
        if let parentPath = readProcessPath(parent), let bundle = appBundlePath(parentPath) {
            return bundle
        }
        current = parent
    }
    return nil
}

private func readParentPID(_ pid: Int32) -> Int32? {
    var buffer = [UInt8](repeating: 0, count: 256)
    let written = buffer.withUnsafeMutableBytes { raw -> Int32 in
        proc_pidinfo(pid, 3, 0, raw.baseAddress, Int32(raw.count))
    }
    guard written >= 20 else { return nil }
    let parent = buffer.withUnsafeBytes { raw in
        raw.loadUnaligned(fromByteOffset: 16, as: UInt32.self)
    }
    return parent > 0 ? Int32(parent) : nil
}

private func isMainExecutable(path: String, bundlePath: String) -> Bool {
    let marker = bundlePath + "/Contents/MacOS/"
    guard let range = path.range(of: marker) else { return false }
    return !path[range.upperBound...].contains(".app/")
}

private func appBundlePath(_ path: String) -> String? {
    guard path.contains(".app/") || path.hasSuffix(".app") else { return nil }
    var built = ""
    for part in path.split(separator: "/") where !part.isEmpty {
        built += "/" + part
        if part.hasSuffix(".app") {
            return built
        }
    }
    return nil
}

private func displayName(name: String, path: String, bundlePath: String?) -> String {
    if let bundlePath {
        return URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
    }
    if !name.isEmpty { return name }
    return URL(fileURLWithPath: path).lastPathComponent
}

private let browserBundleIDs: Set<String> = [
    "com.apple.Safari",
    "com.apple.SafariTechnologyPreview",
    "com.google.Chrome",
    "com.google.Chrome.canary",
    "com.brave.Browser",
    "company.thebrowser.Browser",
    "com.microsoft.edgemac",
    "org.mozilla.firefox",
    "org.mozilla.nightly",
    "com.operasoftware.Opera",
    "com.vivaldi.Vivaldi",
    "app.zen-browser.zen",
    "com.kagi.kagimacOS"
]

private let simulatorBundleIDs: Set<String> = [
    "com.apple.iphonesimulator",
    "com.apple.CoreSimulator.SimulatorTrampoline"
]

private let serverNames: Set<String> = [
    "node", "nodemon", "next-server", "vite", "webpack",
    "python", "python3", "ruby", "rails", "puma", "php",
    "gunicorn", "uvicorn", "deno", "bun"
]

private func classify(
    name: String,
    bundleIdentifier: String?,
    path: String,
    bundlePath: String?,
    isRegular: Bool
) -> ProcessKind {
    if let bundleIdentifier, simulatorBundleIDs.contains(bundleIdentifier) || isSimulatorPath(path) {
        return .simulator
    }
    if let bundleIdentifier, browserBundleIDs.contains(bundleIdentifier) {
        return .browser
    }
    if bundlePath == nil, isDevelopmentServer(name: name, path: path) {
        return .developmentServer
    }
    if bundlePath != nil || isRegular {
        return .application
    }
    return .other
}

private func isSimulatorPath(_ path: String) -> Bool {
    path.contains("Simulator.app") || path.contains("CoreSimulator")
}

private func isDevelopmentServer(name: String, path: String) -> Bool {
    let lowered = name.lowercased()
    let matches = serverNames.contains(lowered) || lowered.hasPrefix("python3.")
    guard matches else { return false }
    let home = NSHomeDirectory()
    return path.hasPrefix(home)
        || path.hasPrefix("/opt/homebrew")
        || path.hasPrefix("/usr/local")
        || path.hasPrefix("/opt/local")
}
