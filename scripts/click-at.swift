import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 3 else { exit(1) }
let x = CGFloat(Double(args[1]) ?? 0)
let y = CGFloat(Double(args[2]) ?? 0)

func post(_ type: CGEventType) {
    guard let down = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left) else { return }
    down.post(tap: .cghidEventTap)
}

post(.leftMouseDown)
usleep(40_000)
post(.leftMouseUp)