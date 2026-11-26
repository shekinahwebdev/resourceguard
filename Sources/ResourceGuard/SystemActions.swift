import AppKit
import Darwin
import Foundation
import ServiceManagement
import ResourceGuardCore

enum LoginItemState: Equatable {
    case enabled
    case requiresApproval
    case notRegistered
    case notFound
    case failed(String)

    var detail: String {
        switch self {
        case .enabled:
            "ResourceGuard will open when you log in."
        case .requiresApproval:
            "macOS is waiting for your approval in System Settings > General > Login Items."
        case .notRegistered:
            "ResourceGuard will not open at login."
        case .notFound:
            "macOS could not register this copy. Put ResourceGuard.app in Applications, open that copy, and try again."
        case .failed(let message):
            message
        }
    }
}

enum LaunchAtLogin {
    static func current() -> LoginItemState {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notRegistered: .notRegistered
        case .notFound: .notFound
        @unknown default: .notRegistered
        }
    }

    static func setEnabled(_ enabled: Bool) -> LoginItemState {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return current()
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

enum AppQuitter {
    enum Outcome: Equatable {
        case requested
        case refused
        case changed
    }

    @MainActor
    static func requestQuit(_ app: AppUsage) -> Outcome {
        guard app.canRequestQuit else { return .refused }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard app.pid > 1, app.pid != selfPID else { return .refused }
        if let bundleIdentifier = app.bundleIdentifier,
           QuitPolicy.protectedBundleIDs.contains(bundleIdentifier) {
            return .refused
        }

        if app.kind == .developmentServer {
            guard ProcessLookup.name(pid: app.pid) == app.name else { return .changed }
            return kill(app.pid, SIGTERM) == 0 ? .requested : .refused
        }

        guard let running = NSRunningApplication(processIdentifier: app.pid) else {
            return .refused
        }
        if let bundleIdentifier = running.bundleIdentifier,
           QuitPolicy.protectedBundleIDs.contains(bundleIdentifier) {
            return .refused
        }
        // terminate() asks the app to quit normally. It can still show its own save dialog.
        return running.terminate() ? .requested : .refused
    }
}

enum SystemLinks {
    @discardableResult
    static func open(candidates: [String]) -> Bool {
        for candidate in candidates {
            guard let url = URL(string: candidate) else { continue }
            if NSWorkspace.shared.open(url) {
                return true
            }
        }
        return false
    }

    static func openStorageSettings() {
        _ = open(candidates: [
            "x-apple.systempreferences:com.apple.settings.Storage",
            "x-apple.systempreferences:com.apple.Storage-Settings.extension"
        ])
    }

    static func openNotificationSettings() {
        _ = open(candidates: [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ])
    }

    static func openLoginItemSettings() {
        _ = open(candidates: [
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ])
    }
}

struct LargeFile: Identifiable, Equatable, Sendable {
    var id: String { path }
    var path: String
    var bytes: Int64
}

struct LargeFileScan: Sendable {
    var files: [LargeFile]
    var stoppedEarly: Bool
}

enum LargeFileScanner {
    static let minimumBytes: Int64 = 200_000_000
    static let maxResults = 40
    static let maxVisited = 20_000

    static func scan() -> LargeFileScan {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = ["Downloads", "Desktop", "Documents"].map { home.appendingPathComponent($0) }
        let skippedNames: Set<String> = [
            "node_modules", ".git", "Library", "Pods", "DerivedData", ".build", "xcuserdata"
        ]
        var found: [LargeFile] = []
        var visited = 0
        var stoppedEarly = false
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .fileSizeKey,
            .isDirectoryKey,
            .ubiquitousItemDownloadingStatusKey
        ]

        for root in roots {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                visited += 1
                if visited >= maxVisited {
                    stoppedEarly = true
                    break
                }
                if skippedNames.contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                    continue
                }
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if let status = values.ubiquitousItemDownloadingStatus, status != .current {
                    enumerator.skipDescendants()
                    continue
                }
                guard values.isRegularFile == true, let size = values.fileSize else { continue }
                let bytes = Int64(size)
                guard bytes >= minimumBytes else { continue }
                found.append(LargeFile(path: url.path, bytes: bytes))
            }
            if stoppedEarly { break }
        }

        found.sort { $0.bytes > $1.bytes }
        if found.count > maxResults {
            found = Array(found.prefix(maxResults))
        }
        return LargeFileScan(files: found, stoppedEarly: stoppedEarly)
    }
}
