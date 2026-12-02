import Foundation
import CNDI

/// Sends BGRA frames (straight alpha) as an NDI source. libndi is loaded at runtime from,
/// in order: the app bundle's Frameworks, `$NDI_RUNTIME_DIR_V6`, the NDI SDK install, and NDI Tools.
public final class NDISender {
    public enum NDIError: Error, CustomStringConvertible {
        case libraryNotFound([String]), symbolMissing(String), initFailed, createFailed
        public var description: String {
            switch self {
            case .libraryNotFound(let paths): "NDI runtime (libndi.dylib) not found. Looked in: \(paths.joined(separator: ", "))"
            case .symbolMissing(let s): "NDI runtime is missing \(s)."
            case .initFailed: "NDI failed to initialise (unsupported CPU?)."
            case .createFailed: "Could not create the NDI sender."
            }
        }
    }

    private struct API {
        let initialize: CNDI_initialize_fn
        let version: CNDI_version_fn?
        let sendCreate: CNDI_send_create_fn
        let sendDestroy: CNDI_send_destroy_fn
        let sendVideo: CNDI_send_send_video_v2_fn
        let connections: CNDI_send_get_no_connections_fn?
    }

    nonisolated(unsafe) private static var api: API?
    private static let lock = NSLock()
    public private(set) static var loadedFrom: String?

    public static var candidatePaths: [String] {
        var p: [String] = []
        if let fw = Bundle.main.privateFrameworksPath { p.append(fw + "/libndi.dylib") }
        if let env = ProcessInfo.processInfo.environment["NDI_RUNTIME_DIR_V6"] { p.append(env + "/libndi.dylib") }
        p += [
            "/Library/NDI SDK for Apple/lib/macOS/libndi.dylib",
            "/usr/local/lib/libndi.dylib",
            NSHomeDirectory() + "/Documents/Git/GSBC.YoloPTZ/GSBC.YoloPTZ.CLI/libndi.dylib",  // dev fallback
            "/Applications/NDI Video Monitor.app/Contents/Frameworks/libndi.dylib",
        ]
        return p
    }

    private static func loadAPI() throws -> API {
        lock.lock(); defer { lock.unlock() }
        if let api { return api }
        var handle: UnsafeMutableRawPointer?
        for path in candidatePaths where FileManager.default.fileExists(atPath: path) {
            if let h = dlopen(path, RTLD_NOW | RTLD_LOCAL) { handle = h; loadedFrom = path; break }
        }
        guard let handle else { throw NDIError.libraryNotFound(candidatePaths) }
        func sym<T>(_ name: String, _: T.Type) throws -> T {
            guard let p = dlsym(handle, name) else { throw NDIError.symbolMissing(name) }
            return unsafeBitCast(p, to: T.self)
        }
        func opt<T>(_ name: String, _: T.Type) -> T? { dlsym(handle, name).map { unsafeBitCast($0, to: T.self) } }
        let a = API(
            initialize: try sym("NDIlib_initialize", CNDI_initialize_fn.self),
            version: opt("NDIlib_version", CNDI_version_fn.self),
            sendCreate: try sym("NDIlib_send_create", CNDI_send_create_fn.self),
            sendDestroy: try sym("NDIlib_send_destroy", CNDI_send_destroy_fn.self),
            sendVideo: try sym("NDIlib_send_send_video_v2", CNDI_send_send_video_v2_fn.self),
            connections: opt("NDIlib_send_get_no_connections", CNDI_send_get_no_connections_fn.self)
        )
        guard a.initialize() else { throw NDIError.initFailed }
        api = a
        return a
    }

    /// Loads and initialises the runtime; returns where it came from.
    @discardableResult
    public static func runtimeLoaded() throws -> String {
        _ = try loadAPI()
        return loadedFrom ?? "?"
    }

    public static var runtimeVersion: String? {
        guard let api = try? loadAPI(), let v = api.version?() else { return nil }
        return String(cString: v)
    }

    /// 'BGRA' FourCC: straight-alpha 8-bit BGRA.
    static let fourCCBGRA: Int32 = Int32(UInt8(ascii: "B")) | Int32(UInt8(ascii: "G")) << 8 | Int32(UInt8(ascii: "R")) << 16 | Int32(UInt8(ascii: "A")) << 24

    private let api: API
    private let instance: NDIlib_send_instance_t
    public let name: String

    public init(name: String) throws {
        let loaded = try Self.loadAPI()
        api = loaded
        self.name = name
        let created: NDIlib_send_instance_t? = name.withCString { n in
            var desc = NDIlib_send_create_t(p_ndi_name: n, p_groups: nil, clock_video: true, clock_audio: false)
            return loaded.sendCreate(&desc)
        }
        guard let created else { throw NDIError.createFailed }
        instance = created
    }

    deinit { api.sendDestroy(instance) }

    /// Number of receivers currently connected (0 if the runtime can't say).
    public var connections: Int { api.connections.map { Int($0(instance, 0)) } ?? 0 }

    /// Sends one frame. `bytes` must be BGRA with straight alpha, `stride` bytes per row.
    /// With clock_video on, this blocks to pace output at the given frame rate.
    public func send(bytes: UnsafeMutableRawPointer, width: Int, height: Int, stride: Int, fps: Int = 30) {
        var frame = NDIlib_video_frame_v2_t(
            xres: Int32(width), yres: Int32(height), FourCC: Self.fourCCBGRA,
            frame_rate_N: Int32(fps * 1000), frame_rate_D: 1000,
            picture_aspect_ratio: Float(width) / Float(height),
            frame_format_type: 1 /* progressive */,
            timecode: Int64.max /* synthesize */,
            p_data: bytes.assumingMemoryBound(to: UInt8.self),
            line_stride_in_bytes: Int32(stride), p_metadata: nil, timestamp: 0
        )
        api.sendVideo(instance, &frame)
    }
}
