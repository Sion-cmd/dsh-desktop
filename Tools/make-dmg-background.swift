import AppKit

// Renders the DMG window background (660x400): a light gradient with a
// title and install hint. The app icon itself is drawn by Finder at the
// positions set in the .DS_Store, so this image stays icon-free.
// Usage: make-dmg-background <output.png>

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: make-dmg-background <out.png>\n".utf8))
    exit(1)
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let w: CGFloat = 660
let h: CGFloat = 400

let image = NSImage(size: NSSize(width: w, height: h))
image.lockFocus()

// Background gradient (light, Finder-like).
let bg = NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h))
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.96, green: 0.97, blue: 1.00, alpha: 1),
    NSColor(calibratedRed: 0.89, green: 0.92, blue: 0.99, alpha: 1),
])!
gradient.draw(in: bg, angle: -90)

// Accent line under the title.
NSColor(calibratedRed: 0.31, green: 0.44, blue: 1.00, alpha: 0.9).setFill()
NSBezierPath(rect: NSRect(x: 40, y: 286, width: 200, height: 3)).fill()

// Title.
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 30, weight: .bold),
    .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.16, blue: 0.30, alpha: 1),
]
let title = NSAttributedString(string: "DeepSeek Harness", attributes: titleAttrs)
title.draw(at: NSPoint(x: 40, y: 305))

// Hint (bilingual).
let hintAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 14),
    .foregroundColor: NSColor(calibratedWhite: 0.35, alpha: 1),
]
let hint = NSAttributedString(string: "拖入 Applications 文件夹以完成安装\nDrag DeepSeek Harness into the Applications folder", attributes: hintAttrs)
hint.draw(at: NSPoint(x: 40, y: 236))

// Footnote.
let footAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 11),
    .foregroundColor: NSColor(calibratedWhite: 0.55, alpha: 1),
]
let foot = NSAttributedString(string: "v1.3.0  ·  DeepSeek Harness Desktop", attributes: footAttrs)
foot.draw(at: NSPoint(x: 40, y: 22))

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("failed to render background\n".utf8))
    exit(2)
}
try! png.write(to: out)
print("background written: \(out.path)")
