# ResourceGuard

<p align="center">
  <img src="docs/assets/resourceguard-icon.png" alt="ResourceGuard" width="128">
</p>

**Stay ahead of system slowdowns.**

ResourceGuard is a small native macOS app that watches memory, disk, and CPU on your Mac and warns you before the machine becomes hard to use. It is a personal productivity tool: no account, no network requests, and no telemetry.

![ResourceGuard showing memory pressure, swap, disk, CPU, and the apps using the most memory](docs/images/resourceguard.png)

## Features

- Memory use, macOS memory pressure, swap, free disk space, and CPU
- Top apps by estimated memory, with CPU since the last check
- Native notifications after sustained pressure, with a cooldown so warnings do not repeat
- Snooze, configurable thresholds, and a configurable check interval
- Advice when resources are tight: save your work, quit unused apps, stop unused development servers, close browser tabs yourself, and review large files
- A normal Quit or Stop only after you confirm
- Optional launch at login

ResourceGuard does not promise that a Mac will never freeze. It tries to warn you early enough to save your work and close what you no longer need.

## Requirements

- macOS 14 or later
- Xcode with Swift 6, or the Swift toolchain that comes with it

## Install

```bash
git clone https://github.com/shekinahwebdev/resourceguard.git
cd resourceguard
swift test
./scripts/package-app.sh
open build/ResourceGuard.app
```

`./scripts/package-app.sh` builds a release binary at `build/ResourceGuard.app`, compiles the icon catalog Notification Center needs, and ad-hoc signs the bundle for use on your Mac. Add `--open` to build and launch in one step.

`build/` and `.build/` are generated locally and are not part of the repository.

Use the `.app` bundle for Finder launch, notifications, login items, and normal relaunch. `swift run` is only a quick development check. System features such as notification icons are unreliable outside an app bundle.

The packaged app opens a window and adds a shield to the menu bar. That shield stays monochrome while the Mac is healthy, turns amber for a warning, and red when usage is critical. A crowded menu bar can still hide it. The Dock icon opens the window. Closing the window leaves ResourceGuard running.

To verify notifications without stressing the Mac, open **Settings** and choose **Send test notification**.

Launch at login is more reliable after you move `ResourceGuard.app` into `/Applications`, then turn the setting on and approve it under **System Settings > General > Login Items**.

## Default warnings

| Condition | What happens |
| --- | --- |
| Less than 10 GB free | Warning on the next check |
| Less than 5 GB free | Critical warning on the next check |
| CPU above 80% | Warning after 3 checks in a row (about 60 seconds at the default interval) |
| Memory pressure Warning | Warning after 3 checks in a row |
| Memory pressure Urgent or Critical | Warning on the next check |
| Swap above 2 GB | The status changes and the advice mentions swap. There is no separate swap notification |

Checks run every 20 seconds. The same notification will not repeat for 30 minutes. All of these values can be changed in Settings.

## Safety

ResourceGuard reads local system stats. It does not need Accessibility, Full Disk Access, or Automation permission.

- **Quit** sends the same request as an app's own Quit menu, and only after you confirm. The app can still ask you to save.
- **Stop** on a development server sends a normal terminate request after you confirm.
- Browser tabs are a recommendation. ResourceGuard does not close them.
- Large-file search lists files of 200 MB or more in Downloads, Desktop, and Documents. Showing one in Finder does not delete it.
- Finder, the Dock, and ResourceGuard itself are never offered as quit targets.

Details are in [docs/permissions.md](docs/permissions.md).

## Development

```bash
swift test
swift build -c release
```

The alert rules and recovery advice are covered by unit tests. One test samples the Mac you are on and checks that the numbers are plausible.

See [docs/architecture.md](docs/architecture.md), [docs/roadmap.md](docs/roadmap.md), and [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
