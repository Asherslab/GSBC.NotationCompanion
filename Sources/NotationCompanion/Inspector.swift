import SwiftUI
import AppKit
import NotationModel

struct Inspector: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            if let song = model.selectedSong { SongSection(song: song) }

            Section("Look") {
                HexColorPicker(title: "Notes", hex: $model.settings.style.notationColor)
                HexColorPicker(title: "Lyrics", hex: $model.settings.style.lyricColor)
                Toggle("Solid background", isOn: $model.settings.style.backgroundOpaque)
                if model.settings.style.backgroundOpaque {
                    HexColorPicker(title: "Background", hex: $model.settings.style.backgroundColor)
                }
                Toggle("Panel behind music", isOn: Binding(
                    get: { model.settings.style.panelColor != nil },
                    set: { model.settings.style.panelColor = $0 ? "#000000A0" : nil }))
                if model.settings.style.panelColor != nil {
                    HexColorPicker(title: "Panel", hex: Binding(get: { model.settings.style.panelColor ?? "#000000A0" },
                                                                set: { model.settings.style.panelColor = $0 }), alpha: true)
                }
                HStack {
                    Button("White on dark") { setPreset(white: true) }
                    Button("Hymnal page") { setPreset(white: false) }
                }
                .controlSize(.small)
            }

            Section("Layout") {
                Picker("Lines per screen", selection: $model.settings.style.linesPerScreen) {
                    ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Position", selection: $model.settings.style.verticalAlignment) {
                    ForEach(NotationStyle.VerticalAlignment.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledSlider(title: "Side margin", value: $model.settings.style.horizontalMargin, range: 0...0.2)
                LabeledSlider(title: "Top/bottom margin", value: $model.settings.style.verticalMargin, range: 0...0.3)
                LabeledSlider(title: "Line gap", value: $model.settings.style.lineGap, range: 0...0.15)
                LabeledSlider(title: "Lyric size", value: $model.settings.style.lyricScale, range: 0.8...2.0)
                TextField("Lyric font", text: $model.settings.style.lyricFont)
                Toggle("Bold lyrics", isOn: $model.settings.style.lyricBold)
                Button("Reset to defaults") { resetLayout() }
                    .controlSize(.small)
            }

            Section("Output") {
                Toggle("NDI", isOn: $model.settings.ndiEnabled)
                Toggle("Syphon (same Mac)", isOn: $model.settings.syphonEnabled)
                TextField("Source name", text: $model.settings.ndiName)
                HStack {
                    TextField("Width", value: $model.settings.outputWidth, format: .number.grouping(.never))
                    Text("×")
                    TextField("Height", value: $model.settings.outputHeight, format: .number.grouping(.never))
                }
                Text(model.ndiStatus).font(.caption).foregroundStyle(.secondary)
                Text(model.syphonStatus).font(.caption).foregroundStyle(.secondary)
            }

            Section("ProPresenter") {
                TextField("Host", text: $model.settings.proPresenterHost)
                TextField("Port", value: $model.settings.proPresenterPort, format: .number.grouping(.never))
                Toggle("Blank on non-lyric slides", isOn: $model.settings.blankWhenUnmatched)
                if let e = model.proPresenter.lastError, !model.proPresenter.connected {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Library") {
                Text(model.settings.libraryURL.path).font(.caption).textSelection(.enabled)
                HStack {
                    Button("Choose…") {
                        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                        if p.runModal() == .OK, let u = p.url { model.settings.libraryPath = u.path }
                    }
                    Button("Reload") { model.reloadLibrary() }
                }
            }

            if !model.status.isEmpty {
                Section { Text(model.status).font(.caption).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
    }

    /// Resets only the Layout section; colours (Look) are left alone.
    private func resetLayout() {
        let d = NotationStyle()
        var s = model.settings.style
        s.linesPerScreen = d.linesPerScreen; s.verticalAlignment = d.verticalAlignment
        s.horizontalMargin = d.horizontalMargin; s.verticalMargin = d.verticalMargin; s.lineGap = d.lineGap
        s.lyricScale = d.lyricScale; s.lyricFont = d.lyricFont; s.lyricBold = d.lyricBold
        model.settings.style = s
    }

    private func setPreset(white: Bool) {
        var s = white ? NotationStyle() : NotationStyle.hymnal
        let keep = model.settings.style
        s.linesPerScreen = keep.linesPerScreen; s.lyricFont = keep.lyricFont; s.lyricScale = keep.lyricScale
        s.horizontalMargin = keep.horizontalMargin; s.verticalMargin = keep.verticalMargin; s.verticalAlignment = keep.verticalAlignment
        model.settings.style = s
    }
}

struct SongSection: View {
    @EnvironmentObject var model: AppModel
    let song: Song
    @State private var info: SongInfo
    @State private var approver = NSFullUserName()

    init(song: Song) { self.song = song; _info = State(initialValue: song.info) }

    var body: some View {
        Section("Song") {
            TextField("Title", text: $info.title)
            TextField("Also matches (comma separated)", text: Binding(
                get: { info.aliases.joined(separator: ", ") },
                set: { info.aliases = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
            TextField("Transpose (e.g. M2, -m3, D)", text: Binding(get: { info.transpose ?? "" }, set: { info.transpose = $0.isEmpty ? nil : $0 }))
            TextField("Hymnal ref", text: Binding(get: { info.hymnal ?? "" }, set: { info.hymnal = $0.isEmpty ? nil : $0 }))
            Button("Save song details") { model.saveInfo(info) }.disabled(info == song.info)
            if let by = song.info.approvedBy, let at = song.info.approvedAt {
                Label("Approved by \(by), \(at.formatted(date: .abbreviated, time: .omitted))", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            } else {
                HStack {
                    TextField("Approved by", text: $approver)
                    Button("Approve") { model.approve(song.id, by: approver) }.disabled(approver.isEmpty)
                }
            }
        }
        .onChange(of: song.info) { _, new in info = new }
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text(title); Spacer(); Text(value, format: .number.precision(.fractionLength(2))).monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: $value, in: range)
        }
    }
}

/// ColorPicker bound to a "#RRGGBB(AA)" string.
struct HexColorPicker: View {
    let title: String
    @Binding var hex: String
    var alpha = false

    var body: some View {
        ColorPicker(title, selection: Binding(
            get: {
                let c = RGBA(hex: hex) ?? RGBA(r: 1, g: 1, b: 1)
                return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
            },
            set: { newValue in
                guard let ns = NSColor(newValue).usingColorSpace(.sRGB) else { return }
                hex = RGBA(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent, a: alpha ? ns.alphaComponent : 1).hex
            }), supportsOpacity: alpha)
    }
}
