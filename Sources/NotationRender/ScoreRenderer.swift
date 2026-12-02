import Foundation
import NotationModel
import VerovioToolkit

/// Verovio wrapper: MusicXML import to MEI, and SVG for a single display line of one verse.
public final class ScoreRenderer {
    private let toolkit: VerovioToolkit

    public init() {
        toolkit = VerovioToolkit(Self.resourcePath)
    }

    /// Verovio's fonts and data. In the packaged app they're copied into Contents/Resources; check there first,
    /// because touching SwiftPM's `Bundle.module` when its bundle is missing is a fatal error.
    static let resourcePath: String = {
        // A single-arch `swift build` makes a flat resource bundle (…bundle/data); a universal build (Xcode's build
        // system) makes a macOS-style one (…bundle/Contents/Resources/data). Accept either.
        if let b = Bundle.main.resourceURL?.appendingPathComponent("VerovioToolkit_VerovioToolkit.bundle") {
            for sub in ["data", "Contents/Resources/data"] where FileManager.default.fileExists(atPath: b.appendingPathComponent(sub).path) {
                return b.appendingPathComponent(sub).path
            }
        }
        return VerovioResources.bundle.bundleURL.appendingPathComponent("data").path
    }()

    public var version: String { toolkit.getVersion() }
    public var log: String { toolkit.getLog() }

    public enum RenderError: Error, CustomStringConvertible {
        case loadFailed(String), selectFailed(String), svgDecodeFailed, contextFailed
        public var description: String {
            switch self {
            case .loadFailed(let l): "Verovio could not load the score. \(l)"
            case .selectFailed(let l): "Verovio could not select the line. \(l)"
            case .svgDecodeFailed: "The SVG could not be rasterised."
            case .contextFailed: "Could not create a drawing context."
            }
        }
    }

    /// Converts MusicXML (plain or compressed .mxl) to MEI, keeping the source's system breaks as display lines.
    public func importToMEI(url: URL) throws -> String {
        toolkit.resetOptions()
        setOptions(["breaks": "encoded", "footer": "none", "header": "none"])
        let ok: Bool
        if url.pathExtension.lowercased() == "mxl" {
            ok = toolkit.loadZipDataBase64(try Data(contentsOf: url).base64EncodedString())
        } else {
            ok = toolkit.loadData(try String(contentsOf: url, encoding: .utf8))
        }
        guard ok else { throw RenderError.loadFailed(toolkit.getLog()) }
        return toolkit.getMEI("{}")
    }

    /// SVG for `lines` of a single-verse score (see `MEIScore.singleVerse`), drawn as one system.
    /// `targetAspect` (width / height): the shape of the slot the line will fill on screen. Short lines are
    /// justified wider to match, so staves stay large instead of being shrunk to fit the slot's height.
    public func lineSVG(score: MEIScore, lines: ClosedRange<Int>, style: NotationStyle, transpose: String? = nil,
                        targetAspect: Double? = nil) throws -> String {
        guard let first = score.measureRange(line: lines.lowerBound), let last = score.measureRange(line: lines.upperBound) else {
            throw RenderError.selectFailed("line \(lines) out of range")
        }
        toolkit.resetOptions()
        var o: [String: Any] = [
            "breaks": "none",
            "adjustPageWidth": true,
            "adjustPageHeight": true,
            "pageWidth": 60000, "pageHeight": 60000,
            "pageMarginLeft": 40, "pageMarginRight": 40, "pageMarginTop": 20, "pageMarginBottom": 20,
            "header": "none", "footer": "none",
            "scale": 100,
            "lyricSize": 4.5 * style.lyricScale,
            "lyricTopMinMargin": 2,
            "lyricBottomMargin": 1,
            "spacingStaff": 6,      // tighter than the default 12: screens are short on height
            // Like a hymnal, only the first line shows the time signature.
            "svgCss": Self.css(for: style) + (lines.lowerBound > 0 ? "\ng.meterSig, g.meterSigGrp { display: none; }" : ""),
            "svgHtml5": true,
        ]
        if let transpose, !transpose.isEmpty { o["transpose"] = transpose }
        setOptions(o)
        guard toolkit.loadData(score.xmlString) else { throw RenderError.loadFailed(toolkit.getLog()) }
        let range = "\(first.lowerBound)-\(last.upperBound)"
        let sel = try JSONSerialization.data(withJSONObject: ["measureRange": range])
        guard toolkit.select(String(decoding: sel, as: UTF8.self)) else { throw RenderError.selectFailed(toolkit.getLog()) }
        toolkit.redoLayout("{}")
        let natural = toolkit.renderToSVG(1, false)
        guard let targetAspect, let size = Self.svgSize(natural), size.height > 0,
              size.width / size.height < targetAspect * 0.97 else { return natural }

        // At scale 100 Verovio's page units map 1:1 to SVG pixels.
        o["adjustPageWidth"] = false
        o["pageWidth"] = Int(size.height * targetAspect)
        o["minLastJustification"] = 0   // always justify the (only) system to the full width
        o["breaks"] = "auto"            // justification only runs with automatic breaks; the page is wider than the line, so it stays one system
        setOptions(o)
        guard toolkit.loadData(score.xmlString), toolkit.select(String(decoding: sel, as: UTF8.self)) else { return natural }
        toolkit.redoLayout("{}")
        return toolkit.renderToSVG(1, false)
    }

