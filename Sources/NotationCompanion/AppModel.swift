import Foundation
import AppKit
import SwiftUI
import NotationModel
import NotationRender
import NotationOutput
import ProPresenterKit

/// Everything the operator window shows and controls.
@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    @Published private(set) var songs: [Song] = []
    @Published var selectedSongID: String?

    @Published private(set) var proPresenter = ProPresenterState()
    @Published private(set) var position: LinePosition?
    @Published private(set) var matchScore: Double?
    @Published private(set) var matchedSlideText: String?
    @Published var blanked = false
    @Published private(set) var preview: CGImage?
    @Published private(set) var status: String = ""
    @Published private(set) var ndiStatus: String = "Off"
    @Published private(set) var syphonStatus: String = "Off"
    @Published var editorOpen = false

    private(set) var library: Library
    let renderer = LineRenderer()
    private let output = OutputLoop(fps: 30)
    private var syphon: SyphonOutput?
    private var lastFrame: Frame?
    private let client: ProPresenterClient
    private var renderTask: Task<Void, Never>?
    private var connectionTimer: Timer?

    init() {
        let s = AppSettings.load()
        settings = s
        library = (try? Library(root: s.libraryURL)) ?? (try! Library(root: Library.defaultRoot))
        client = ProPresenterClient(host: s.proPresenterHost, port: s.proPresenterPort)
        client.onChange = { [weak self] st in self?.proPresenterChanged(st) }
        reloadLibrary()
        if s.followProPresenter { client.start() }
        restartOutput()
        connectionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshNDIStatus() }
        }
        show()
    }

    var selectedSong: Song? { songs.first { $0.id == selectedSongID } }

    // MARK: - Library

    func reloadLibrary() {
        if library.root != settings.libraryURL, let l = try? Library(root: settings.libraryURL) { library = l }
        songs = library.loadAll().sorted { $0.info.title.localizedCaseInsensitiveCompare($1.info.title) == .orderedAscending }
    }

    func importFiles(_ urls: [URL]) {
        var imported = 0, failures: [String] = []
        for url in urls {
            do {
                let title = url.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
                let id = Library.slug(title)
                let mei = url.pathExtension.lowercased() == "mei" ? try String(contentsOf: url, encoding: .utf8) : try renderer.importToMEI(url: url)
                let score = try MEIScore(xml: mei)
                var info = (try? library.load(id).info) ?? SongInfo(id: id, title: title)
                info.approvedAt = nil; info.approvedBy = nil
                try library.save(info: info, score: score, note: "import")
                renderer.invalidate(songID: id)
                imported += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error)")
            }
        }
        reloadLibrary()
        status = "Imported \(imported) file(s)" + (failures.isEmpty ? "" : ". Failed: " + failures.joined(separator: "; "))
    }

    func saveInfo(_ info: SongInfo) {
        guard let song = songs.first(where: { $0.id == info.id }) else { return }
        do {
            try library.save(info: info, score: song.score, note: "info")
            renderer.invalidate(songID: info.id)
            reloadLibrary(); show()
        } catch { status = "Save failed: \(error)" }
    }

    /// Saves an edited score (from the editor) and puts it on the output.
    func saveEditedScore(_ score: MEIScore, for id: String, note: String) {
        guard var song = songs.first(where: { $0.id == id }) else { return }
        do {
            song.info.approvedAt = nil   // edited since approval
            try library.save(info: song.info, score: score, note: note)
            renderer.invalidate(songID: id)
            reloadLibrary(); show()
            status = "Saved edit to \(song.info.title)"
        } catch { status = "Save failed: \(error)" }
    }

    func approve(_ id: String, by name: String) {
        guard var info = songs.first(where: { $0.id == id })?.info else { return }
        info.approvedBy = name; info.approvedAt = Date()
        saveInfo(info)
    }

    // MARK: - Manual control

    func select(song id: String?) {
        selectedSongID = id
        position = id == nil ? nil : LinePosition(verse: 1, lines: 0...0)
        matchScore = nil
        show()
    }

    func go(verse: Int, line: Int) {
        guard let song = selectedSong else { return }
        let lc = song.score.lines.count
        guard lc > 0 else { return }
        let l = min(max(0, line), lc - 1)
        position = LinePosition(verse: verse, lines: l...l)
        matchScore = nil
        show()
    }

    /// Steps by one screen, moving into the next/previous verse at the ends.
    func step(_ delta: Int) {
        guard let song = selectedSong, let p = position else { return }
        let lc = song.score.lines.count
        let verses = song.score.verseNumbers.isEmpty ? [1] : song.score.verseNumbers
        let n = max(1, settings.style.linesPerScreen)
        var line = p.lines.lowerBound + delta * n, verse = p.verse
        if line >= lc, let i = verses.firstIndex(of: verse), i + 1 < verses.count { verse = verses[i + 1]; line = 0 }
        if line < 0, let i = verses.firstIndex(of: verse), i > 0 { verse = verses[i - 1]; line = max(0, ((lc - 1) / n) * n) }
        go(verse: verse, line: line)
    }

    // MARK: - ProPresenter

    private var lastPresentation: String?

    private func proPresenterChanged(_ st: ProPresenterState) {
        proPresenter = st
        Log.debug("pp: connected=\(st.connected) presentation=\(st.presentationName ?? "-") text=\(st.currentText?.prefix(40) ?? "-")")
        guard settings.followProPresenter else { return }

        if let name = st.presentationName, name != lastPresentation {
            lastPresentation = name
            if let info = SongResolver.song(forPresentation: name, in: songs.map(\.info)) {
                if selectedSongID != info.id { selectedSongID = info.id; position = nil }
            }
        }
        guard let song = selectedSong, let text = st.currentText, !text.isEmpty else {
            if settings.blankWhenUnmatched { position = nil; show() }
            return
        }
        // Only follow slides of the presentation that maps to this song.
        if let name = st.presentationName, SongResolver.song(forPresentation: name, in: [song.info]) == nil {
            if settings.blankWhenUnmatched { position = nil; matchedSlideText = text; show() }
            return
        }
        let matcher = SlideMatcher(score: song.score)
        if let m = matcher.match(slideText: text, previous: position) {
            position = m.position; matchScore = m.score
            Log.debug("match: \(m.position) score=\(m.score)")
        } else if settings.blankWhenUnmatched {
            position = nil; matchScore = nil
        }
        matchedSlideText = text
        show()
        prefetch(nextText: st.nextText, song: song)
    }

    private func prefetch(nextText: String?, song: Song) {
        guard let nextText, let m = SlideMatcher(score: song.score).match(slideText: nextText, previous: position) else { return }
        let lines = displayLines(for: m.position, in: song)
        let style = settings.style, w = OutputGeometry.lineWidth(width: settings.outputWidth, style: style)
        let aspect = OutputGeometry.slotAspect(width: settings.outputWidth, height: settings.outputHeight, style: effectiveStyle(lines.count))
        Task { for l in lines { _ = try? await renderer.image(song: song, verse: m.position.verse, lines: l...l, style: style, pixelWidth: w, targetAspect: aspect) } }
    }

    // MARK: - Rendering

    /// Lines shown for a position: at least the style's lines-per-screen, more if the slide spans more.
    private func displayLines(for p: LinePosition, in song: Song) -> [Int] {
        let n = max(settings.style.linesPerScreen, p.lines.count)
        let lc = song.score.lines.count
        return Array(p.lines.lowerBound..<min(lc, p.lines.lowerBound + n))
    }

    private func effectiveStyle(_ count: Int) -> NotationStyle {
        var s = settings.style; s.linesPerScreen = max(s.linesPerScreen, count); return s
    }

    /// What's on the output now, so a repeat update for the same slide doesn't redraw it.
    private var shownSignature: String?

    /// Renders the current position (or a blank frame) and hands it to the outputs.
    func show() {
        renderTask?.cancel()
        let (W, H) = (settings.outputWidth, settings.outputHeight)
        guard !blanked, let song = selectedSong, let p = position else {
            let sig = "blank \(W)x\(H) \(settings.style)"
            if sig != shownSignature { setFrame(FrameCompositor.blank(width: W, height: H, style: settings.style), signature: sig) }
            return
        }
        let lines = displayLines(for: p, in: song)
        let style = effectiveStyle(lines.count)
        let width = OutputGeometry.lineWidth(width: W, style: style)
        let aspect = OutputGeometry.slotAspect(width: W, height: H, style: style)
        let sig = "\(song.id)#\(renderer.revisions[song.id] ?? 0) \(song.info.transpose ?? "") v\(p.verse) \(lines) \(W)x\(H) \(settings.style)"
        if sig == shownSignature { return }
        let compose = { [settings] (imgs: [CGImage]) in
            FrameCompositor.compose(lines: imgs, slots: style.linesPerScreen, width: W, height: H, style: settings.style)
        }
        // Usually prefetched: compose now rather than waiting behind the window's own updates.
        let cached = lines.compactMap { renderer.cachedImage(song: song, verse: p.verse, lines: $0...$0, style: settings.style, pixelWidth: width, targetAspect: aspect) }
        if cached.count == lines.count {
            setFrame(compose(cached), signature: sig)
            return
        }
        renderTask = Task { [weak self] in
            guard let self else { return }
            do {
                var imgs: [CGImage] = []
                for l in lines {
                    imgs.append(try await renderer.image(song: song, verse: p.verse, lines: l...l, style: settings.style, pixelWidth: width, targetAspect: aspect))
                }
                if Task.isCancelled { return }
                setFrame(compose(imgs), signature: sig)
            } catch {
                status = "Render failed: \(error)"
            }
        }
    }

    private func setFrame(_ f: Frame, signature: String) {
        Log.debug("frame ready")
        shownSignature = signature
        preview = f.premultiplied
        lastFrame = f
        output.setFrame(f)
        syphon?.publish(f)
    }

    // MARK: - Outputs

    private func restartSyphon() {
        syphon = nil
        guard settings.syphonEnabled else { syphonStatus = "Off"; return }
        do {
            let s = try SyphonOutput(name: settings.ndiName)
            syphon = s
            syphonStatus = "Publishing “\(settings.ndiName)”"
            if let lastFrame { s.publish(lastFrame) }
        } catch {
            syphonStatus = "Syphon: \(error)"
        }
    }

    private func restartOutput() {
        restartSyphon()
        output.stop()
        guard settings.ndiEnabled else { ndiStatus = "Off"; return }
        do {
            try output.start(ndiName: settings.ndiName)
            ndiStatus = "Sending “\(settings.ndiName)”"
        } catch {
            ndiStatus = "NDI error: \(error)"
        }
    }

    private func refreshNDIStatus() {
        guard settings.ndiEnabled, output.isRunning else { return }
        let c = output.connections
        ndiStatus = "Sending “\(settings.ndiName)” · \(c) receiver\(c == 1 ? "" : "s")"
    }

    private func settingsChanged(from old: AppSettings) {
        settings.save()
        if old.proPresenterHost != settings.proPresenterHost || old.proPresenterPort != settings.proPresenterPort
            || old.followProPresenter != settings.followProPresenter {
            client.host = settings.proPresenterHost; client.port = settings.proPresenterPort
            settings.followProPresenter ? client.start() : client.stop()
        }
        if old.ndiEnabled != settings.ndiEnabled || old.ndiName != settings.ndiName { restartOutput() }
        else if old.syphonEnabled != settings.syphonEnabled { restartSyphon() }
        if old.libraryPath != settings.libraryPath { reloadLibrary() }
        show()
    }
}


enum Log {
    /// Set NOTATION_DEBUG=1 to log ProPresenter updates and matches to stderr.
    static let enabled = ProcessInfo.processInfo.environment["NOTATION_DEBUG"] == "1"
    static func debug(_ s: @autoclosure () -> String) {
        guard enabled else { return }
        let t = String(format: "%.3f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        FileHandle.standardError.write(Data(("[\(t)] " + s() + "\n").utf8))
    }
}
