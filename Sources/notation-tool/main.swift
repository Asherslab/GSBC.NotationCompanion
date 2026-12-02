import Foundation
import AppKit
import NotationModel
import NotationRender
import NotationOutput

// notation-tool: import and proofing helpers for the song library.
//
//   notation-tool import <file.musicxml|.mxl|.mei> --id <id> --title "<title>" [--library <dir>] [--source "..."] [--hymnal "..."] [--transpose M2]
//   notation-tool lyrics <id> [--library <dir>]
//   notation-tool proof <id> --out <dir> [--library <dir>] [--width 1920] [--style dark|hymnal]
//   notation-tool full <id> --out <file.png> [--library <dir>]
//   notation-tool frame <id> --verse 1 --line 1 --out <file.png> [--lines 2] [--style dark|hymnal] [--library <dir>]
//   notation-tool list [--library <dir>]

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    usage:
      notation-tool import <file> --id <id> --title <title> [--source s] [--hymnal h] [--transpose t] [--library dir]
      notation-tool lyrics <id> [--library dir]
      notation-tool proof <id> --out <dir> [--width 1920] [--style dark|hymnal] [--library dir]
      notation-tool full <id> --out <file.png> [--library dir]
      notation-tool frame <id> --verse n --line n --out <file.png> [--lines 2] [--style dark|hymnal] [--library dir]
      notation-tool list [--library dir]
      notation-tool bench <id> [--lines 2] [--library dir]
      notation-tool ndi-sources
      notation-tool ndi-grab <source name> --out <file.png>

    """.utf8))
    exit(2)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { usage() }
args.removeFirst()

func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: "--" + name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
var positional: [String] {
    var out: [String] = [], skip = false
    for a in args { if skip { skip = false; continue }; if a.hasPrefix("--") { skip = true; continue }; out.append(a) }
    return out
}

let library = try Library(root: option("library").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? Library.defaultRoot)

@MainActor
func run() async throws {
    switch command {
    case "list":
        for s in library.loadAll() {
            let lines = s.score.lines.count, verses = s.score.verseNumbers
            print("\(s.id)\t\(s.info.title)\tlines=\(lines)\tverses=\(verses)\t\(s.info.approvedBy.map { "approved by \($0)" } ?? "UNAPPROVED")")
        }

    case "import":
        guard let file = positional.first, let id = option("id"), let title = option("title") else { usage() }
        let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
        let mei: String
        if url.pathExtension.lowercased() == "mei" { mei = try String(contentsOf: url, encoding: .utf8) }
        else { mei = try LineRenderer().importToMEI(url: url) }
        var info = SongInfo(id: id, title: title, source: option("source"), hymnal: option("hymnal"))
        info.transpose = option("transpose")
        let score = try MEIScore(xml: mei)
        try library.save(info: info, score: score, note: "import")
        print("imported \(id): \(score.lines.count) lines, verses \(score.verseNumbers)")

    case "lyrics":
        guard let id = positional.first else { usage() }
        let s = try library.load(id)
        for v in s.score.verseNumbers.isEmpty ? [1] : s.score.verseNumbers {
            print("Verse \(v)")
            for l in 0..<s.score.lines.count {
                let own = s.score.hasOwnLyrics(verse: v, line: l) ? " " : "*"
                print(" \(own)L\(l + 1): \(s.score.lyricText(verse: v, line: l))")
            }
        }

    case "proof":
        guard let id = positional.first, let out = option("out") else { usage() }
        let s = try library.load(id)
        let width = Int(option("width") ?? "1920") ?? 1920
        let style = option("style") == "hymnal" ? NotationStyle.hymnal : NotationStyle()
        let dir = URL(fileURLWithPath: (out as NSString).expandingTildeInPath)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let r = LineRenderer()
        for v in s.score.verseNumbers.isEmpty ? [1] : s.score.verseNumbers {
            for l in 0..<s.score.lines.count {
                let img = try await r.image(song: s, verse: v, lines: l...l, style: style, pixelWidth: width)
                let rep = NSBitmapImageRep(cgImage: img)
                try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("V\(v)L\(l + 1).png"))
            }
        }
        print("wrote proofs for \(id) to \(dir.path)")

    case "full":
        guard let id = positional.first, let out = option("out") else { usage() }
        let s = try library.load(id)
        let r = LineRenderer()
        let pages = try r.fullSVG(song: s)
        let png = try await r.png(svg: pages[0], pixelWidth: 2400)
        try png.write(to: URL(fileURLWithPath: (out as NSString).expandingTildeInPath))
        print("wrote \(out) (\(pages.count) page(s))")

    case "frame":
        guard let id = positional.first, let out = option("out") else { usage() }
        let s = try library.load(id)
        var style = option("style") == "hymnal" ? NotationStyle.hymnal : NotationStyle()
        style.linesPerScreen = Int(option("lines") ?? "2") ?? 2
        let verse = Int(option("verse") ?? "1") ?? 1, first = (Int(option("line") ?? "1") ?? 1) - 1
        let r = LineRenderer()
        let (W, H) = (1920, 1080)
        let slot = OutputGeometry.slotAspect(width: W, height: H, style: style)
        var imgs: [CGImage] = []
        for l in first..<min(first + style.linesPerScreen, s.score.lines.count) {
            imgs.append(try await r.image(song: s, verse: verse, lines: l...l, style: style, pixelWidth: OutputGeometry.lineWidth(width: W, style: style), targetAspect: slot))
        }
        let frame = FrameCompositor.compose(lines: imgs, slots: style.linesPerScreen, width: W, height: H, style: style)
        try NSBitmapImageRep(cgImage: frame.premultiplied).representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: (out as NSString).expandingTildeInPath))
        print("wrote \(out)")

    case "bench":
        // Cold render of every line of every verse, timed per step, as the live output would draw them.
        guard let id = positional.first else { usage() }
        let s = try library.load(id)
        var style = NotationStyle(); style.linesPerScreen = Int(option("lines") ?? "2") ?? 2
        let (W, H) = (1920, 1080)
        let slot = OutputGeometry.slotAspect(width: W, height: H, style: style), pw = OutputGeometry.lineWidth(width: W, style: style)
        let sr = ScoreRenderer(), lr = LineRenderer()
        _ = try await lr.png(svg: "<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'/>", pixelWidth: 1)   // WebKit warm-up
        var tPrep = 0.0, tSVG = 0.0, tPNG = 0.0, n = 0
        for v in s.score.verseNumbers.isEmpty ? [1] : s.score.verseNumbers {
            for l in 0..<s.score.lines.count {
                let t0 = Date()
                let display = s.score.strippingForDisplay().singleVerse(v)
                let t1 = Date()
                let svg = try sr.lineSVG(score: display, lines: l...l, style: style, transpose: s.info.transpose, targetAspect: slot)
                let t2 = Date()
                _ = try await lr.png(svg: svg, pixelWidth: pw)
                let t3 = Date()
                tPrep += t1.timeIntervalSince(t0); tSVG += t2.timeIntervalSince(t1); tPNG += t3.timeIntervalSince(t2); n += 1
            }
        }
        func ms(_ t: Double) -> String { String(format: "%.0f ms", t / Double(n) * 1000) }
        print("\(n) lines, per line: prepare \(ms(tPrep)), Verovio \(ms(tSVG)), WebKit \(ms(tPNG)), total \(ms(tPrep + tSVG + tPNG))")

    case "ndi-sources":
        for n in try NDIGrab.sources() { print(n) }

    case "ndi-grab":
        guard let name = positional.first, let out = option("out") else { usage() }
        let (img, src, alpha) = try NDIGrab.frame(from: name)
        try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: (out as NSString).expandingTildeInPath))
        print("grabbed \(img.width)x\(img.height) from \(src); alpha range \(alpha)")

    case "syphon-test":
        // Publishes a test frame as a Syphon server and lists what the Syphon directory can see.
        var style = NotationStyle(); style.backgroundOpaque = true; style.backgroundColor = "#204060"
        let server = try SyphonOutput(name: "Notation (test)")
        server.publish(FrameCompositor.blank(width: 1920, height: 1080, style: style))
        try await Task.sleep(nanoseconds: 2_000_000_000)
        print("visible Syphon servers:"); for n in SyphonOutput.visibleServers() { print("  " + n) }
        print("clients attached: \(server.hasClients)")

    default: usage()
    }
}

// WebKit needs a running main run loop.
let app = NSApplication.shared
Task { @MainActor in
    do { try await run(); exit(0) }
    catch { FileHandle.standardError.write(Data("error: \(error)\n".utf8)); exit(1) }
}
app.run()
