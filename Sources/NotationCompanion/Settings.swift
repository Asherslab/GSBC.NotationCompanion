import Foundation
import NotationModel

/// Operator settings, persisted as JSON in UserDefaults.
struct AppSettings: Codable, Equatable {
    var proPresenterHost = "127.0.0.1"
    /// Settings › Network in ProPresenter shows the port.
    var proPresenterPort = 55980
    var followProPresenter = true
    /// Blank the output when a slide doesn't match any line (title slides, announcements).
    var blankWhenUnmatched = true

    var ndiEnabled = true
    var ndiName = "Notation"
    /// Same-Mac, low-latency output. Needs Syphon.framework (scripts/build-syphon.sh).
    var syphonEnabled = false
    var outputWidth = 1920
    var outputHeight = 1080

    var style = NotationStyle()
    /// Library folder; nil = Application Support.
    var libraryPath: String?

    static let key = "GSBC.NotationCompanion.settings"

    init() {}

    init(from decoder: Decoder) throws {
        // Decode field by field so settings saved by older versions still load.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        proPresenterHost = try c.decodeIfPresent(String.self, forKey: .proPresenterHost) ?? d.proPresenterHost
        proPresenterPort = try c.decodeIfPresent(Int.self, forKey: .proPresenterPort) ?? d.proPresenterPort
        followProPresenter = try c.decodeIfPresent(Bool.self, forKey: .followProPresenter) ?? d.followProPresenter
        blankWhenUnmatched = try c.decodeIfPresent(Bool.self, forKey: .blankWhenUnmatched) ?? d.blankWhenUnmatched
        ndiEnabled = try c.decodeIfPresent(Bool.self, forKey: .ndiEnabled) ?? d.ndiEnabled
        ndiName = try c.decodeIfPresent(String.self, forKey: .ndiName) ?? d.ndiName
        syphonEnabled = try c.decodeIfPresent(Bool.self, forKey: .syphonEnabled) ?? d.syphonEnabled
        outputWidth = try c.decodeIfPresent(Int.self, forKey: .outputWidth) ?? d.outputWidth
        outputHeight = try c.decodeIfPresent(Int.self, forKey: .outputHeight) ?? d.outputHeight
        style = (try? c.decodeIfPresent(NotationStyle.self, forKey: .style)) ?? d.style
        libraryPath = try c.decodeIfPresent(String.self, forKey: .libraryPath)
    }

    static func load() -> AppSettings {
        guard let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(AppSettings.self, from: d) else { return AppSettings() }
        return s
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    var libraryURL: URL {
        libraryPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) } ?? Library.defaultRoot
    }
}
