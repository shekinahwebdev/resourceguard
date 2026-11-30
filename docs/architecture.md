# Architecture

ResourceGuard is a SwiftPM executable with a small core library. The release app bundle is assembled by `scripts/package-app.sh` as `build/ResourceGuard.app`. Packaging copies `Resources/Info.plist`, `AppIcon.icns`, a compiled `Assets.car` for Notification Center, and ad-hoc signs the bundle. There is no database and no network client.

## Layout

| Path | Role |
| --- | --- |
| `Sources/ResourceGuardCore` | Sampling, thresholds, alerts, and recovery advice |
| `Sources/ResourceGuard` | SwiftUI window, menu bar, settings, notifications, and quit requests |
| `Tests/ResourceGuardTests` | Alert rules, recovery copy, and a live sample sanity check |
| `Resources/Info.plist` | Bundle identity for the packaged app |

## Sampling

`SystemSampler` takes one sample on a timer. The default interval is 20 seconds, and the shortest allowed interval is 10 seconds.

Each sample reads:

- Disk free space from the home volume's available capacity for important use
- Memory and compressor stats from `host_statistics64`
- Memory pressure from `kern.memorystatus_vm_pressure_level`
- Swap from `vm.swapusage`
- CPU from the delta in `host_processor_info` tick counters
- Per-process footprint and CPU time from `proc_pid_rusage`, grouped by app bundle where the path or responsible process allows it

The first CPU sample only stores a baseline. Later samples compare against it. A manual refresh sooner than about 0.4 seconds does not invent a new CPU percentage.

App memory is an estimate. Helper processes are grouped into the parent app when the executable path, parent process, or responsible pid identifies that app. Some helpers still appear on their own when macOS does not expose that relationship.

## Alerts

`AlertEngine` is pure and holds the streak and cooldown state.

- Disk warnings use the current sample. Free space does not spike.
- CPU and elevated memory pressure must stay over the threshold for the configured number of checks.
- Urgent and critical memory pressure notify on the next check.
- High swap changes the health status and the advice. It does not send its own notification.
- A delivered warning is suppressed until the cooldown ends. A worse disk or memory state can still notify during that cooldown.
- Snooze and the notifications switch suppress banners. The window still shows the current status.

## Interface

The same SwiftUI view is used for the window and the menu-bar panel. Settings are stored in `UserDefaults`. Notifications use `UserNotifications` and are delivered only after the person allows them.

## What the app will not do

The recovery advisor returns text. The only actions that touch another process are a confirmed `NSRunningApplication.terminate()` for an app, or a confirmed `SIGTERM` for a development server. Neither path uses `SIGKILL` or `forceTerminate()`.
