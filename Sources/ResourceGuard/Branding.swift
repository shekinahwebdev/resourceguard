import AppKit

@MainActor
enum Branding {
    static let amber = NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1)
    static let critical = NSColor(srgbRed: 239 / 255, green: 68 / 255, blue: 68 / 255, alpha: 1)

    static let tagline = "Stay ahead of system slowdowns."
    static let summary = "ResourceGuard is a lightweight, privacy-first macOS utility that monitors system resources and provides proactive warnings when memory pressure, disk storage or CPU usage becomes concerning."
    static let repository = URL(string: "https://github.com/shekinahwebdev/resourceguard")!

    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        if let short, short.isEmpty == false {
            return short
        }
        return "0.2.0"
    }

    static func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "ResourceGuard",
            .applicationVersion: version,
            .credits: credits(),
        ]
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            options[.applicationIcon] = icon
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    private static func credits() -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 2
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
        let text = NSMutableAttributedString()
        text.append(NSAttributedString(string: tagline + "\n\n", attributes: body))
        text.append(NSAttributedString(string: summary + "\n\n", attributes: body))
        text.append(NSAttributedString(
            string: "github.com/shekinahwebdev/resourceguard\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .link: repository,
                .foregroundColor: NSColor.linkColor,
                .paragraphStyle: style,
            ]
        ))
        text.append(NSAttributedString(string: "Released under the MIT License.", attributes: body))
        return text
    }
}
