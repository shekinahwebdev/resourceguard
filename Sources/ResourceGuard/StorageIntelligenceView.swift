import AppKit
import SwiftUI
import ResourceGuardCore

enum StorageSection: String, CaseIterable, Identifiable {
    case overview
    case explorer
    case developer
    case recommendations
    case commands
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .explorer: "Storage Explorer"
        case .developer: "Developer Storage"
        case .recommendations: "Recommendations"
        case .commands: "Command Assistant"
        case .history: "Storage History"
        }
    }
}

struct StorageIntelligenceView: View {
    @Bindable var model: AppModel
    @State private var section: StorageSection = .overview
    @State private var commandFilter = ""
    @State private var explorerPath: String = ""
    @State private var breadcrumb: [String] = []
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(StorageSection.allCases, selection: $section) { item in
                Text(item.title).tag(item)
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            VStack(alignment: .leading, spacing: 12) {
                header
                Divider()
                switch section {
                case .overview: overviewBody
                case .explorer: explorerBody
                case .developer: developerBody
                case .recommendations: recommendationsBody
                case .commands: commandsBody
                case .history: historyBody
                }
                scanControls
            }
            .padding(16)
            .frame(minWidth: 620, minHeight: 480)
        }
        .onAppear {
            if explorerPath.isEmpty {
                explorerPath = model.storagePreferences.lastOpenedExplorerPath
                    ?? FileManager.default.homeDirectoryForCurrentUser.path
            }
            breadcrumb = [explorerPath]
        }
        .onChange(of: section) { _, newValue in
            if newValue == .explorer && !model.explorerListing.path.isEmpty {
                explorerPath = model.explorerListing.path
            }
        }
        .onChange(of: model.pendingOpenStorageIntelligence) { _, pending in
            if pending {
                model.pendingOpenStorageIntelligence = false
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Storage Intelligence")
                    .font(.title2.weight(.semibold))
                Text("Quick Scan is the default. Measurements are partial until you run Deep Scan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let snapshot = model.snapshot {
                Text("Free: \(FormatBytes.string(snapshot.disk.availableBytes))")
                    .font(.callout)
                    .monospacedDigit()
            }
        }
    }

