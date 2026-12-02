import AppKit
import SwiftUI
import ResourceGuardCore

struct StatusLabel: View {
    var health: SystemHealth

    var body: some View {
        Image(nsImage: StatusIcon.menuBarImage(for: health))
            .accessibilityLabel("ResourceGuard, \(health.label)")
    }
}

@MainActor
enum StatusIcon {
    private static var cache: [SystemHealth: NSImage] = [:]

    static func menuBarImage(for health: SystemHealth) -> NSImage {
        if let cached = cache[health] { return cached }
        let image = drawMenuBarImage(for: health)
        cache[health] = image
        return image
    }

    private static func drawMenuBarImage(for health: SystemHealth) -> NSImage {
        let side: CGFloat = 18
        let pixels = 36
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: pixels * 4,
            bitsPerPixel: 32
        ) else {
            return NSImage()
        }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let bounds = NSRect(x: 1.1, y: 0.7, width: 15.8, height: 16.4)
        let shield = NSBezierPath()
        let midX = bounds.midX
        shield.move(to: NSPoint(x: midX, y: bounds.maxY))
        shield.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY - bounds.height * 0.16))
        shield.line(to: NSPoint(x: bounds.maxX, y: bounds.minY + bounds.height * 0.38))
        shield.curve(
            to: NSPoint(x: midX, y: bounds.minY),
            controlPoint1: NSPoint(x: bounds.maxX, y: bounds.minY + bounds.height * 0.12),
            controlPoint2: NSPoint(x: midX + bounds.width * 0.22, y: bounds.minY)
        )
        shield.curve(
            to: NSPoint(x: bounds.minX, y: bounds.minY + bounds.height * 0.38),
            controlPoint1: NSPoint(x: midX - bounds.width * 0.22, y: bounds.minY),
            controlPoint2: NSPoint(x: bounds.minX, y: bounds.minY + bounds.height * 0.12)
        )
        shield.line(to: NSPoint(x: bounds.minX, y: bounds.maxY - bounds.height * 0.16))
        shield.close()
        shield.lineWidth = 1.35
        shield.lineJoinStyle = .round

        let color: NSColor = switch health {
        case .healthy: .black
        case .warning: Branding.amber
        case .critical: Branding.critical
        }
        color.setFill()
        shield.fill()

        let wave = NSBezierPath()
        let left = bounds.minX + bounds.width * 0.20
        let right = bounds.maxX - bounds.width * 0.20
        let span = right - left
        let midY = bounds.midY - bounds.height * 0.04
        wave.move(to: NSPoint(x: left, y: midY))
        wave.line(to: NSPoint(x: left + span * 0.32, y: midY))
        wave.line(to: NSPoint(x: left + span * 0.48, y: midY + bounds.height * 0.30))
        wave.line(to: NSPoint(x: left + span * 0.64, y: midY))
        wave.line(to: NSPoint(x: right, y: midY))
        wave.lineWidth = 1.7
        wave.lineCapStyle = .round
        wave.lineJoinStyle = .round
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        NSColor.black.setStroke()
        wave.stroke()
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: side, height: side))
        image.addRepresentation(rep)
        image.isTemplate = health == .healthy
        image.accessibilityDescription = "ResourceGuard"
        return image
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
        .onChange(of: model.pendingOpenStorageIntelligence) { _, pending in
            if pending {
                model.pendingOpenStorageIntelligence = false
                openLargeFiles()
            }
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
            Button("About") { Branding.showAbout() }
                .buttonStyle(.borderless)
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
            HStack {
                Button("Storage Intelligence…") { openLargeFiles() }
                if model.recommendations.contains(where: { $0.id == "disk" }) {
                    Button("Storage Settings…") { SystemLinks.openStorageSettings() }
                }
            }
            .buttonStyle(.borderless)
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
                Button("Storage…") { openLargeFiles() }
                    .buttonStyle(.borderless)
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
