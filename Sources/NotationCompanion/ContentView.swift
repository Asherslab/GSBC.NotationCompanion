import SwiftUI
import NotationModel

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var showInspector = true

    var body: some View {
        NavigationSplitView {
            SongList()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            VStack(spacing: 0) {
                StatusBar()
                Divider()
                HStack(spacing: 0) {
                    VStack(spacing: 12) {
                        OutputPreview()
                        TransportBar()
                        LyricsGrid()
                    }
                    .padding(12)
                    if showInspector {
                        Divider()
                        Inspector().frame(width: 320)
                    }
                }
            }
            .toolbar {
                ToolbarItem {
                    Button { showInspector.toggle() } label: { Label("Settings", systemImage: "sidebar.right") }
                }
            }
        }
    }
}

// MARK: - Sidebar

struct SongList: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        List(selection: Binding(get: { model.selectedSongID }, set: { model.select(song: $0) })) {
            Section("Library") {
                ForEach(model.songs) { song in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.info.title)
                            Text("\(song.score.verseNumbers.count) verses · \(song.score.lines.count) lines")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if song.info.approvedAt == nil {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .help("Not approved: check the notation before using it live.")
                        }
                    }
                    .tag(song.id)
                    .contextMenu {
                        Button("Edit Notation…") { model.select(song: song.id); openWindow(id: "editor") }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([song.folder.appendingPathComponent("score.mei")]) }
                    }
                }
            }
        }
        .overlay {
            if model.songs.isEmpty {
                ContentUnavailableView("No songs yet", systemImage: "music.note.list",
                                       description: Text("Import MusicXML or MEI with ⌘I."))
            }
        }
        .toolbar {
            ToolbarItem {
                Button { ImportPanel.run(model) } label: { Label("Import", systemImage: "square.and.arrow.down") }
            }
        }
    }
}

// MARK: - Status

struct StatusBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            Label {
                Text(model.proPresenter.connected ? (model.proPresenter.hostDescription ?? "ProPresenter") : "ProPresenter not connected")
            } icon: {
                Circle().fill(model.proPresenter.connected ? .green : .red).frame(width: 9, height: 9)
            }
            .help(model.proPresenter.lastError ?? "")
            if let p = model.proPresenter.presentationName { Text("▶︎ \(p)").lineLimit(1) }
            Spacer()
            Text(model.ndiStatus).foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

// MARK: - Preview

struct OutputPreview: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if !model.settings.style.backgroundOpaque { Checkerboard() } else { Color.black }
            if let img = model.preview {
                Image(decorative: img, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            }
            if model.blanked {
                Text("BLANK").font(.title.bold()).padding(8).background(.red.opacity(0.85), in: .rect(cornerRadius: 6)).foregroundStyle(.white)
            }
        }
        .aspectRatio(CGFloat(model.settings.outputWidth) / CGFloat(model.settings.outputHeight), contentMode: .fit)
        .clipShape(.rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 2) {
                if let p = model.position { Text(p.description).bold() } else { Text("No line") }
                if let s = model.matchScore { Text("match \(Int(s * 100))%") }
                if let t = model.matchedSlideText { Text("slide: \(t.replacingOccurrences(of: "\n", with: " / "))").lineLimit(1) }
            }
            .font(.caption).padding(6).background(.black.opacity(0.6), in: .rect(cornerRadius: 4)).foregroundStyle(.white).padding(8)
        }
    }
}

struct Checkerboard: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 12
            for y in stride(from: 0, to: size.height, by: s) {
                for x in stride(from: 0, to: size.width, by: s) where (Int(x / s) + Int(y / s)) % 2 == 0 {
                    ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(.gray.opacity(0.35)))
                }
            }
        }
        .background(Color(white: 0.18))
    }
}

// MARK: - Transport

struct TransportBar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack {
            Toggle("Follow ProPresenter", isOn: $model.settings.followProPresenter).toggleStyle(.switch)
            Spacer()
            Button { model.step(-1) } label: { Image(systemName: "chevron.left") }.help("Previous screen (⌘←)")
            Button { model.step(1) } label: { Image(systemName: "chevron.right") }.help("Next screen (⌘→)")
            Button(model.blanked ? "Unblank" : "Blank") { model.blanked.toggle(); model.show() }
                .tint(model.blanked ? .red : nil).buttonStyle(.borderedProminent)
            Button("Edit…") { openWindow(id: "editor") }.disabled(model.selectedSong == nil)
        }
    }
}

/// Every verse/line of the selected song; click to show it.
struct LyricsGrid: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let song = model.selectedSong {
            let verses = song.score.verseNumbers.isEmpty ? [1] : song.score.verseNumbers
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(verses, id: \.self) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Verse \(v)").font(.caption.bold()).foregroundStyle(.secondary)
                            ForEach(0..<song.score.lines.count, id: \.self) { l in
                                let current = model.position?.verse == v && (model.position?.lines.contains(l) ?? false)
                                Button { model.go(verse: v, line: l) } label: {
                                    HStack {
                                        Text("\(l + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                                        Text(song.score.lyricText(verse: v, line: l))
                                            .foregroundStyle(song.score.hasOwnLyrics(verse: v, line: l) ? .primary : .secondary)
                                        Spacer()
                                    }
                                    .padding(.vertical, 3).padding(.horizontal, 6)
                                    .background(current ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 4))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        } else {
            ContentUnavailableView("No song selected", systemImage: "music.note",
                                   description: Text("Pick a song, or start a matching presentation in ProPresenter."))
        }
    }
}
