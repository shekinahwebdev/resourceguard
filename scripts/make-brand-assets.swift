import AppKit

/// Builds the ResourceGuard icon, menu-bar reference, and GitHub images
/// from the supplied logo. Uses AppKit only.

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let sourceURL = root.appendingPathComponent("image.png")
guard let source = NSImage(contentsOf: sourceURL),
      let tiff = source.tiffRepresentation,
      let sourceRep = NSBitmapImageRep(data: tiff) else {
    fputs("Could not read image.png\n", stderr)
    exit(1)
}

let width = sourceRep.pixelsWide
let height = sourceRep.pixelsHigh
guard let rgba = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: width * 4,
    bitsPerPixel: 32
), let pixels = rgba.bitmapData else {
    fputs("Could not allocate bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rgba)
NSGraphicsContext.current?.imageInterpolation = .none
source.draw(
    in: NSRect(x: 0, y: 0, width: width, height: height),
    from: .zero,
    operation: .copy,
    fraction: 1
)
NSGraphicsContext.restoreGraphicsState()

func chroma(_ offset: Int) -> Int {
    let r = Int(pixels[offset])
    let g = Int(pixels[offset + 1])
    let b = Int(pixels[offset + 2])
    return max(r, g, b) - min(r, g, b)
}

var background = [Bool](repeating: false, count: width * height)
var queue = [Int]()
queue.reserveCapacity(width * 2)

func consider(_ index: Int) {
    if background[index] { return }
    let offset = index * 4
    let minimum = min(Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
    // The supplied artwork sits on white with a soft gray drop shadow.
    // Both are neutral and lighter than the graphite squircle, so a
    // flood fill from the edges removes them without entering the icon.
    if chroma(offset) < 22 && minimum > 128 {
        background[index] = true
        queue.append(index)
    }
}

for x in 0..<width {
    consider(x)
    consider((height - 1) * width + x)
}
for y in 0..<height {
    consider(y * width)
    consider(y * width + width - 1)
}

var head = 0
while head < queue.count {
    let index = queue[head]
    head += 1
    let x = index % width
    let y = index / width
    if x > 0 { consider(index - 1) }
    if x + 1 < width { consider(index + 1) }
    if y > 0 { consider(index - width) }
    if y + 1 < height { consider(index + width) }
}

for index in 0..<(width * height) where background[index] {
    let offset = index * 4
    pixels[offset] = 0
    pixels[offset + 1] = 0
    pixels[offset + 2] = 0
    pixels[offset + 3] = 0
}

for _ in 0..<4 {
        var updates = [(Int, UInt8, Float)]()
    for y in 1..<(height - 1) {
        for x in 1..<(width - 1) {
            let index = y * width + x
            let offset = index * 4
            if pixels[offset + 3] == 0 { continue }
            let neighbors = [index - 1, index + 1, index - width, index + width]
            guard neighbors.contains(where: { pixels[$0 * 4 + 3] == 0 }) else { continue }
            if chroma(offset) >= 18 { continue }
            let maximum = max(Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
            guard maximum > 120 else { continue }
            let alpha = UInt8(max(0, 255 - maximum))
            let factor = Float(alpha) / 255
            updates.append((offset, alpha, factor))
        }
    }
    for (offset, alpha, factor) in updates {
        pixels[offset] = UInt8(Float(pixels[offset]) * factor)
        pixels[offset + 1] = UInt8(Float(pixels[offset + 1]) * factor)
        pixels[offset + 2] = UInt8(Float(pixels[offset + 2]) * factor)
        pixels[offset + 3] = alpha
    }
}

func pngData(_ rep: NSBitmapImageRep) -> Data {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Could not encode PNG\n", stderr)
        exit(1)
    }
    return data
}

func scaled(_ source: NSBitmapImageRep, pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: pixels * 4,
        bitsPerPixel: 32
    )!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let assets = root.appendingPathComponent("docs/assets", isDirectory: true)
let resources = root.appendingPathComponent("Resources", isDirectory: true)
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

let logo = scaled(rgba, pixels: 1024)
try pngData(logo).write(to: assets.appendingPathComponent("resourceguard-logo.png"))
try pngData(scaled(rgba, pixels: 512)).write(to: assets.appendingPathComponent("resourceguard-icon.png"))

let bannerWidth = 1280
let bannerHeight = 640
let bannerRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: bannerWidth,
    pixelsHigh: bannerHeight,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: bannerWidth * 4,
    bitsPerPixel: 32
)!
bannerRep.size = NSSize(width: bannerWidth, height: bannerHeight)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bannerRep)
NSColor(srgbRed: 24 / 255, green: 24 / 255, blue: 27 / 255, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: bannerWidth, height: bannerHeight).fill()
logo.draw(in: NSRect(x: 72, y: 110, width: 420, height: 420))
let title = NSAttributedString(
    string: "ResourceGuard",
    attributes: [
        .font: NSFont.systemFont(ofSize: 72, weight: .semibold),
        .foregroundColor: NSColor.white,
    ]
)
let tagline = NSAttributedString(
    string: "Stay ahead of system slowdowns.",
    attributes: [
        .font: NSFont.systemFont(ofSize: 30, weight: .medium),
        .foregroundColor: NSColor(srgbRed: 245 / 255, green: 158 / 255, blue: 11 / 255, alpha: 1),
    ]
)
title.draw(at: NSPoint(x: 540, y: 330))
tagline.draw(at: NSPoint(x: 540, y: 270))
NSGraphicsContext.restoreGraphicsState()
try pngData(bannerRep).write(to: assets.appendingPathComponent("resourceguard-banner.png"))

let iconset = root.appendingPathComponent("Resources/AppIcon.iconset", isDirectory: true)
let catalog = root.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try? FileManager.default.removeItem(at: catalog)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
let sizes = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]
for (pixels, name) in sizes {
    let data = pngData(scaled(rgba, pixels: pixels))
    try data.write(to: iconset.appendingPathComponent(name))
    try data.write(to: catalog.appendingPathComponent(name))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
if iconutil.terminationStatus != 0 {
    fputs("iconutil failed\n", stderr)
    exit(iconutil.terminationStatus)
}
try? FileManager.default.removeItem(at: iconset)

print("Wrote AppIcon.icns and docs/assets")
