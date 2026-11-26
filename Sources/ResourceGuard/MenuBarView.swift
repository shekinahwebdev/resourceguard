import AppKit
import SwiftUI
import ResourceGuardCore

struct StatusLabel: View {
    var health: SystemHealth

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "shield.fill")
            Text("RG")
        }
        .accessibilityLabel("ResourceGuard, \(health.label)")
    }
}

enum StatusIcon {
    static func dockIcon() -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 256, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.systemOrange]))
        let image = NSImage(systemSymbolName: "shield.fill", accessibilityDescription: "ResourceGuard")?
            .withSymbolConfiguration(configuration) ?? NSImage()
        image.isTemplate = false
        image.size = NSSize(width: 256, height: 256)
        return image
    }

    static func image(for health: SystemHealth) -> NSImage {
        let color: NSColor = switch health {
        case .healthy: .systemGreen
        case .warning: .systemOrange
        case .critical: .systemRed
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let image = NSImage(
            systemSymbolName: "shield.fill",
            accessibilityDescription: "ResourceGuard"
        )?.withSymbolConfiguration(configuration)
        image?.isTemplate = false
        return image ?? NSImage()
    }
}

struct MenuBarView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if let snapshot = model.snapshot {
                    metrics(snapshot)
                    applications(snapshot)
                    if !model.recommendations.isEmpty {
                        advice
                    }
                    footer(snapshot)
                } else {
                    Text("Checking this Mac…")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                actions
            }
            .padding(14)
        }
        .frame(width: 360)
        .frame(maxHeight: 560)
        .alert(quitTitle, isPresented: $model.isQuitConfirmPresented) {
            Button("Cancel", role: .cancel) { model.quitTarget = nil }
            Button(quitButtonTitle, role: .destructive) { model.performQuit() }
        } message: {
            Text(quitMessage)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("ResourceGuard")
                    .font(.headline)
                Text(model.health.label)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(healthColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(healthColor)
            }
            Spacer()
            Button("Refresh") { model.refreshNow() }
                .buttonStyle(.borderless)
        }
    }

    private func metrics(_ snapshot: ResourceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MetricRow(
                title: "Memory",
                value: "\(Format.memory(snapshot.memory.usedBytes)) of \(Format.memory(snapshot.memory.totalBytes))",
                tint: snapshot.memory.pressure >= .warning ? healthColor : .primary
            )
            MetricRow(
                title: "Pressure",
                value: snapshot.memory.pressure.label,
                tint: pressureColor(snapshot.memory.pressure)
            )
            MetricRow(
                title: "Swap",
                value: swapValue(snapshot),
                tint: snapshot.memory.swapUsedBytes >= model.settings.thresholds.swapHighlightBytes ? .orange : .primary
            )
            MetricRow(
                title: "Disk free",
                value: "\(Format.disk(snapshot.disk.availableBytes)) of \(Format.disk(snapshot.disk.totalBytes))",
                tint: diskColor(snapshot)
            )
            MetricRow(
                title: "CPU",
                value: snapshot.cpu.isValid ? Format.percent(snapshot.cpu.usageFraction) : "Measuring…",
                tint: snapshot.cpu.isValid && snapshot.cpu.usageFraction >= model.settings.thresholds.cpuWarningFraction ? .orange : .primary
            )
        }
    }

    private func applications(_ snapshot: ResourceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Top resource use")
                .font(.subheadline.weight(.semibold))
            Text("Memory is an estimate. CPU is one core since the last check.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if snapshot.applications.isEmpty {
                Text("No application data yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(displayedApps(snapshot)) { app in
                    HStack(spacing: 8) {
                        Text(app.name)
                            .lineLimit(1)
                            .font(.callout)
                        Spacer(minLength: 8)
                        Text(Format.memory(app.memoryBytes))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(app.cpuFractionOfOneCore.map(Format.percent) ?? "—")
                            .font(.callout.monospacedDigit())
                            .frame(width: 48, alignment: .trailing)
                        if app.canRequestQuit {
                            Button(app.kind == .developmentServer ? "Stop" : "Quit") {
                                model.confirmQuit(app)
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        } else {
                            Color.clear.frame(width: 36, height: 1)
                        }
                    }
                }
            }
        }
    }

    private var advice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.health == .critical ? "Do this now" : "What you can do")
                .font(.subheadline.weight(.semibold))
            ForEach(model.recommendations) { item in
                Text(item.message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.recommendations.contains(where: { $0.id == "disk" }) {
                HStack {
                    Button("Storage Settings…") { SystemLinks.openStorageSettings() }
                    Button("Find Large Files…") { openLargeFiles() }
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func footer(_ snapshot: ResourceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let usage = snapshot.selfUsage {
                Text("This app \(Format.memory(usage.memoryBytes)) · \(usage.cpuFractionOfOneCore.map(Format.percent) ?? "—") CPU · sample \(Int((snapshot.sampleDuration * 1000).rounded())) ms")
            } else {
                Text("Sampled in \(Int((snapshot.sampleDuration * 1000).rounded())) ms")
            }
            if let message = model.statusMessage {
                Text(message)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Menu(model.snoozeTitle) {
                    Button("15 minutes") { model.snooze(for: 15 * 60) }
                    Button("1 hour") { model.snooze(for: 60 * 60) }
                    Button("4 hours") { model.snooze(for: 4 * 60 * 60) }
                    Button("Until tomorrow morning") { model.snoozeUntilMorning() }
                    if model.isSnoozed {
                        Divider()
                        Button("Resume notifications") { model.clearSnooze() }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Spacer()
                Button("Settings…") { openSettings() }
                    .buttonStyle(.borderless)
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
            }
        }
    }

    private var healthColor: Color {
        switch model.health {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private func pressureColor(_ level: MemoryPressureLevel) -> Color {
        switch level {
        case .unknown, .normal: .primary
        case .warning: .orange
        case .urgent, .critical: .red
        }
    }

    private func diskColor(_ snapshot: ResourceSnapshot) -> Color {
        if snapshot.disk.availableBytes <= model.settings.thresholds.diskCriticalBytes { return .red }
        if snapshot.disk.availableBytes <= model.settings.thresholds.diskWarningBytes { return .orange }
        return .primary
    }

    private func swapValue(_ snapshot: ResourceSnapshot) -> String {
        if snapshot.memory.swapTotalBytes == 0 { return "None" }
        return "\(Format.memory(snapshot.memory.swapUsedBytes)) of \(Format.memory(snapshot.memory.swapTotalBytes))"
    }

    private func displayedApps(_ snapshot: ResourceSnapshot) -> [AppUsage] {
        let sorted = snapshot.applications.sorted { $0.memoryBytes > $1.memoryBytes }
        var rows = Array(sorted.prefix(6))
        for app in sorted where app.kind == .developmentServer || app.kind == .simulator {
            guard !rows.contains(where: { $0.id == app.id }) else { continue }
            rows.append(app)
        }
        return rows
    }

    private var quitTitle: String {
        guard let target = model.quitTarget else { return "Quit this app?" }
        if target.kind == .developmentServer {
            return "Stop \(target.name)?"
        }
        return "Ask \(target.name) to quit?"
    }

    private var quitButtonTitle: String {
        model.quitTarget?.kind == .developmentServer ? "Stop" : "Quit"
    }

    private var quitMessage: String {
        if model.quitTarget?.kind == .developmentServer {
            return "This sends a normal terminate request. ResourceGuard will not force-quit the process."
        }
        return "This sends a normal Quit. ResourceGuard will not force-quit, and it will not close browser tabs. The app can still ask you to save."
    }

    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "settings")
    }

    private func openLargeFiles() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "large-files")
    }
}

private struct MetricRow: View {
    var title: String
    var value: String
    var tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
        .font(.callout)
    }
}
