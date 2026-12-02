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

    var storagePreferences: StoragePreferences = StoragePreferencesStore.load()
    var isStorageScanning = false
    var storageScanPhase = ""
    var storageScanProgressFraction: Double = 0
    var latestStorageScan: StorageScanResult?
    var storageHistory: [StorageHistoryEntry] = StorageHistoryStore.load()
    var storageGrowthRows: [StorageGrowthRow]?
    var explorerListing: DirectoryListing = DirectoryListing(path: "", measuredBytes: 0, children: [], partial: false, inaccessible: true)
    var isExplorerLoading = false
    var pendingOpenStorageIntelligence = false

    private var engine: AlertEngine
    private let sampler = SystemSampler()
    private let notifier = NotificationService()
    private let storageScanner = StorageScanner()
    private var storageScanTask: Task<Void, Never>?
    private var loopTask: Task<Void, Never>?
    private var sampling = false

    init() {
        let loaded = SettingsStore.load()
        settings = loaded
        engine = AlertEngine(thresholds: loaded.thresholds)
        loginItemState = LaunchAtLogin.current()
        notifier.install()
        notifier.onOpenStorageIntelligence = { [weak self] in
            Task { @MainActor in
                self?.pendingOpenStorageIntelligence = true
            }
        }
        storageHistory = StorageHistoryStore.load()
        if let pair = StorageGrowthComparator.comparablePair(from: storageHistory) {
            storageGrowthRows = StorageGrowthComparator.growthRows(previous: pair.0, current: pair.1)
        }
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
        scanLargeFiles(in: nil)
    }

    func scanLargeFiles(in roots: [String]?) {
        guard !isScanningLargeFiles else { return }
        isScanningLargeFiles = true
        largeFiles = []
        largeFileScanStoppedEarly = false
        let mode: ScanMode = .quick
        let paths = roots ?? []
        Task {
            let scan = await storageScanner.largeFiles(in: paths, mode: mode)
            largeFiles = scan.files.map { LargeFile(path: $0.path, bytes: $0.bytes) }
            largeFileScanStoppedEarly = scan.partial
            isScanningLargeFiles = false
        }
    }

    func runStorageScan(mode: ScanMode) {
        guard !isStorageScanning else { return }
        isStorageScanning = true
        storageScanPhase = "Starting…"
        storageScanProgressFraction = 0
        let diskFree = snapshot?.disk.availableBytes ?? 0
        let custom = storagePreferences.customLocations.map(\.path)
        storageScanTask?.cancel()
        storageScanTask = Task {
            let result = await storageScanner.scan(
                customRoots: custom,
                mode: mode,
                diskFreeBytes: diskFree
            ) { progress in
                Task { @MainActor in
                    self.storageScanPhase = progress.phase
                    let total = max(1, progress.totalSteps)
                    self.storageScanProgressFraction = Double(progress.completedSteps) / Double(total)
                }
            }
            guard !Task.isCancelled else {
                isStorageScanning = false
                return
            }
            latestStorageScan = result
            if result.completeness != .cancelled {
                StorageHistoryStore.append(from: result)
                storageHistory = StorageHistoryStore.load()
                if let pair = StorageGrowthComparator.comparablePair(from: storageHistory) {
                    storageGrowthRows = StorageGrowthComparator.growthRows(previous: pair.0, current: pair.1)
                }
            }
            isStorageScanning = false
            storageScanProgressFraction = 1
            if storagePreferences.notifyOnScanComplete, result.completeness != .cancelled {
                await notifier.sendStorageScanComplete(mode: mode, completeness: result.completeness, sound: storagePreferences.alertSoundEnabled)
            }
            if storagePreferences.notifyOnStorageGrowth,
               let rows = storageGrowthRows,
               let top = rows.first(where: { $0.deltaBytes > 50_000_000 }) {
                await notifier.sendStorageGrowthNotice(path: top.path, deltaBytes: top.deltaBytes, sound: storagePreferences.alertSoundEnabled)
            }
        }
    }

    func cancelStorageScan() {
        Task { await storageScanner.cancel() }
        storageScanTask?.cancel()
    }

    func refreshExplorer(at path: String) {
        guard let normalized = PathSafety.normalizedPath(path) else {
            explorerListing = DirectoryListing(path: path, measuredBytes: 0, children: [], partial: true, inaccessible: true)
            return
        }
        isExplorerLoading = true
        let mode: ScanMode = .quick
        Task {
            let listing = await storageScanner.exploreDirectory(at: normalized, mode: mode)
            explorerListing = listing
            isExplorerLoading = false
        }
    }

    func addCustomLocationViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        panel.message = "Monitor this folder during storage scans. Removing it later does not delete files."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path
        guard PathSafety.normalizedPath(path) != nil else { return }
        let name = url.lastPathComponent
        storagePreferences.customLocations.append(CustomScanLocation(path: path, displayName: name))
        storagePreferences = storagePreferences.normalized()
        StoragePreferencesStore.save(storagePreferences)
    }

    func removeCustomLocation(id: String) {
        storagePreferences.customLocations.removeAll { $0.id == id }
        StoragePreferencesStore.save(storagePreferences)
    }

    func revealPath(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusMessage = "Copied to the clipboard."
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
