// Draws the app icon (1024 px) as PNG: a navy macOS-style squircle with a white staff, treble clef and notes.
// Usage: swift scripts/icon/make-icon.swift <out.png>
import AppKit

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Apple's icon grid: 824 px body, centred, ~185 px corner radius, soft shadow.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(shape); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                      colors: [NSColor(srgbRed: 0.16, green: 0.22, blue: 0.42, alpha: 1).cgColor,
                               NSColor(srgbRed: 0.05, green: 0.07, blue: 0.16, alpha: 1).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

// Staff: five lines.
let white = NSColor(srgbRed: 0.97, green: 0.97, blue: 1, alpha: 1)
let gap = 62.0, top = 600.0, left = 150.0, right = 874.0
ctx.setStrokeColor(white.withAlphaComponent(0.9).cgColor); ctx.setLineWidth(9)
for i in 0..<5 { let y = top - Double(i) * gap; ctx.move(to: CGPoint(x: left, y: y)); ctx.addLine(to: CGPoint(x: right, y: y)) }
ctx.strokePath()

// Treble clef from Apple Symbols / Bravura-like system glyph.
let clef = NSAttributedString(string: "\u{1D11E}", attributes: [
    .font: NSFont(name: "Apple Symbols", size: 540) ?? NSFont.systemFont(ofSize: 540),
    .foregroundColor: white])
let cb = clef.boundingRect(with: .zero, options: [.usesDeviceMetrics])
clef.draw(at: NSPoint(x: 205 - cb.minX, y: (top - 2 * gap) - cb.midY - 105))

// Two beamed eighth notes in gold (the "companion" accent).
let gold = NSColor(srgbRed: 0.98, green: 0.76, blue: 0.30, alpha: 1)
ctx.setFillColor(gold.cgColor); ctx.setStrokeColor(gold.cgColor)
func head(_ x: Double, _ y: Double) {
    ctx.saveGState(); ctx.translateBy(x: x, y: y); ctx.rotate(by: -0.35)
    ctx.fillEllipse(in: CGRect(x: -46, y: -32, width: 92, height: 64)); ctx.restoreGState()
}
let n1 = (x: 560.0, y: top - 3 * gap), n2 = (x: 740.0, y: top - 2 * gap)
head(n1.x, n1.y); head(n2.x, n2.y)
ctx.setLineWidth(12)
let s1 = n1.x + 40, s2 = n2.x + 40, b1 = n1.y + 250, b2 = n2.y + 250
ctx.move(to: CGPoint(x: s1, y: n1.y + 10)); ctx.addLine(to: CGPoint(x: s1, y: b1 - 22))
ctx.move(to: CGPoint(x: s2, y: n2.y + 10)); ctx.addLine(to: CGPoint(x: s2, y: b2 - 22))
ctx.strokePath()
let beam = CGMutablePath()
beam.move(to: CGPoint(x: s1 - 6, y: b1)); beam.addLine(to: CGPoint(x: s2 + 6, y: b2))
beam.addLine(to: CGPoint(x: s2 + 6, y: b2 - 44)); beam.addLine(to: CGPoint(x: s1 - 6, y: b1 - 44)); beam.closeSubpath()
ctx.addPath(beam); ctx.fillPath()
ctx.restoreGState()
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
