import AppKit
import Foundation
import Observation
import SwiftUI
import UserNotifications
import ResourceGuardCore

@MainActor
@Observable
final class AppModel {
    var snapshot: ResourceSnapshot?
    var health: SystemHealth = .healthy
    var recommendations: [Recommendation] = []
    var settings: AppSettings
    var notificationAuthorization: UNAuthorizationStatus = .notDetermined
    var loginItemState: LoginItemState
    var statusMessage: String?
    var quitTarget: AppUsage?
    var isQuitConfirmPresented = false
    var isScanningLargeFiles = false
    var largeFiles: [LargeFile] = []
    var largeFileScanStoppedEarly = false

    private var engine: AlertEngine
    private let sampler = SystemSampler()
    private let notifier = NotificationService()
    private var loopTask: Task<Void, Never>?
    private var sampling = false

    init() {
        let loaded = SettingsStore.load()
        settings = loaded
        engine = AlertEngine(thresholds: loaded.thresholds)
        loginItemState = LaunchAtLogin.current()
        notifier.install()
        loopTask = Task { await self.runLoop() }
    }

    var isSnoozed: Bool {
        guard let until = settings.snoozedUntil else { return false }
        return until > Date()
    }

    var snoozeTitle: String {
        guard isSnoozed, let until = settings.snoozedUntil else { return "Snooze" }
        return "Snoozed until \(until.formatted(date: .omitted, time: .shortened))"
    }

    func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { newValue in
                let previousInterval = self.settings.intervalSeconds
                self.settings[keyPath: keyPath] = newValue
                self.normalizeAndSave()
                if self.settings.intervalSeconds != previousInterval {
                    self.restartLoop()
                }
            }
        )
    }

    func refreshNow() {
        Task { await sampleAndApply() }
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        settings.notificationsEnabled = enabled
        normalizeAndSave()
        Task {
            if enabled {
                notificationAuthorization = await notifier.requestAuthorizationIfNeeded()
            }
        }
    }

    func sendTestNotification() async {
        notificationAuthorization = await notifier.requestAuthorizationIfNeeded()
        guard notificationAuthorization == .authorized else {
            statusMessage = "Allow notifications first, then try the test banner again."
            return
        }
        let sent = await notifier.sendTestBanner()
        statusMessage = sent
            ? "Test notification sent."
            : "Could not send the test notification."
    }

    var isPackagedApplication: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var hasCompiledIconCatalog: Bool {
        Bundle.main.url(forResource: "Assets", withExtension: "car") != nil
    }

    func snooze(for interval: TimeInterval) {
        settings.snoozedUntil = Date().addingTimeInterval(interval)
        normalizeAndSave()
        statusMessage = snoozeTitle
    }

    func snoozeUntilMorning() {
        settings.snoozedUntil = nextMorning()
        normalizeAndSave()
        statusMessage = snoozeTitle
    }

    func clearSnooze() {
        settings.snoozedUntil = nil
        normalizeAndSave()
        statusMessage = "Notifications resumed."
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItemState = LaunchAtLogin.setEnabled(enabled)
    }

    func confirmQuit(_ app: AppUsage) {
        quitTarget = app
        isQuitConfirmPresented = true
    }

    func performQuit() {
        guard let target = quitTarget else { return }
        let outcome = AppQuitter.requestQuit(target)
        switch outcome {
        case .requested:
            if target.kind == .developmentServer {
                statusMessage = "Asked \(target.name) to stop. This was not a force quit."
            } else {
                statusMessage = "Asked \(target.name) to quit. It can still prompt you to save."
            }
        case .refused:
            statusMessage = "\(target.name) did not accept the quit request."
        case .changed:
            statusMessage = "\(target.name) is no longer the same process, so nothing was stopped."
        }
        quitTarget = nil
    }

    func scanLargeFiles() {
        guard !isScanningLargeFiles else { return }
        isScanningLargeFiles = true
        largeFiles = []
        largeFileScanStoppedEarly = false
        Task {
            let scan = await Task.detached(priority: .utility) {
                LargeFileScanner.scan()
            }.value
            largeFiles = scan.files
            largeFileScanStoppedEarly = scan.stoppedEarly
            isScanningLargeFiles = false
        }
    }

    func reveal(_ file: LargeFile) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.path)])
    }

    private func normalizeAndSave() {
        settings = settings.normalized()
        SettingsStore.save(settings)
        engine.thresholds = settings.thresholds
    }

    private func restartLoop() {
        loopTask?.cancel()
        loopTask = Task { await self.runLoop() }
    }

    private func runLoop() async {
        await refreshAuthorization()
        while !Task.isCancelled {
            await sampleAndApply()
            if Task.isCancelled { break }
            let seconds = settings.intervalSeconds
            try? await Task.sleep(for: .seconds(seconds))
        }
    }

    private func refreshAuthorization() async {
        guard settings.notificationsEnabled else { return }
        notificationAuthorization = await notifier.requestAuthorizationIfNeeded()
    }

    private func sampleAndApply() async {
        guard !sampling else { return }
        sampling = true
        defer { sampling = false }

        if let until = settings.snoozedUntil, until <= Date() {
            settings.snoozedUntil = nil
            SettingsStore.save(settings)
        }

        let known = knownApps()
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let captured = await Task.detached(priority: .utility) { [sampler] in
            sampler.capture(knownApps: known, frontmostPID: frontmost, selfPID: selfPID)
        }.value

        let notificationsOn = settings.notificationsEnabled && notificationAuthorization == .authorized
        let evaluation = engine.evaluate(
            snapshot: captured,
            now: captured.capturedAt,
            notificationsEnabled: notificationsOn,
            snoozedUntil: settings.snoozedUntil
        )
        snapshot = captured
        health = evaluation.health
        recommendations = RecoveryAdvisor.recommendations(
            snapshot: captured,
            health: evaluation.health,
            thresholds: settings.thresholds,
            cpuIsSustained: engine.isCPUConditionSustained
        )

        guard !evaluation.alerts.isEmpty else { return }
        let alerts = evaluation.alerts
        let delivered = await notifier.deliver(alerts)
        if delivered {
            engine.markDelivered(alerts.map(\.kind), at: captured.capturedAt)
        }
    }

    private func knownApps() -> [KnownApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let bundleURL = app.bundleURL else { return nil }
            let name = app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
            return KnownApp(
                name: name,
                bundleIdentifier: app.bundleIdentifier,
                pid: app.processIdentifier,
                bundlePath: bundleURL.path,
                isRegular: app.activationPolicy == .regular
            )
        }
    }

    private func nextMorning() -> Date {
        let calendar = Calendar.current
        let now = Date()
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = 9
        components.minute = 0
        let thisMorning = calendar.date(from: components) ?? now
        if thisMorning > now { return thisMorning }
        return calendar.date(byAdding: .day, value: 1, to: thisMorning) ?? now.addingTimeInterval(86_400)
    }
}
