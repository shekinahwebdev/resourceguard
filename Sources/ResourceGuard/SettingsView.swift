import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Notifications") {
                Toggle(
                    "Warn me",
                    isOn: Binding(
                        get: { model.settings.notificationsEnabled },
                        set: { model.setNotificationsEnabled($0) }
                    )
                )
                Text(notificationDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.notificationAuthorization == .denied {
                    Button("Open Notification Settings…") {
                        SystemLinks.openNotificationSettings()
                    }
                }
                Button("Send test notification") {
                    Task { await model.sendTestNotification() }
                }
                .disabled(model.notificationAuthorization != .authorized)
                if !model.isPackagedApplication {
                    Text("Run ResourceGuard from the packaged .app so macOS can attach the correct icon to notifications.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if !model.hasCompiledIconCatalog {
                    Text("This app bundle is missing Assets.car. Run ./scripts/package-app.sh and reopen the app.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                LabeledContent("Cooldown") {
                    Stepper(
                        "\(Int(model.settings.cooldownMinutes)) min",
                        value: model.binding(\.cooldownMinutes),
                        in: 5...240,
                        step: 5
                    )
                }
                Text(model.isSnoozed ? model.snoozeTitle : "Notifications are not snoozed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.isSnoozed {
                    Button("Resume notifications") { model.clearSnooze() }
                }
            }

            Section("Thresholds") {
                LabeledContent("Disk warning") {
                    Stepper(
                        "\(Int(model.settings.diskWarningGB)) GB",
                        value: model.binding(\.diskWarningGB),
                        in: 2...200,
                        step: 1
                    )
                }
                LabeledContent("Disk critical") {
                    Stepper(
                        "\(Int(model.settings.diskCriticalGB)) GB",
                        value: model.binding(\.diskCriticalGB),
                        in: 1...max(1, model.settings.diskWarningGB - 1),
                        step: 1
                    )
                }
                LabeledContent("CPU warning") {
                    Stepper(
                        "\(Int(model.settings.cpuWarningPercent))%",
                        value: model.binding(\.cpuWarningPercent),
                        in: 50...99,
                        step: 1
                    )
                }
                LabeledContent("Sustained checks") {
                    Stepper(
                        "\(model.settings.sustainedSamples)",
                        value: model.binding(\.sustainedSamples),
                        in: 2...10,
                        step: 1
                    )
                }
                Text("CPU and elevated memory pressure notify after \(model.settings.sustainedSamples) checks, about \(model.settings.sustainedWindowSeconds) seconds. Critical memory pressure notifies on the next check. Disk is checked every sample because it does not spike.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("Highlight swap above") {
                    Stepper(
                        "\(formattedSwap) GB",
                        value: model.binding(\.swapHighlightGB),
                        in: 0.5...64,
                        step: 0.5
                    )
                }
                Text("High swap changes the menu icon and the advice. It does not send its own notification.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Monitoring") {
                LabeledContent("Check every") {
                    Stepper(
                        "\(Int(model.settings.intervalSeconds)) sec",
                        value: model.binding(\.intervalSeconds),
                        in: 10...300,
                        step: 5
                    )
                }
                Text("ResourceGuard stays on this Mac. It does not use the network.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Login") {
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { model.loginItemState == .enabled || model.loginItemState == .requiresApproval },
                        set: { model.setLaunchAtLogin($0) }
                    )
                )
                Text(model.loginItemState.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.loginItemState == .requiresApproval || model.loginItemState == .notFound {
                    Button("Open Login Items…") {
                        SystemLinks.openLoginItemSettings()
                    }
                }
            }

            Section("Safety") {
                Text("Quit sends the same request as an app’s own Quit menu. ResourceGuard never force-quits, never closes browser tabs, and never deletes files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding(.vertical, 8)
    }

    private var notificationDetail: String {
        if !model.settings.notificationsEnabled {
            return "The menu icon still changes when resources are tight."
        }
        switch model.notificationAuthorization {
        case .authorized:
            return "Banners stay on this Mac. The same warning will not repeat until the cooldown ends."
        case .denied:
            return "macOS is blocking notifications. Allow ResourceGuard in System Settings to see banners."
        case .notDetermined:
            return "macOS will ask permission the next time warnings are enabled."
        default:
            return "Notifications follow the permission you gave in System Settings."
        }
    }

    private var formattedSwap: String {
        let value = model.settings.swapHighlightGB
        if value.rounded() == value { return String(Int(value)) }
        return String(format: "%.1f", value)
    }
}

struct LargeFilesView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Large files in Downloads, Desktop, and Documents")
                .font(.headline)
            Text("Files of 200 MB or more. Showing one in Finder does not delete it.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if model.isScanningLargeFiles {
                Text("Looking through those folders…")
                    .foregroundStyle(.secondary)
            } else if model.largeFiles.isEmpty {
                Text("Nothing at or above 200 MB turned up.")
                    .foregroundStyle(.secondary)
            } else {
                List(model.largeFiles) { file in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(URL(fileURLWithPath: file.path).lastPathComponent)
                                .lineLimit(1)
                            Text(file.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(FormatBytes.string(file.bytes))
                            .monospacedDigit()
                        Button("Show") { model.reveal(file) }
                            .buttonStyle(.borderless)
                    }
                }
                .frame(minHeight: 240)
            }
            if model.largeFileScanStoppedEarly {
                Text("Stopped early after checking 20,000 items, so this is not a full inventory.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Scan Again") { model.scanLargeFiles() }
                    .disabled(model.isScanningLargeFiles)
                Spacer()
                Button("Storage Settings…") { SystemLinks.openStorageSettings() }
            }
        }
        .padding(16)
        .frame(width: 560, height: 420)
        .onAppear {
            if model.largeFiles.isEmpty && !model.isScanningLargeFiles {
                model.scanLargeFiles()
            }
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
