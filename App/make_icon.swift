// Renders the app icon (1024 px PNG). Usage: swift make_icon.swift out.png
import AppKit

let size = 1024.0
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let rect = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: 90, dy: 90)
let path = NSBezierPath(roundedRect: rect, xRadius: 190, yRadius: 190)
NSGraphicsContext.current?.saveGraphicsState()
path.addClip()
// Czech flag colours: white top, red bottom, blue wedge
NSColor(red: 0.84, green: 0.08, blue: 0.16, alpha: 1).setFill()
rect.fill()
NSColor.white.setFill()
NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2).fill()
let wedge = NSBezierPath()
wedge.move(to: NSPoint(x: rect.minX, y: rect.minY))
wedge.line(to: NSPoint(x: rect.midX - 40, y: rect.midY))
wedge.line(to: NSPoint(x: rect.minX, y: rect.maxY))
wedge.close()
NSColor(red: 0.07, green: 0.27, blue: 0.53, alpha: 1).setFill()
wedge.fill()
NSGraphicsContext.current?.restoreGraphicsState()
// card with a Č
let card = NSRect(x: 430, y: 300, width: 400, height: 440)
let shadow = NSShadow(); shadow.shadowBlurRadius = 30; shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35); shadow.set()
NSColor.white.setFill()
NSBezierPath(roundedRect: card, xRadius: 48, yRadius: 48).fill()
NSShadow().set()
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 330, weight: .bold),
    .foregroundColor: NSColor(red: 0.07, green: 0.27, blue: 0.53, alpha: 1)]
let s = NSAttributedString(string: "Č", attributes: attrs)
let sz = s.size()
s.draw(at: NSPoint(x: card.midX - sz.width / 2, y: card.midY - sz.height / 2 + 10))
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
