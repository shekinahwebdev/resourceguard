import Foundation

public enum CommandLibrary {
    public static let all: [CommandDefinition] = [
        CommandDefinition(
            id: "du-inspect",
            title: "Measure a folder",
            command: "du -sh '/path'",
            category: .storageInspection,
            purpose: "Show logical size of one directory.",
            explanation: "Replace '/path' with the folder you are investigating.",
            risk: .low,
            expectedOutput: "One line with size and path.",
            consequences: "Read-only."
        ),
        CommandDefinition(
            id: "npm-cache-clean",
            title: "npm cache clean",
            command: "npm cache clean --force",
            category: .cacheMaintenance,
            purpose: "Clear the npm cache.",
            explanation: "npm will re-download packages when needed.",
            risk: .low,
            expectedOutput: "npm reports cache cleared.",
            consequences: "Next installs may take longer."
        ),
        CommandDefinition(
            id: "pnpm-store-prune",
            title: "pnpm store prune",
            command: "pnpm store prune",
            category: .cacheMaintenance,
            purpose: "Remove unreferenced packages from the pnpm store.",
            explanation: "Keeps packages still linked by projects.",
            risk: .low,
            expectedOutput: "List of removed packages.",
            consequences: "May require reinstall for rare edge cases."
        ),
        CommandDefinition(
            id: "brew-cleanup",
            title: "Homebrew cleanup",
            command: "brew cleanup",
            category: .cacheMaintenance,
            purpose: "Remove stale Homebrew downloads.",
            explanation: "Does not uninstall formulae.",
            risk: .low,
            expectedOutput: "Freed disk space summary.",
            consequences: "Old package versions are removed."
        ),
        CommandDefinition(
            id: "docker-system-df",
            title: "Docker disk usage",
            command: "docker system df",
            category: .developerDiagnostics,
            purpose: "Inspect Docker image, container, and volume usage.",
            explanation: "Read-only summary.",
            risk: .low,
            prerequisites: "Docker CLI available.",
            expectedOutput: "Table of Docker disk categories.",
            consequences: nil
        ),
        CommandDefinition(
            id: "simctl-unavailable",
            title: "List unavailable simulators",
            command: "xcrun simctl delete unavailable",
            category: .developerDiagnostics,
            purpose: "Remove simulator devices marked unavailable.",
            explanation: "Dry inspection: run `xcrun simctl list devices` first.",
            risk: .moderate,
            prerequisites: "Quit Simulator.",
            expectedOutput: "Unavailable devices removed.",
            consequences: "Those simulator devices cannot be restored."
        ),
        CommandDefinition(
            id: "df-home",
            title: "Disk free on home volume",
            command: "df -h ~",
            category: .systemDiagnostics,
            purpose: "Show free space on the volume containing your home folder.",
            explanation: "Matches what most apps report.",
            risk: .low,
            expectedOutput: "Filesystem and available blocks.",
            consequences: nil
        ),
        CommandDefinition(
            id: "tmutil-listlocalsnapshots",
            title: "Local Time Machine snapshots",
            command: "tmutil listlocalsnapshots /",
            category: .storageVerification,
            purpose: "List local APFS snapshots that may hold purgeable space.",
            explanation: "Does not delete snapshots.",
            risk: .low,
            expectedOutput: "Snapshot names or none.",
            consequences: nil
        ),
        CommandDefinition(
            id: "du-downloads",
            title: "Measure Downloads",
            command: "du -sh ~/Downloads",
            category: .storageInspection,
            purpose: "Quick size check of the Downloads folder.",
            explanation: "Read-only.",
            risk: .low,
            expectedOutput: "One line with size.",
            consequences: nil
        ),
        CommandDefinition(
            id: "xcode-deriveddata-list",
            title: "List DerivedData projects",
            command: "ls -1 ~/Library/Developer/Xcode/DerivedData",
            category: .developerDiagnostics,
            purpose: "See which Xcode projects have intermediate build output.",
            explanation: "Inspect before manual cleanup in Finder.",
            risk: .low,
            prerequisites: "Quit Xcode if you plan to delete folders afterward.",
            expectedOutput: "Folder names per Xcode project.",
            consequences: nil
        ),
        CommandDefinition(
            id: "pip-cache-inspect",
            title: "pip cache info",
            command: "python3 -m pip cache info",
            category: .developerDiagnostics,
            purpose: "Show pip cache location and size when pip is available.",
            explanation: "Does not remove wheels.",
            risk: .low,
            expectedOutput: "Cache directory and package count.",
            consequences: nil
        ),
        CommandDefinition(
            id: "gradle-clean-dry",
            title: "Gradle clean help",
            command: "./gradlew clean --dry-run",
            category: .cacheMaintenance,
            purpose: "See what Gradle would remove without executing cleanup.",
            explanation: "Run from a Gradle project root. Requires Gradle wrapper.",
            risk: .moderate,
            prerequisites: "Project uses Gradle.",
            expectedOutput: "Tasks Gradle would run.",
            consequences: nil
        ),
    ]

    public static func command(id: String) -> CommandDefinition? {
        all.first { $0.id == id }
    }

    public static func resolvedCleanup(id: String, path: String? = nil) -> String? {
        guard let definition = command(id: id) else { return nil }
        if let path, let escaped = PathSafety.shellEscape(path) {
            return definition.command.replacingOccurrences(of: "'/path'", with: escaped)
        }
        return definition.command
    }
}