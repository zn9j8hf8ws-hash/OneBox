import AppKit
import Foundation

let side = 1024
let image = NSImage(size: NSSize(width: side, height: side))
image.lockFocus()

let rounded = NSBezierPath(
    roundedRect: NSRect(x: 72, y: 72, width: 880, height: 880),
    xRadius: 190,
    yRadius: 190
)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.04, green: 0.43, blue: 0.96, alpha: 1),
    NSColor(calibratedRed: 0.28, green: 0.76, blue: 1.0, alpha: 1)
])!
gradient.draw(in: rounded, angle: -45)

NSColor.white.withAlphaComponent(0.96).setStroke()
let box = NSBezierPath(
    roundedRect: NSRect(x: 292, y: 316, width: 440, height: 356),
    xRadius: 58,
    yRadius: 58
)
box.lineWidth = 34
box.stroke()

let lid = NSBezierPath()
lid.move(to: NSPoint(x: 292, y: 548))
lid.line(to: NSPoint(x: 732, y: 548))
lid.lineWidth = 32
lid.stroke()

let handle = NSBezierPath(
    roundedRect: NSRect(x: 433, y: 630, width: 158, height: 58),
    xRadius: 29,
    yRadius: 29
)
handle.lineWidth = 30
handle.stroke()

let dot = NSBezierPath(ovalIn: NSRect(x: 480, y: 420, width: 64, height: 64))
NSColor.white.withAlphaComponent(0.96).setFill()
dot.fill()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Could not render icon")
}
try png.write(to: URL(fileURLWithPath: "/tmp/onebox-icon.png"))
