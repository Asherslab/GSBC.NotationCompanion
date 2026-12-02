import Foundation
import CoreGraphics
import Accelerate
import NotationModel

/// A finished output frame: BGRA, premultiplied (for display) with a straight-alpha copy for NDI.
public final class Frame: @unchecked Sendable {
    public let width: Int, height: Int, stride: Int
    /// Premultiplied BGRA, as CoreGraphics draws it (use for on-screen preview and Syphon).
    public let premultiplied: CGImage
    /// Straight-alpha BGRA bytes, as NDI's BGRA FourCC expects.
    public let straight: UnsafeMutableRawPointer

    init(width: Int, height: Int, stride: Int, premultiplied: CGImage, straight: UnsafeMutableRawPointer) {
        self.width = width; self.height = height; self.stride = stride
        self.premultiplied = premultiplied; self.straight = straight
    }

    deinit { straight.deallocate() }
}

/// Lays rendered line images out on an output frame according to the style.
public enum FrameCompositor {
    /// `slots`: how many lines the layout is sized for. Pass the style's lines-per-screen so a song's last,
    /// shorter screen keeps the same staff size instead of growing to fill the space.
    public static func compose(lines: [CGImage], slots: Int? = nil, width: Int, height: Int, style: NotationStyle) -> Frame {
        let stride = width * 4
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: stride, space: cs, bitmapInfo: info)!
        ctx.interpolationQuality = .high

        if style.backgroundOpaque, let bg = RGBA(hex: style.backgroundColor) {
            ctx.setFillColor(CGColor(srgbRed: bg.r, green: bg.g, blue: bg.b, alpha: bg.a))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        } else {
            ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        }

        if !lines.isEmpty {
            let W = Double(width), H = Double(height)
            let availW = W * (1 - 2 * style.horizontalMargin)
            let availH = H * (1 - 2 * style.verticalMargin)
            let gap = H * style.lineGap
            // One scale for every line so staves are the same size on screen; fit both width and total height.
            let n = max(lines.count, slots ?? lines.count)
            let maxW = lines.map { Double($0.width) }.max()!
            // Size as if every slot held the tallest line, so all screens of a song share one scale.
            let maxH = lines.map { Double($0.height) }.max()!
            let totalH = lines.map { Double($0.height) }.reduce(0, +)
            let scale = min(availW / maxW, (availH - gap * Double(n - 1)) / (maxH * Double(n)))
            let blockH = totalH * scale + gap * Double(lines.count - 1)
            var top: Double
            switch style.verticalAlignment {
            case .top: top = H * style.verticalMargin
            case .center: top = (H - blockH) / 2
            case .bottom: top = H - H * style.verticalMargin - blockH
            }
            if let panel = style.panelColor.flatMap(RGBA.init(hex:)) {
                let pad = H * 0.02
                let r = CGRect(x: W * style.horizontalMargin - pad, y: H - (top + blockH) - pad, width: availW + 2 * pad, height: blockH + 2 * pad)
                ctx.setFillColor(CGColor(srgbRed: panel.r, green: panel.g, blue: panel.b, alpha: panel.a))
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: pad, cornerHeight: pad, transform: nil)); ctx.fillPath()
            }
            for img in lines {
                let w = Double(img.width) * scale, h = Double(img.height) * scale
                let x = (W - w) / 2
                // CoreGraphics origin is bottom-left.
                ctx.draw(img, in: CGRect(x: x, y: H - top - h, width: w, height: h))
                top += h + gap
            }
        }

        let image = ctx.makeImage()!
        let straight = UnsafeMutableRawPointer.allocate(byteCount: stride * height, alignment: 64)
        var src = vImage_Buffer(data: ctx.data, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
        var dst = vImage_Buffer(data: straight, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
        // Memory order is B,G,R,A; alpha is the last byte, as vImage's RGBA8888 variant expects.
        vImageUnpremultiplyData_RGBA8888(&src, &dst, vImage_Flags(kvImageNoFlags))
        return Frame(width: width, height: height, stride: stride, premultiplied: image, straight: straight)
    }

    /// An empty (transparent or background-coloured) frame.
    public static func blank(width: Int, height: Int, style: NotationStyle) -> Frame {
        compose(lines: [], slots: nil, width: width, height: height, style: style)
    }
}

/// Shared geometry so lines are rendered at the size and shape they'll be shown at.
public enum OutputGeometry {
    /// Pixel width a line should be rasterised at for this output.
    public static func lineWidth(width: Int, style: NotationStyle) -> Int {
        Int(Double(width) * (1 - 2 * style.horizontalMargin))
    }

    /// width / height of one line's slot when `linesPerScreen` lines share the output.
    public static func slotAspect(width: Int, height: Int, style: NotationStyle) -> Double {
        let n = Double(max(1, style.linesPerScreen))
        let availW = Double(width) * (1 - 2 * style.horizontalMargin)
        let availH = Double(height) * (1 - 2 * style.verticalMargin) - Double(height) * style.lineGap * (n - 1)
        return availW / (availH / n)
    }
}
