import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
struct NotationCompanionApp: App {
    @StateObject private var model = AppModel()

    init() {
        // Running as a bare SwiftPM executable (swift run) still gets a Dock icon and menus.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Notation Companion", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1100, minHeight: 700)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import MusicXML / MEI…") { ImportPanel.run(model) }.keyboardShortcut("i")
            }
            CommandMenu("Output") {
                Button(model.blanked ? "Unblank" : "Blank") { model.blanked.toggle(); model.show() }.keyboardShortcut("b")
                Button("Next Screen") { model.step(1) }.keyboardShortcut(.rightArrow, modifiers: [.command])
                Button("Previous Screen") { model.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command])
                Toggle("Follow ProPresenter", isOn: $model.settings.followProPresenter).keyboardShortcut("f", modifiers: [.command, .shift])
            }
        }

        Window("Notation Editor", id: "editor") {
            EditorView().environmentObject(model).frame(minWidth: 900, minHeight: 600)
        }
    }
}

enum ImportPanel {
    @MainActor static func run(_ model: AppModel) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.allowedContentTypes = ["musicxml", "xml", "mxl", "mei"].compactMap { UTType(filenameExtension: $0) }
        p.message = "Choose MusicXML (.musicxml, .xml, .mxl) or MEI files. Each becomes a song in the library."
        if p.runModal() == .OK { model.importFiles(p.urls) }
    }
}
