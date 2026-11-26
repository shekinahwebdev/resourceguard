import XCTest
@testable import ResourceGuardCore

final class AlertEngineTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testDiskCriticalBeatsWarningAndCooldownDoesNotBlockEscalation() {
        var engine = AlertEngine(thresholds: testThresholds())
        let warning = engine.evaluate(
            snapshot: snapshot(diskFreeGB: 8),
            now: start,
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(warning.health, .warning)
        XCTAssertEqual(warning.alerts.map(\.kind), [.diskWarning])
        engine.markDelivered([.diskWarning], at: start)

        let critical = engine.evaluate(
            snapshot: snapshot(diskFreeGB: 3),
            now: start.addingTimeInterval(60),
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(critical.health, .critical)
        XCTAssertEqual(critical.alerts.map(\.kind), [.diskCritical])
    }

    func testDiskCriticalDoesNotRepeatDuringCooldown() {
        var engine = AlertEngine(thresholds: testThresholds(cooldown: 600))
        _ = engine.evaluate(snapshot: snapshot(diskFreeGB: 3), now: start, notificationsEnabled: true, snoozedUntil: nil)
        engine.markDelivered([.diskCritical], at: start)
        let again = engine.evaluate(
            snapshot: snapshot(diskFreeGB: 3),
            now: start.addingTimeInterval(120),
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(again.health, .critical)
        XCTAssertTrue(again.alerts.isEmpty)
    }

    func testCPURequiresSustainedSamples() {
        var engine = AlertEngine(thresholds: testThresholds(sustainedSamples: 3))
        for index in 0..<2 {
            let evaluation = engine.evaluate(
                snapshot: snapshot(cpu: 0.9),
                now: start.addingTimeInterval(Double(index) * 20),
                notificationsEnabled: true,
                snoozedUntil: nil
            )
            XCTAssertEqual(evaluation.health, .healthy)
            XCTAssertTrue(evaluation.alerts.isEmpty)
        }
        let third = engine.evaluate(
            snapshot: snapshot(cpu: 0.91),
            now: start.addingTimeInterval(40),
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(third.health, .warning)
        XCTAssertEqual(third.alerts.map(\.kind), [.cpuSustained])
    }

    func testCPUSpikeResetsTheStreak() {
        var engine = AlertEngine(thresholds: testThresholds(sustainedSamples: 3))
        _ = engine.evaluate(snapshot: snapshot(cpu: 0.95), now: start, notificationsEnabled: true, snoozedUntil: nil)
        _ = engine.evaluate(snapshot: snapshot(cpu: 0.1), now: start.addingTimeInterval(20), notificationsEnabled: true, snoozedUntil: nil)
        let next = engine.evaluate(
            snapshot: snapshot(cpu: 0.95),
            now: start.addingTimeInterval(40),
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertTrue(next.alerts.isEmpty)
        XCTAssertFalse(engine.isCPUConditionSustained)
    }

    func testPressureWarningWaitsAndCriticalDoesNot() {
        var engine = AlertEngine(thresholds: testThresholds(sustainedSamples: 2))
        let firstWarning = engine.evaluate(
            snapshot: snapshot(pressure: .warning),
            now: start,
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(firstWarning.health, .warning)
        XCTAssertTrue(firstWarning.alerts.isEmpty)

        let secondWarning = engine.evaluate(
            snapshot: snapshot(pressure: .warning),
            now: start.addingTimeInterval(20),
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(secondWarning.alerts.map(\.kind), [.memoryPressureWarning])

        var urgentEngine = AlertEngine(thresholds: testThresholds(sustainedSamples: 3))
        let urgent = urgentEngine.evaluate(
            snapshot: snapshot(pressure: .urgent),
            now: start,
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(urgent.health, .critical)
        XCTAssertEqual(urgent.alerts.map(\.kind), [.memoryPressureCritical])
    }

    func testSnoozeAndDisabledNotificationsKeepTheIconHonest() {
        var engine = AlertEngine(thresholds: testThresholds())
        let snoozed = engine.evaluate(
            snapshot: snapshot(diskFreeGB: 2, pressure: .critical),
            now: start,
            notificationsEnabled: true,
            snoozedUntil: start.addingTimeInterval(3600)
        )
        XCTAssertEqual(snoozed.health, .critical)
        XCTAssertTrue(snoozed.alerts.isEmpty)

        let disabled = engine.evaluate(
            snapshot: snapshot(diskFreeGB: 2),
            now: start,
            notificationsEnabled: false,
            snoozedUntil: nil
        )
        XCTAssertEqual(disabled.health, .critical)
        XCTAssertTrue(disabled.alerts.isEmpty)
    }

    func testHighSwapChangesHealthWithoutItsOwnNotification() {
        var engine = AlertEngine(thresholds: testThresholds(swapGB: 2))
        let evaluation = engine.evaluate(
            snapshot: snapshot(swapUsedGB: 3),
            now: start,
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(evaluation.health, .warning)
        XCTAssertTrue(evaluation.alerts.isEmpty)
    }

    func testFirstCPUSampleDoesNotCount() {
        var engine = AlertEngine(thresholds: testThresholds(sustainedSamples: 2))
        let evaluation = engine.evaluate(
            snapshot: snapshot(cpu: 0.99, cpuValid: false),
            now: start,
            notificationsEnabled: true,
            snoozedUntil: nil
        )
        XCTAssertEqual(evaluation.health, .healthy)
        XCTAssertFalse(engine.isCPUConditionSustained)
    }
}

final class RecoveryAdvisorTests: XCTestCase {
    func testHealthyHasNoAdvice() {
        let advice = RecoveryAdvisor.recommendations(
            snapshot: snapshot(),
            health: .healthy,
            thresholds: testThresholds(),
            cpuIsSustained: false
        )
        XCTAssertTrue(advice.isEmpty)
    }

    func testCriticalAdviceDoesNotTakeDestructiveActions() {
        let browser = AppUsage(
            id: "chrome",
            name: "Google Chrome",
            bundleIdentifier: "com.google.Chrome",
            pid: 20,
            memoryBytes: 2_000_000_000,
            cpuFractionOfOneCore: 0.4,
            kind: .browser,
            canRequestQuit: true
        )
        let advice = RecoveryAdvisor.recommendations(
            snapshot: snapshot(diskFreeGB: 3, pressure: .critical, apps: [browser]),
            health: .critical,
            thresholds: testThresholds(),
            cpuIsSustained: false
        )
        let text = advice.map(\.message).joined(separator: " ")
        XCTAssertTrue(text.contains("Save your work now"))
        XCTAssertTrue(text.contains("will not close tabs"))
        XCTAssertTrue(text.contains("will not delete"))
        XCTAssertTrue(text.contains("never force-quits"))
        XCTAssertFalse(text.localizedCaseInsensitiveContains("force quit"))
    }

    func testFrontmostAppIsNotRecommendedForQuit() {
        let front = AppUsage(
            id: "cursor",
            name: "Cursor",
            bundleIdentifier: "com.todesktop.cursor",
            pid: 7,
            memoryBytes: 3_000_000_000,
            cpuFractionOfOneCore: 0.2,
            kind: .application,
            canRequestQuit: true
        )
        let other = AppUsage(
            id: "notes",
            name: "Notes",
            bundleIdentifier: "com.apple.Notes",
            pid: 8,
            memoryBytes: 400_000_000,
            cpuFractionOfOneCore: 0.01,
            kind: .application,
            canRequestQuit: true
        )
        var sample = snapshot(pressure: .warning, apps: [front, other])
        sample = ResourceSnapshot(
            capturedAt: sample.capturedAt,
            disk: sample.disk,
            memory: sample.memory,
            cpu: sample.cpu,
            applications: [front, other],
            selfUsage: nil,
            sampleDuration: 0.01,
            frontmostPID: 7
        )
        let advice = RecoveryAdvisor.recommendations(
            snapshot: sample,
            health: .warning,
            thresholds: testThresholds(),
            cpuIsSustained: false
        )
        let quit = advice.first { $0.id == "quit-apps" }?.message ?? ""
        XCTAssertTrue(quit.contains("Notes"))
        XCTAssertFalse(quit.contains("Cursor"))
    }

    func testQuitPolicyBlocksSystemAppsAndSelf() {
        XCTAssertFalse(QuitPolicy.allowsQuit(
            bundleIdentifier: "com.apple.finder",
            pid: 100,
            selfPID: 50,
            kind: .application
        ))
        XCTAssertFalse(QuitPolicy.allowsQuit(
            bundleIdentifier: "local.resourceguard.monitor",
            pid: 50,
            selfPID: 50,
            kind: .application
        ))
        XCTAssertFalse(QuitPolicy.allowsQuit(
            bundleIdentifier: nil,
            pid: 80,
            selfPID: 50,
            kind: .other
        ))
        XCTAssertTrue(QuitPolicy.allowsQuit(
            bundleIdentifier: "com.google.Chrome",
            pid: 80,
            selfPID: 50,
            kind: .browser
        ))
        XCTAssertTrue(QuitPolicy.allowsQuit(
            bundleIdentifier: nil,
            pid: 90,
            selfPID: 50,
            kind: .developmentServer
        ))
    }
}

final class SystemSamplerTests: XCTestCase {
    func testLiveSampleIsPlausible() throws {
        let sampler = SystemSampler()
        let selfPID = ProcessInfo.processInfo.processIdentifier
        _ = sampler.capture(knownApps: [], frontmostPID: nil, selfPID: selfPID)
        Thread.sleep(forTimeInterval: 0.6)
        let second = sampler.capture(knownApps: [], frontmostPID: nil, selfPID: selfPID)

        XCTAssertGreaterThan(second.disk.totalBytes, 1_000_000_000)
        XCTAssertGreaterThan(second.disk.availableBytes, 0)
        XCTAssertEqual(second.memory.totalBytes, ProcessInfo.processInfo.physicalMemory)
        XCTAssertGreaterThan(second.memory.usedBytes, 0)
        XCTAssertLessThanOrEqual(second.memory.usedBytes, second.memory.totalBytes)
        XCTAssertNotEqual(second.memory.pressure, .unknown)
        XCTAssertLessThan(second.memory.swapTotalBytes, 100_000_000_000_000)
        XCTAssertTrue(second.cpu.isValid)
        XCTAssertGreaterThanOrEqual(second.cpu.usageFraction, 0)
        XCTAssertLessThanOrEqual(second.cpu.usageFraction, 1)
        XCTAssertNotNil(second.selfUsage)
        XCTAssertGreaterThan(second.selfUsage?.memoryBytes ?? 0, 1_000_000)
        XCTAssertLessThan(second.selfUsage?.memoryBytes ?? 0, 2_000_000_000)
        XCTAssertLessThan(second.sampleDuration, 1.0)

        let names = second.applications.map { "\($0.name) [\($0.id)]" }
        XCTAssertFalse(names.isEmpty, "Expected to see other processes, got none")
        XCTAssertFalse(
            names.contains { $0.contains("WebKit.WebContent") },
            "WebKit helper processes should be grouped with their browser: \(names.joined(separator: " | "))"
        )
        XCTAssertFalse(
            names.contains { $0.contains("Cursor Helper") },
            "Editor helpers should be grouped with the parent app: \(names.joined(separator: " | "))"
        )
    }
}

private func testThresholds(
    sustainedSamples: Int = 3,
    cooldown: TimeInterval = 1_800,
    swapGB: Double = 2
) -> AlertThresholds {
    AlertThresholds(
        diskWarningBytes: 10_000_000_000,
        diskCriticalBytes: 5_000_000_000,
        cpuWarningFraction: 0.8,
        sustainedSamples: sustainedSamples,
        swapHighlightBytes: Int64(swapGB * 1_000_000_000),
        cooldown: cooldown
    )
}

private func snapshot(
    diskFreeGB: Double = 50,
    pressure: MemoryPressureLevel = .normal,
    cpu: Double = 0.1,
    cpuValid: Bool = true,
    swapUsedGB: Double = 0,
    apps: [AppUsage] = []
) -> ResourceSnapshot {
    let free = Int64(diskFreeGB * 1_000_000_000)
    return ResourceSnapshot(
        capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
        disk: DiskStatus(availableBytes: free, totalBytes: 250_000_000_000, usedBytes: 250_000_000_000 - free),
        memory: MemoryStatus(
            totalBytes: 8_000_000_000,
            usedBytes: 4_000_000_000,
            compressedBytes: 500_000_000,
            swapUsedBytes: UInt64(swapUsedGB * 1_000_000_000),
            swapTotalBytes: 4_000_000_000,
            pressure: pressure
        ),
        cpu: CPUStatus(usageFraction: cpu, isValid: cpuValid),
        applications: apps,
        selfUsage: nil,
        sampleDuration: 0.01,
        frontmostPID: nil
    )
}
