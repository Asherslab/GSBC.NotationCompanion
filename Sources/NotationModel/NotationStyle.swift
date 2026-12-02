import Foundation

/// How notation looks on an output. Colours are "#RRGGBB" or "#RRGGBBAA".
public struct NotationStyle: Codable, Equatable, Hashable, Sendable {
    public var notationColor = "#FFFFFF"
    public var lyricColor = "#FFFFFF"
    public var backgroundColor = "#000000"
    /// false = transparent background (keyed over ProPresenter's own background).
    public var backgroundOpaque = false
    /// Optional panel behind the music only (e.g. a dark translucent band for legibility).
    public var panelColor: String? = nil
    public var linesPerScreen = 2
    public var lyricFont = "Avenir Next Condensed"
    public var lyricBold = true
    /// Lyric size relative to Verovio's default (4.5 staff units).
    public var lyricScale = 1.25
    /// Fraction of output width left empty on each side.
    public var horizontalMargin = 0.04
    /// Fraction of output height left empty at top and bottom.
    public var verticalMargin = 0.05
    public var verticalAlignment: VerticalAlignment = .center
    /// Gap between stacked lines, as a fraction of output height.
    public var lineGap = 0.03

    public enum VerticalAlignment: String, Codable, CaseIterable, Sendable { case top, center, bottom }

    public init() {}

    /// Black music on a white page, like a hymnal.
    public static var hymnal: NotationStyle {
        var s = NotationStyle()
        s.notationColor = "#000000"; s.lyricColor = "#000000"
        s.backgroundColor = "#FFFFFF"; s.backgroundOpaque = true
        return s
    }
}

public struct RGBA: Equatable, Sendable {
    public var r, g, b, a: Double
    public init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
        } else {
            self.init(r: Double((v >> 24) & 0xFF) / 255, g: Double((v >> 16) & 0xFF) / 255,
                      b: Double((v >> 8) & 0xFF) / 255, a: Double(v & 0xFF) / 255)
        }
    }

    public var hex: String {
        let c = [r, g, b, a].map { Int(($0 * 255).rounded()).clamped(0, 255) }
        return c[3] == 255 ? String(format: "#%02X%02X%02X", c[0], c[1], c[2])
                           : String(format: "#%02X%02X%02X%02X", c[0], c[1], c[2], c[3])
    }

    /// CSS colour (rgba()).
    public var css: String {
        String(format: "rgba(%d,%d,%d,%.3f)", Int(r * 255), Int(g * 255), Int(b * 255), a)
    }
}

extension Int {
    func clamped(_ lo: Int, _ hi: Int) -> Int { Swift.min(Swift.max(self, lo), hi) }
}
