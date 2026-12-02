import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("usage: capture-window.swift <window title> <output.png>\n", stderr)
    exit(1)
}
let title = args[1]
let out = URL(fileURLWithPath: args[2])

guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
    fputs("no windows\n", stderr)
    exit(2)
}

var windowID: CGWindowID?
for entry in windowList {
    let name = entry[kCGWindowName as String] as? String ?? ""
    let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
    guard name == title, owner == "ResourceGuard" else { continue }
    if let id = entry[kCGWindowNumber as String] as? UInt32 {
        windowID = id
        break
    }
}

guard let windowID,
      let image = CGWindowListCreateImage(.null, .optionIncludingWindow, windowID, [.boundsIgnoreFraming]) else {
    fputs("capture failed for \(title)\n", stderr)
    exit(3)
}

guard let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    exit(4)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { exit(5) }
print(out.path)