# Contributing

ResourceGuard should stay small, local, and predictable. Issues and pull requests are welcome.

## Setup

1. Clone the repository.
2. Run `swift test`.
3. Run `./scripts/package-app.sh` and open `build/ResourceGuard.app` when you need to check the interface.

Use macOS 14 or later and Swift 6.

## What fits this project

- Fixes for wrong or noisy readings
- Clearer warnings and recovery advice
- Lower CPU or memory use
- Tests for the alert rules

## What does not fit

- Network requests, accounts, analytics, or telemetry
- New dependencies or a non-native UI toolkit
- Automatic force-quit, tab closing, or file deletion
- Background work that polls faster than the user's chosen interval

Quit and stop actions must stay behind an explicit confirmation. A change that can affect another app needs a description of that behavior in the pull request.

## Pull requests

- Keep the change focused.
- Add or update tests when you change alert or recovery behavior.
- Run `swift test` before opening the pull request.
- Do not commit `.build/`, `build/`, `dist/`, `.swiftpm/`, or `xcuserdata/`.
- Do not include secrets, personal paths, or machine-specific screenshots that show private file names.

## Reporting issues

Describe your macOS version, what ResourceGuard showed, and what Activity Monitor or System Settings showed at the same time. Memory figures in ResourceGuard are estimates.
