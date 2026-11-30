import AppKit

let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor(calibratedRed: 0.08, green: 0.39, blue: 0.78, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 202, yRadius: 202).fill()
NSColor.white.setStroke()
let arrow = NSBezierPath()
arrow.lineWidth = 68
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 512, y: 744))
arrow.line(to: NSPoint(x: 512, y: 382))
arrow.move(to: NSPoint(x: 348, y: 546))
arrow.line(to: NSPoint(x: 512, y: 382))
arrow.line(to: NSPoint(x: 676, y: 546))
arrow.move(to: NSPoint(x: 306, y: 314))
arrow.line(to: NSPoint(x: 306, y: 270))
arrow.line(to: NSPoint(x: 718, y: 270))
arrow.line(to: NSPoint(x: 718, y: 314))
arrow.stroke()
image.unlockFocus()
var rect = NSRect(x: 0, y: 0, width: 1024, height: 1024)
let bitmap = NSBitmapImageRep(cgImage: image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!)
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