    private var overviewBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let result = model.latestStorageScan {
                LabeledContent("Last scan", value: result.endedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Mode", value: result.mode == .quick ? "Quick" : "Deep")
                LabeledContent("Completeness", value: completenessLabel(result.completeness))
                Text("These locations were measured; they are not a full disk breakdown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let top = result.locations.sorted { $0.measuredBytes > $1.measuredBytes }.prefix(8)
                List(Array(top)) { loc in
                    HStack {
                        Text(loc.displayName)
                        Spacer()
                        Text(FormatBytes.string(loc.measuredBytes))
                            .monospacedDigit()
                        if !loc.accessible {
                            Text("Unavailable")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .frame(minHeight: 180)
            } else {
                Text("Run Quick Scan to populate overview data. ResourceGuard does not scan at launch.")
                    .foregroundStyle(.secondary)
            }
            customLocationsEditor
        }
    }

    private var explorerBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach(Array(breadcrumb.enumerated()), id: \.offset) { index, path in
                    Button(URL(fileURLWithPath: path).lastPathComponent) {
                        navigateTo(path)
                    }
                    .buttonStyle(.link)
                    if index < breadcrumb.count - 1 {
                        Text("›")
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Choose Folder…") { pickExplorerDirectory() }
                Button("Refresh") { model.refreshExplorer(at: explorerPath) }
                    .disabled(model.isExplorerLoading)
            }
            if model.isExplorerLoading {
                ProgressView("Measuring \(URL(fileURLWithPath: explorerPath).lastPathComponent)…")
            } else if model.explorerListing.inaccessible {
                Text("This folder is not available on disk.")
                    .foregroundStyle(.orange)
            } else {
                if model.explorerListing.partial {
                    Text("Partial measurement — scan limit reached or folder is still being measured.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Total (this folder): \(FormatBytes.string(model.explorerListing.measuredBytes))")
                    .font(.callout)
                List(model.explorerListing.children) { child in
                    HStack {
                        Image(systemName: child.isDirectory ? "folder" : "doc")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(child.name)
                            Text(child.path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(FormatBytes.string(child.measuredBytes))
                            .monospacedDigit()
                        if child.partial {
                            Text("partial")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Menu {
                            Button("Reveal in Finder") { model.revealPath(child.path) }
                            Button("Copy Path") { model.copyToPasteboard(child.path) }
                            if let cmd = PathSafety.inspectionCommand(path: child.path) {
                                Button("Copy Inspection Command") { model.copyToPasteboard(cmd) }
                            }
                            if child.isDirectory {
                                Button("Open") { navigateTo(child.path) }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                    }
                }
                .frame(minHeight: 240)
            }
        }
    }

    private var developerBody: some View {
        let dev = model.latestStorageScan?.locations.filter { $0.ruleID != nil } ?? []
        return Group {
            if dev.isEmpty {
                Text("Run a scan to measure known developer tool locations.")
                    .foregroundStyle(.secondary)
            } else {
                List(dev.sorted { $0.measuredBytes > $1.measuredBytes }) { item in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.displayName)
                                .font(.headline)
                            Text(item.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        Text(FormatBytes.string(item.measuredBytes))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private var recommendationsBody: some View {
        let recs = model.latestStorageScan?.recommendations ?? []
        return Group {
            if recs.isEmpty {
                Text("No recommendations yet. Quick Scan developer paths first.")
                    .foregroundStyle(.secondary)
            } else {
                List(recs) { rec in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(rec.title)
                                .font(.headline)
                            Spacer()
                            Text(rec.risk.rawValue.capitalized)
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(riskColor(rec.risk).opacity(0.15))
                                .clipShape(Capsule())
                        }
                        Text(rec.explanation)
                            .font(.callout)
                        Text(FormatBytes.string(rec.measuredBytes))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack {
                            if let cmd = rec.inspectionCommand {
                                Button("Copy inspect") { model.copyToPasteboard(cmd) }
                            }
                            if let clean = rec.cleanupCommand, rec.risk == .low || rec.risk == .moderate {
                                Button("Copy maintenance command") { model.copyToPasteboard(clean) }
                            }
                            Button("Reveal") { model.revealPath(rec.path) }
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var commandsBody: some View {
        let filtered = CommandLibrary.all.filter {
            commandFilter.isEmpty
                || $0.title.localizedCaseInsensitiveContains(commandFilter)
                || $0.command.localizedCaseInsensitiveContains(commandFilter)
                || $0.purpose.localizedCaseInsensitiveContains(commandFilter)
        }
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Search commands", text: $commandFilter)
                .textFieldStyle(.roundedBorder)
            List(filtered) { cmd in
                VStack(alignment: .leading, spacing: 6) {
                    Text(cmd.title).font(.headline)
                    Text(cmd.purpose).font(.callout)
                    Text(cmd.command)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    Text(cmd.explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Text("Risk: \(cmd.risk.rawValue)")
                        Spacer()
                        Button("Copy Command") { model.copyToPasteboard(cmd.command) }
                    }
                    .font(.caption)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var historyBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.storageHistory.isEmpty {
                Text("History keeps the last 20 completed scan summaries.")
                    .foregroundStyle(.secondary)
            } else {
                List(model.storageHistory.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.recordedAt.formatted(date: .abbreviated, time: .shortened))
                        Text("\(entry.mode == .quick ? "Quick" : "Deep") · \(completenessLabel(entry.completeness))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Free disk: \(FormatBytes.string(entry.diskFreeBytes))")
                            .font(.caption)
                    }
                }
                if let rows = model.storageGrowthRows, !rows.isEmpty {
                    Text("Largest changes (comparable complete scans only)")
                        .font(.headline)
                    List(rows) { row in
                        HStack {
                            Text(URL(fileURLWithPath: row.path).lastPathComponent)
                            Spacer()
                            Text(signedDelta(row.deltaBytes))
                                .monospacedDigit()
                                .foregroundStyle(row.deltaBytes >= 0 ? .orange : .green)
                        }
                    }
                }
            }
        }
    }

    private var customLocationsEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Custom scan locations")
                .font(.headline)
            ForEach(model.storagePreferences.customLocations) { loc in
                HStack {
                    Text(loc.displayName)
                    Text(loc.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Remove", role: .destructive) {
                        model.removeCustomLocation(id: loc.id)
                    }
                }
            }
            Button("Add Location…") { model.addCustomLocationViaPanel() }
        }
    }

    private var scanControls: some View {
        HStack {
            if model.isStorageScanning {
                ProgressView(value: model.storageScanProgressFraction) {
                    Text(model.storageScanPhase)
                }
                Button("Cancel") { model.cancelStorageScan() }
            } else {
                Button("Quick Scan") { model.runStorageScan(mode: .quick) }
                Button("Deep Scan") { model.runStorageScan(mode: .deep) }
            }
            Spacer()
            if section == .explorer {
                Button("Large files here") { model.scanLargeFiles(in: [explorerPath]) }
            }
        }
    }

    private func completenessLabel(_ value: ScanCompleteness) -> String {
        switch value {
        case .complete: "Complete"
        case .partial: "Partial"
        case .cancelled: "Cancelled"
        }
    }

    private func riskColor(_ risk: StorageRisk) -> Color {
        switch risk {
        case .low: .green
        case .moderate: .yellow
        case .high, .protected: .red
        case .unknown: .secondary
        }
    }

    private func signedDelta(_ bytes: Int64) -> String {
        let prefix = bytes >= 0 ? "+" : ""
        return prefix + FormatBytes.string(bytes)
    }

    private func navigateTo(_ path: String) {
        explorerPath = path
        if let index = breadcrumb.firstIndex(of: path) {
            breadcrumb = Array(breadcrumb.prefix(through: index))
        } else {
            breadcrumb.append(path)
        }
        model.refreshExplorer(at: path)
        model.storagePreferences.lastOpenedExplorerPath = path
        StoragePreferencesStore.save(model.storagePreferences)
    }

    private func pickExplorerDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Investigate"
        panel.message = "Choose a folder to measure. ResourceGuard will not delete anything."
        if panel.runModal() == .OK, let url = panel.url {
            navigateTo(url.path)
        }
    }
}

private enum FormatBytes {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .decimal
        return formatter.string(fromByteCount: bytes)
    }
}