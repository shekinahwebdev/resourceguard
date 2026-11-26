# Permissions and limits

ResourceGuard is not sandboxed. Sandboxing would block the process stats it needs. It also does not request a special entitlement.

## Not required

- Accessibility
- Full Disk Access
- Automation, including control of Safari or Chrome
- Incoming or outgoing network access

Disk, memory, CPU, swap, and pressure come from system calls. Some system processes stay hidden or report no usage. That is a macOS limit, not a missing permission.

## Notifications

The first launch asks for notification permission. If you decline, banners stay off and the window still changes status. You can allow ResourceGuard later in System Settings.

Critical alerts in the Apple sense are not used. Those need an entitlement this app does not have. Urgent memory pressure uses a normal banner and the default sound.

## Launch at login

Launch at login uses `SMAppService`. macOS may ask you to approve the app in **System Settings > General > Login Items**. An ad-hoc signed copy is more likely to register after `ResourceGuard.app` is moved to `/Applications`.

## Other apps

A confirmed Quit calls `terminate()` on that app's process. That is the same request as the app's Quit menu. The app can refuse, or it can show its own save dialog. ResourceGuard does not force-quit.

A confirmed Stop on a development server sends `SIGTERM` only when the process name still matches the one you confirmed. ResourceGuard does not send `SIGKILL`.

These processes are never offered: Finder, Dock, loginwindow, Control Center, Notification Center, WindowManager, Spotlight, and ResourceGuard itself.

## Browser tabs

The advice tells you to close unused tabs yourself. Closing tabs from another app would require Automation permission and could discard unsaved work. ResourceGuard does not do that.

## Files

"Find Large Files" walks Downloads, Desktop, and Documents, skips hidden files and packages, and stops after 20,000 items. It lists regular files of at least 200 MB. "Show" selects the file in Finder. Nothing is deleted, moved, or modified.

iCloud items that are not already downloaded are skipped so the scan does not start a download.
