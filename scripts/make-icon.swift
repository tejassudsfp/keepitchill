// Renders the app icon (a snowflake on a cool gradient) to a 1024px PNG.
// Usage: swift scripts/make-icon.swift <output.png>
import AppKit

let size = 1024.0
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let inset = size * 0.1
let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
NSShadow().with {
    $0.shadowColor = NSColor.black.withAlphaComponent(0.3)
    $0.shadowBlurRadius = 24
    $0.shadowOffset = NSSize(width: 0, height: -10)
}.set()
NSColor.black.setFill()
shape.fill()
NSShadow().set()
NSGradient(colors: [NSColor(calibratedRed: 0.22, green: 0.80, blue: 0.86, alpha: 1),
                    NSColor(calibratedRed: 0.20, green: 0.38, blue: 0.92, alpha: 1)])!
    .draw(in: shape, angle: -65)

let config = NSImage.SymbolConfiguration(pointSize: size * 0.42, weight: .semibold)
    .applying(.init(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "snowflake", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let s = symbol.size
    symbol.draw(in: NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2, width: s.width, height: s.height))
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))

extension NSShadow {
    func with(_ configure: (NSShadow) -> Void) -> NSShadow { configure(self); return self }
}
