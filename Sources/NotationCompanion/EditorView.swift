import SwiftUI
import WebKit
import NotationModel
import NotationRender

/// Small on-the-day fixes: click a note or syllable in the full score, then use the keyboard.
/// Changes stay in a working copy until "Save & Send", which writes the score (keeping the old
/// version in the song's history folder) and redraws the live output.
@MainActor
final class EditorModel: ObservableObject {
    @Published var svg = ""
    @Published var selectedID: String?
    @Published var selectedKind: String?   // "note" or "syl"
    @Published var sylText = ""
    @Published var message = ""
    @Published private(set) var dirty = false
    @Published private(set) var songID: String?

    private(set) var working: MEIScore?
    private var undoStack: [String] = []
    private weak var app: AppModel?

    func load(_ song: Song?, app: AppModel) {
        self.app = app
        guard let song else { working = nil; svg = ""; songID = nil; return }
        if songID == song.id, dirty { return }   // keep unsaved work when the selection re-fires
        songID = song.id
        working = song.score.copy()
        undoStack = []; dirty = false; selectedID = nil; selectedKind = nil
        render()
    }

    func render() {
        guard let app, let working, let song = app.songs.first(where: { $0.id == songID }) else { return }
        let draft = Song(info: song.info, score: working, folder: song.folder)
        do { svg = try app.renderer.fullSVG(song: draft).joined(separator: "\n") }
        catch { message = "\(error)" }
    }

    func select(id: String, kind: String) {
        selectedID = id; selectedKind = kind
        if kind == "syl", let e = working?.element(withID: id) { sylText = e.stringValue ?? "" }
    }

    /// Keyboard map (MuseScore-style durations so musicians feel at home).
    func key(_ key: String, shift: Bool) {
        guard let id = selectedID, selectedKind == "note" else { return }
        let edit: MEIEdit?
        switch key {
        case "ArrowUp": edit = .step(noteID: id, by: shift ? 7 : 1)
        case "ArrowDown": edit = .step(noteID: id, by: shift ? -7 : -1)
        case "#", "s": edit = .accidental(noteID: id, accid: "s")
        case "-", "f": edit = .accidental(noteID: id, accid: "f")
        case "=", "n": edit = .accidental(noteID: id, accid: "n")
        case "0": edit = .accidental(noteID: id, accid: nil)
        case "3": edit = .duration(noteID: id, dur: 16)
        case "4": edit = .duration(noteID: id, dur: 8)
        case "5": edit = .duration(noteID: id, dur: 4)
        case "6": edit = .duration(noteID: id, dur: 2)
        case "7": edit = .duration(noteID: id, dur: 1)
        case ".": edit = .toggleDot(noteID: id)
        case "Delete", "Backspace": edit = .toRest(noteID: id)
        default: edit = nil
        }
        if let edit { apply(edit) }
    }

    func applySyllable() {
        guard let id = selectedID, selectedKind == "syl" else { return }
        apply(.syllable(sylID: id, text: sylText))
    }

    func apply(_ edit: MEIEdit) {
        guard let working else { return }
        let before = working.document.xmlString
        do {
            try working.apply(edit)
            undoStack.append(before); dirty = true; message = ""
            if case .toRest = edit { selectedID = nil; selectedKind = nil }
            render()
        } catch { message = "Can't do that here: \(error)" }
    }

    func undo() {
        guard let last = undoStack.popLast(), let s = try? MEIScore(xml: last) else { return }
        working = s; dirty = !undoStack.isEmpty; render()
    }

    func revert() {
        guard let app, let id = songID else { return }
        dirty = false
        load(app.songs.first { $0.id == id }, app: app)
    }

    func save() {
        guard let app, let working, let id = songID else { return }
        app.saveEditedScore(working, for: id, note: "edit")
        dirty = false; undoStack = []
    }
}

