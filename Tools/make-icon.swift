import AppKit

// Renders the app icon (rounded gradient tile + ">_" prompt glyph) to a PNG.
// Usage: make-icon <output.png> [size]

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: make-icon <out.png> [size]\n".utf8))
    exit(1)
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let size = CommandLine.arguments.count >= 3 ? (Int(CommandLine.arguments[2]) ?? 1024) : 1024
let s = CGFloat(size)

let image = NSImage(size: NSSize(width: s, height: s))
image.lockFocus()

let rect = NSRect(x: 0, y: 0, width: s, height: s)
let radius = s * 0.22

// Background tile: blue gradient with rounded corners.
let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.42, green: 0.55, blue: 1.00, alpha: 1),
    NSColor(calibratedRed: 0.16, green: 0.24, blue: 0.72, alpha: 1),
])!
gradient.draw(in: bg, angle: -90)

// Subtle inner highlight.
NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
let inner = NSBezierPath(roundedRect: rect.insetBy(dx: s * 0.02, dy: s * 0.02),
                         xRadius: radius * 0.88, yRadius: radius * 0.88)
inner.lineWidth = s * 0.012
inner.stroke()

// Glyph: terminal prompt ">_"
let font = NSFont.monospacedSystemFont(ofSize: s * 0.52, weight: .bold)
let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
let str = NSAttributedString(string: ">_", attributes: attrs)
let strSize = str.size()
str.draw(at: NSPoint(x: (s - strSize.width) / 2, y: (s - strSize.height) / 2 - s * 0.03))

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("failed to render icon\n".utf8))
    exit(2)
}
try! png.write(to: out)
print("icon written: \(out.path)")
