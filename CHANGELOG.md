# Changelog

## 0.2.0 — 2026-12-02

Storage Intelligence release. System monitoring from 0.1.0 is unchanged in spirit; large-file search is now part of the storage workspace.

### Added

- **Storage Intelligence** window with Overview, Storage Explorer, Developer Storage, Recommendations, Command Assistant, and Storage History.
- **Quick Scan** (default, partial) and **Deep Scan** (optional, bounded); scans do not run at launch.
- **Storage Explorer**: folder picker, breadcrumbs, measured children, partial vs complete labeling, reveal in Finder, copy path and inspection commands.
- **Custom scan locations** persisted locally; removing a location does not delete files.
- **Developer storage detection** for common tool caches and project artifacts (Xcode, simulators, npm/pnpm, Homebrew, Docker, Cursor logs/cache subsets, Python venvs, MongoDB binaries cache, and more).
- **Command Assistant**: searchable, reviewed command library; copy only, no execution.
- **Storage history** (last 20 entries) and growth comparison between comparable complete scans.
- Disk notifications include **Open Storage Intelligence**; optional scan-complete and growth notifications with sound toggle in Settings.
- Menu bar **Storage…** shortcut and **Storage Intelligence…** in advice.

### Safety

- No automatic deletion, no shell command execution, no new network access.
- MongoDB database paths are never recommended for cleanup.
- Path normalization, volume boundaries, symlink skipping, and POSIX shell escaping for copied commands.

### Fixed

- Hard-link double counting in directory size walks (inode / file resource identifier deduplication).
- Deep scans now mark **partial** when any measurement hits visit or depth budgets.
- Volume boundary checks when the volume URL is unavailable.

## 0.1.0 — 2026-11-26

First public MVP.

- Monitor memory, macOS memory pressure, swap, free disk space, and CPU.
- Show the apps and development servers using the most memory.
- Notify after sustained CPU or memory pressure, and immediately for low disk or critical memory pressure.
- Cooldown and snooze so warnings do not repeat.
- Settings for thresholds, check interval, notifications, and launch at login.
- Recovery advice, confirmed normal quit, and an on-demand large-file list that does not delete anything.
- Window and Dock icon, plus an RG menu-bar item.