struct EditorView: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var editor = EditorModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(app.selectedSong?.info.title ?? "No song selected").font(.headline)
                if editor.dirty { Text("• unsaved").foregroundStyle(.orange) }
                Spacer()
                Button("Undo") { editor.undo() }.keyboardShortcut("z").disabled(!editor.dirty)
                Button("Revert") { editor.revert() }.disabled(!editor.dirty)
                Button("Save & Send") { editor.save() }.keyboardShortcut("s").buttonStyle(.borderedProminent).disabled(!editor.dirty)
            }
            .padding(10)
            Divider()
            ScoreWebView(svg: editor.svg, selectedID: editor.selectedID,
                         onSelect: { editor.select(id: $0, kind: $1) },
                         onKey: { editor.key($0, shift: $1) })
            Divider()
            HStack(alignment: .firstTextBaseline) {
                if editor.selectedKind == "syl" {
                    Text("Syllable:")
                    TextField("", text: $editor.sylText).frame(width: 200).onSubmit { editor.applySyllable() }
                    Button("Set") { editor.applySyllable() }
                } else if editor.selectedKind == "note" {
                    Text("↑↓ step · ⇧↑↓ octave · # / - / = sharp/flat/natural · 0 clear · 3–7 sixteenth→whole · . dot · ⌫ rest")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Click a note or a lyric syllable to edit it. Bigger changes: open the song's score.mei in MuseScore.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !editor.message.isEmpty { Text(editor.message).foregroundStyle(.red) }
            }
            .font(.callout).padding(10)
        }
        .onAppear { editor.load(app.selectedSong, app: app) }
        .onChange(of: app.selectedSongID) { _, _ in editor.load(app.selectedSong, app: app) }
    }
}

/// Shows Verovio SVG and reports clicks on notes/syllables and key presses.
struct ScoreWebView: NSViewRepresentable {
    let svg: String
    let selectedID: String?
    let onSelect: (String, String) -> Void
    let onKey: (String, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(context.coordinator, name: "editor")
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.loadHTMLString(Self.page, baseURL: nil)
        context.coordinator.webView = wv
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(svg: svg, selected: selectedID)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: ScoreWebView
        weak var webView: WKWebView?
        private var shownSVG = ""
        private var shownSelection: String?

        init(_ p: ScoreWebView) { parent = p }

        func update(svg: String, selected: String?) {
            guard let wv = webView else { return }
            if svg != shownSVG {
                shownSVG = svg
                let arg = String(data: try! JSONSerialization.data(withJSONObject: [svg]), encoding: .utf8)!
                wv.evaluateJavaScript("setScore(\(arg)[0])")
                shownSelection = nil
            }
            if selected != shownSelection {
                shownSelection = selected
                let arg = String(data: try! JSONSerialization.data(withJSONObject: [selected ?? ""]), encoding: .utf8)!
                wv.evaluateJavaScript("setSelected(\(arg)[0])")
            }
        }

        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let body = m.body as? [String: Any] else { return }
            if let id = body["select"] as? String, let kind = body["kind"] as? String { parent.onSelect(id, kind) }
            if let key = body["key"] as? String { parent.onKey(key, body["shift"] as? Bool ?? false) }
        }
    }

    static let page = """
    <!doctype html><html><head><style>
      body { margin: 0; padding: 16px; background: #fff; }
      svg { max-width: 100%; height: auto; }
      g.note, g.syl { cursor: pointer; }
      .sel, .sel * { fill: #d4380d !important; stroke: #d4380d !important; }
    </style></head><body tabindex="0"><div id="score"></div><script>
      let pending = '';
      function setScore(svg) {
        const host = document.getElementById('score');
        if (!host) { pending = svg; return; }
        host.innerHTML = svg;
        if (window.__sel) setSelected(window.__sel);
      }
      function setSelected(id) {
        window.__sel = id;
        document.querySelectorAll('.sel').forEach(e => e.classList.remove('sel'));
        if (!id) return;
        const e = document.getElementById(id);
        if (e) e.classList.add('sel');
      }
      document.addEventListener('click', ev => {
        const e = ev.target.closest('g.syl, g.note');
        if (!e) return;
        window.webkit.messageHandlers.editor.postMessage({select: e.id, kind: e.classList.contains('syl') ? 'syl' : 'note'});
        document.body.focus();
      });
      document.addEventListener('keydown', ev => {
        if (ev.metaKey || ev.ctrlKey) return;
        window.webkit.messageHandlers.editor.postMessage({key: ev.key, shift: ev.shiftKey});
        if (ev.key.startsWith('Arrow') || ev.key === 'Backspace') ev.preventDefault();
      });
    </script></body></html>
    """
}
