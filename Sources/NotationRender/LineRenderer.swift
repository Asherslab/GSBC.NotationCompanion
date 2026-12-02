import Foundation
import CoreGraphics
import ImageIO
import NotationModel

/// Renders display lines of a song to images, caching by song/verse/lines/style.
/// Lines for the current and next slide are rendered ahead, so the live path never waits on Verovio.
@MainActor
public final class LineRenderer {
    private let renderer = ScoreRenderer()
    private let rasteriser = SVGRasteriser()
    private var preparing: Task<Void, Error>?
    private var cache: [Key: CGImage] = [:]
    private var order: [Key] = []
    public var cacheLimit = 64

    struct Key: Hashable {
        let songID: String, revision: Int, verse: Int, lines: ClosedRange<Int>, style: NotationStyle, transpose: String?, width: Int
        let aspect: Double?
    }

    public init() {}

    /// WebKit setup happens once; concurrent renders share the same wait.
    private func ensurePrepared() async throws {
        if preparing == nil { let r = rasteriser; preparing = Task { try await r.prepare() } }
        try await preparing!.value
    }

    public var verovioVersion: String { renderer.version }

    /// Bump when a song's score changes so cached lines are redrawn.
    public private(set) var revisions: [String: Int] = [:]
    public func invalidate(songID: String) { revisions[songID, default: 0] += 1 }

    private func key(_ song: Song, _ verse: Int, _ lines: ClosedRange<Int>, _ style: NotationStyle, _ pixelWidth: Int,
                     _ targetAspect: Double?) -> Key {
        Key(songID: song.id, revision: revisions[song.id] ?? 0, verse: verse, lines: lines, style: style,
            transpose: song.info.transpose, width: pixelWidth, aspect: targetAspect.map { ($0 * 100).rounded() / 100 })
    }

    /// The line if it's already rendered; lets the live path compose without waiting a turn of the main actor.
    public func cachedImage(song: Song, verse: Int, lines: ClosedRange<Int>, style: NotationStyle, pixelWidth: Int,
                            targetAspect: Double? = nil) -> CGImage? {
        cache[key(song, verse, lines, style, pixelWidth, targetAspect)]
    }

    public func image(song: Song, verse: Int, lines: ClosedRange<Int>, style: NotationStyle, pixelWidth: Int,
                      targetAspect: Double? = nil) async throws -> CGImage {
        let key = key(song, verse, lines, style, pixelWidth, targetAspect)
        if let hit = cache[key] { return hit }
        try await ensurePrepared()
        let display = song.score.strippingForDisplay().singleVerse(verse)
        let svg = try renderer.lineSVG(score: display, lines: lines, style: style, transpose: song.info.transpose,
                                       targetAspect: targetAspect)
        let png = try await rasteriser.png(svg: svg, pixelWidth: pixelWidth)
        guard let src = CGImageSourceCreateWithData(png as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw ScoreRenderer.RenderError.svgDecodeFailed
        }
        cache[key] = img; order.append(key)
        if order.count > cacheLimit { cache[order.removeFirst()] = nil }
        return img
    }

    /// Full-score SVG pages for the editor.
    public func fullSVG(song: Song, style: NotationStyle = .hymnal) throws -> [String] {
        try renderer.fullSVG(score: song.score, style: style, transpose: song.info.transpose)
    }

    public func png(svg: String, pixelWidth: Int) async throws -> Data {
        try await ensurePrepared()
        return try await rasteriser.png(svg: svg, pixelWidth: pixelWidth)
    }

    public func importToMEI(url: URL) throws -> String { try renderer.importToMEI(url: url) }
}
