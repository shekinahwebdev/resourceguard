# Roadmap

v0.2.0 adds **Storage Intelligence** (bounded scans, developer storage, copy-only commands). v0.1.0 monitoring behavior is unchanged. Later versions should stay local and lightweight.

## Near term

- Group more helper processes so one app does not appear as several rows
- Make the menu-bar item easier to find on a crowded menu bar
- Compare readings with Activity Monitor and tighten the memory estimate
- Add a signed, notarized build for people who do not want to compile it

## Later

- A short on-device history so a warning can mention that pressure has been rising, not only that it is high now
- Clearer separation between apps you opened and background helpers
- A way to ignore specific apps in the quit suggestions

These ideas are not scheduled, and none of them should add network access, telemetry, or automatic force-quit.

ResourceGuard should keep warning early. It should not claim that a Mac will never become unresponsive.