    static func svgSize(_ svg: String) -> (width: Double, height: Double)? {
        // Only the root <svg> tag matters; it comes first.
        guard let end = svg.firstIndex(of: ">") else { return nil }
        let tag = String(svg[..<end])
        func value(_ name: String) -> Double? {
            guard let r = tag.range(of: " \(name)=\"") else { return nil }
            return Double(tag[r.upperBound...].prefix { $0.isNumber || $0 == "." })
        }
        guard let w = value("width"), let h = value("height") else { return nil }
        return (w, h)
    }

    /// SVG of the whole score (all systems as encoded), for the editor and proofing.
    public func fullSVG(score: MEIScore, pageWidth: Int = 2400, style: NotationStyle = .hymnal, transpose: String? = nil) throws -> [String] {
        toolkit.resetOptions()
        var o: [String: Any] = [
            "breaks": "encoded", "pageWidth": pageWidth, "pageHeight": 60000, "adjustPageHeight": true,
            "header": "none", "footer": "none", "scale": 40, "svgCss": Self.css(for: style), "svgHtml5": true,
        ]
        if let transpose, !transpose.isEmpty { o["transpose"] = transpose }
        setOptions(o)
        guard toolkit.loadData(score.xmlString) else { throw RenderError.loadFailed(toolkit.getLog()) }
        return (1...max(1, toolkit.getPageCount())).map { toolkit.renderToSVG($0, false) }
    }

    private func setOptions(_ o: [String: Any]) {
        let json = try! JSONSerialization.data(withJSONObject: o)
        toolkit.setOptions(String(decoding: json, as: UTF8.self))
    }

    /// Colours every engraved element (glyphs are <use> references, lines are stroked paths) and
    /// styles lyrics separately. Background stays transparent; the compositor paints it.
    static func css(for style: NotationStyle) -> String {
        let n = (RGBA(hex: style.notationColor) ?? RGBA(r: 1, g: 1, b: 1)).css
        let l = (RGBA(hex: style.lyricColor) ?? RGBA(r: 1, g: 1, b: 1)).css
        let weight = style.lyricBold ? "bold" : "normal"
        return """
        svg { color: \(n); }
        g, path, use, polygon, polyline, rect, ellipse, line { fill: \(n); stroke: \(n); }
        text, tspan { fill: \(n); stroke: none; }
        g.verse text, g.verse tspan, g.syl text, g.syl tspan {
          fill: \(l); stroke: none; font-family: '\(style.lyricFont)', 'Avenir Next', 'Helvetica Neue', sans-serif; font-weight: \(weight);
        }
        g.verse rect, g.verse path { fill: \(l); stroke: \(l); }
        path[stroke-dasharray], g.slur path[stroke-dasharray], g.tie path[stroke-dasharray] { fill: none; }
        g.harm, g.fb, g.dir, g.tempo, g.label, g.labelAbbr, g.mNum { display: none; }
        """
    }
}
