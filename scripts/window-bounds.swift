import CoreGraphics
import Foundation

let title = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Storage Intelligence"
guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
    exit(1)
}
for entry in list {
    let name = entry[kCGWindowName as String] as? String ?? ""
    let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
    guard name == title, owner == "ResourceGuard" else { continue }
    if let b = entry[kCGWindowBounds as String] as? [String: CGFloat] {
        let x = Int(b["X"] ?? 0)
        let y = Int(b["Y"] ?? 0)
        let w = Int(b["Width"] ?? 0)
        let h = Int(b["Height"] ?? 0)
        print("\(x),\(y),\(w),\(h)")
        exit(0)
    }
}
exit(2)