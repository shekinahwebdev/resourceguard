import Foundation

public enum QuitPolicy {
    public static let protectedBundleIDs: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.SystemUIServer",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.WindowManager",
        "com.apple.Spotlight",
        "local.resourceguard.monitor"
    ]

    /// A normal quit is offered only for apps, browsers, simulators, and development servers.
    /// Finder, the Dock, and ResourceGuard itself are never offered.
    public static func allowsQuit(
        bundleIdentifier: String?,
        pid: Int32,
        selfPID: Int32,
        kind: ProcessKind
    ) -> Bool {
        guard pid > 1, pid != selfPID else { return false }
        if let bundleIdentifier, protectedBundleIDs.contains(bundleIdentifier) {
            return false
        }
        switch kind {
        case .application, .browser, .simulator, .developmentServer:
            return true
        case .other:
            return false
        }
    }
}

public enum RecoveryAdvisor {
    public static func recommendations(
        snapshot: ResourceSnapshot,
        health: SystemHealth,
        thresholds: AlertThresholds,
        cpuIsSustained: Bool
    ) -> [Recommendation] {
        guard health != .healthy else { return [] }

        var items: [Recommendation] = []
        if health == .critical {
            items.append(Recommendation(
                id: "save",
                message: "Save your work now, before this Mac becomes unresponsive."
            ))
        } else {
            items.append(Recommendation(
                id: "save",
                message: "Save anything unsaved while the Mac is still responsive."
            ))
        }

        let memoryConcern = snapshot.memory.pressure >= .warning
            || snapshot.memory.swapUsedBytes >= thresholds.swapHighlightBytes
        let cpuConcern = cpuIsSustained && snapshot.cpu.usageFraction >= thresholds.cpuWarningFraction
        let diskConcern = snapshot.disk.availableBytes <= thresholds.diskWarningBytes

        if memoryConcern || cpuConcern {
            let browsers = snapshot.applications.filter { $0.kind == .browser }
            if !browsers.isEmpty {
                let names = uniqueNames(browsers)
                items.append(Recommendation(
                    id: "tabs",
                    message: "Close unused \(names) tabs yourself. ResourceGuard will not close tabs, because they may contain unsaved work."
                ))
            }

            let quitCandidates = snapshot.applications.filter { app in
                app.canRequestQuit
                    && app.pid != snapshot.frontmostPID
                    && (app.kind == .application || app.kind == .browser)
            }
            let topQuit = Array(quitCandidates.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(3))
            if !topQuit.isEmpty {
                let names = topQuit.map(\.name).joined(separator: ", ")
                items.append(Recommendation(
                    id: "quit-apps",
                    message: "If you are done with them, quit \(names). ResourceGuard only sends a normal Quit after you confirm, and it never force-quits."
                ))
            }

            let servers = snapshot.applications.filter { $0.kind == .developmentServer && $0.canRequestQuit }
            if !servers.isEmpty {
                let names = servers.map { "\($0.name) (\($0.pid))" }.joined(separator: ", ")
                items.append(Recommendation(
                    id: "servers",
                    message: "Stop unused development servers if you no longer need them: \(names)."
                ))
            }

            let simulators = snapshot.applications.filter { $0.kind == .simulator && $0.canRequestQuit }
            if !simulators.isEmpty {
                items.append(Recommendation(
                    id: "simulators",
                    message: "Quit Simulator if you are finished with it. Open simulator windows are left for you to close."
                ))
            }
        }

        if snapshot.memory.swapUsedBytes >= thresholds.swapHighlightBytes {
            items.append(Recommendation(
                id: "swap",
                message: "Swap in use is \(Format.memory(snapshot.memory.swapUsedBytes)). Quitting apps you do not need gives macOS room to recover."
            ))
        }

        if diskConcern {
            items.append(Recommendation(
                id: "disk",
                message: "Review large files and storage. ResourceGuard will not delete anything."
            ))
        }

        return items
    }

    private static func uniqueNames(_ apps: [AppUsage]) -> String {
        var seen: [String] = []
        for app in apps where !seen.contains(app.name) {
            seen.append(app.name)
        }
        return seen.joined(separator: ", ")
    }
}
