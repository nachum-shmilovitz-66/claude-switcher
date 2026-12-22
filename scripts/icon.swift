// Draws the app icon (two overlapping speech bubbles) as a 1024 px PNG: swift scripts/icon.swift out.png
import AppKit

let side = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.56, blue: 1, alpha: 1),
           ending: NSColor(srgbRed: 0.27, green: 0.24, blue: 0.80, alpha: 1))!.draw(in: body, angle: -60)

func bubble(_ rect: NSRect, tailLeft: Bool) -> NSBezierPath {
    let path = NSBezierPath(roundedRect: rect, xRadius: 90, yRadius: 90)
    let x = tailLeft ? rect.minX + 85 : rect.maxX - 85
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: x - 45, y: rect.minY + 30))
    tail.line(to: NSPoint(x: x + (tailLeft ? -35 : 35), y: rect.minY - 75))
    tail.line(to: NSPoint(x: x + 45, y: rect.minY + 30))
    tail.close()
    path.append(tail)
    return path
}
NSColor.white.withAlphaComponent(0.55).setFill()
bubble(NSRect(x: 225, y: 500, width: 400, height: 280), tailLeft: true).fill()
let front = bubble(NSRect(x: 390, y: 340, width: 410, height: 285), tailLeft: false)
NSColor(srgbRed: 0.24, green: 0.36, blue: 0.89, alpha: 1).setStroke()
front.lineWidth = 48
front.stroke()
NSColor.white.setFill()
front.fill()

try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
