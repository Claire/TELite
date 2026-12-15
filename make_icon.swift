#!/usr/bin/env swift
// Generates AppIcon.png (1024×1024) — run once via `make icon`
import AppKit

let size = CGSize(width: 1024, height: 1024)
let img  = NSImage(size: size, flipped: false) { rect in
    // Light blue background with rounded corners
    let blue = NSColor(red: 0.22, green: 0.60, blue: 0.90, alpha: 1)
    blue.setFill()
    NSBezierPath(roundedRect: rect, xRadius: 210, yRadius: 210).fill()

    // Subtle inner gradient highlight
    let grad = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.18),
        NSColor.white.withAlphaComponent(0.0)
    ])
    let highlightRect = NSRect(x: 0, y: rect.height * 0.45,
                                width: rect.width, height: rect.height * 0.55)
    grad?.draw(in: NSBezierPath(roundedRect: highlightRect, xRadius: 210, yRadius: 210),
               angle: 90)

    // "TE" text in white
    let pstyle = NSMutableParagraphStyle()
    pstyle.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 430, weight: .bold),
        .foregroundColor: NSColor.white,
        .paragraphStyle: pstyle,
    ]
    let str = NSAttributedString(string: "TE", attributes: attrs)
    let sz  = str.size()
    str.draw(at: NSPoint(x: (1024 - sz.width) / 2,
                          y: (1024 - sz.height) / 2 + 10))
    return true
}

let bmp = NSBitmapImageRep(data: img.tiffRepresentation!)!
let png = bmp.representation(using: .png, properties: [:])!
let dst = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Sources/TELite/Resources/AppIcon.png")
try! png.write(to: dst)
print("icon → \(dst.path)")
