import Foundation
import CoreGraphics
import CNDI

/// Grabs a single frame from an NDI source by name. For checking the output end to end
/// (what ProPresenter will receive), not for live use.
public enum NDIGrab {
    public enum GrabError: Error, CustomStringConvertible {
        case runtime(String), sourceNotFound(String, [String]), noFrame
        public var description: String {
            switch self {
            case .runtime(let s): s
            case .sourceNotFound(let n, let all): "No NDI source matching “\(n)”. Visible: \(all.joined(separator: ", "))"
            case .noFrame: "Connected, but no video frame arrived."
            }
        }
    }

    public static func sources(timeout: TimeInterval = 3) throws -> [String] {
        let h = try handle()
        let create: CNDI_find_create_v2_fn = try sym(h, "NDIlib_find_create_v2")
        let destroy: CNDI_find_destroy_fn = try sym(h, "NDIlib_find_destroy")
        let wait: CNDI_find_wait_for_sources_fn = try sym(h, "NDIlib_find_wait_for_sources")
        let current: CNDI_find_get_current_sources_fn = try sym(h, "NDIlib_find_get_current_sources")
        var desc = NDIlib_find_create_t(show_local_sources: true, p_groups: nil, p_extra_ips: nil)
        guard let f = create(&desc) else { throw GrabError.runtime("find_create failed") }
        defer { destroy(f) }
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { _ = wait(f, 500) }
        var n: UInt32 = 0
        guard let list = current(f, &n) else { return [] }
        return (0..<Int(n)).compactMap { list[$0].p_ndi_name.map { String(cString: $0) } }
    }

    /// Returns the first frame from the source whose name contains `name` (premultiplied CGImage, alpha kept).
    public static func frame(from name: String, timeout: TimeInterval = 5) throws -> (image: CGImage, sourceName: String, alphaRange: ClosedRange<UInt8>) {
        let h = try handle()
        let create: CNDI_find_create_v2_fn = try sym(h, "NDIlib_find_create_v2")
        let destroy: CNDI_find_destroy_fn = try sym(h, "NDIlib_find_destroy")
        let wait: CNDI_find_wait_for_sources_fn = try sym(h, "NDIlib_find_wait_for_sources")
        let current: CNDI_find_get_current_sources_fn = try sym(h, "NDIlib_find_get_current_sources")
        let rcreate: CNDI_recv_create_v3_fn = try sym(h, "NDIlib_recv_create_v3")
        let rdestroy: CNDI_recv_destroy_fn = try sym(h, "NDIlib_recv_destroy")
        let capture: CNDI_recv_capture_v2_fn = try sym(h, "NDIlib_recv_capture_v2")
        let free: CNDI_recv_free_video_v2_fn = try sym(h, "NDIlib_recv_free_video_v2")

        var fdesc = NDIlib_find_create_t(show_local_sources: true, p_groups: nil, p_extra_ips: nil)
        guard let f = create(&fdesc) else { throw GrabError.runtime("find_create failed") }
        defer { destroy(f) }
        var source: NDIlib_source_t?, all: [String] = []
        let end = Date().addingTimeInterval(timeout)
        while Date() < end, source == nil {
            _ = wait(f, 500)
            var n: UInt32 = 0
            if let list = current(f, &n) {
                all = (0..<Int(n)).compactMap { list[$0].p_ndi_name.map { String(cString: $0) } }
                if let i = all.firstIndex(where: { $0.localizedCaseInsensitiveContains(name) }) { source = list[i] }
            }
        }
        guard let source, let srcName = source.p_ndi_name.map({ String(cString: $0) }) else { throw GrabError.sourceNotFound(name, all) }

        var rdesc = NDIlib_recv_create_v3_t(source_to_connect_to: source, color_format: 0, bandwidth: 100, allow_video_fields: false, p_ndi_recv_name: nil)
        guard let r = rcreate(&rdesc) else { throw GrabError.runtime("recv_create failed") }
        defer { rdestroy(r) }
        var v = NDIlib_video_frame_v2_t()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if capture(r, &v, nil, nil, 1000) == 1 /* video */ {
                defer { free(r, &v) }
                let w = Int(v.xres), hgt = Int(v.yres), stride = Int(v.line_stride_in_bytes)
                let bytes = UnsafeMutableRawPointer(v.p_data!)
                var lo: UInt8 = 255, hi: UInt8 = 0
                for y in 0..<hgt { for x in 0..<w { let a = bytes.load(fromByteOffset: y * stride + x * 4 + 3, as: UInt8.self); lo = min(lo, a); hi = max(hi, a) } }
                // NDI BGRA is straight alpha; let CoreGraphics premultiply on the way in.
                let cs = CGColorSpace(name: CGColorSpace.sRGB)!
                let data = Data(bytes: bytes, count: stride * hgt) as CFData
                let img = CGImage(width: w, height: hgt, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride, space: cs,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.first.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
                return (img, srcName, lo...hi)
            }
        }
        throw GrabError.noFrame
    }

    private static func handle() throws -> UnsafeMutableRawPointer {
        do { _ = try NDISender.runtimeLoaded() } catch { throw GrabError.runtime("\(error)") }
        guard let path = NDISender.loadedFrom, let h = dlopen(path, RTLD_NOW | RTLD_NOLOAD) ?? dlopen(path, RTLD_NOW) else {
            throw GrabError.runtime("NDI runtime not loaded")
        }
        return h
    }

    private static func sym<T>(_ h: UnsafeMutableRawPointer, _ name: String) throws -> T {
        guard let p = dlsym(h, name) else { throw GrabError.runtime("missing \(name)") }
        return unsafeBitCast(p, to: T.self)
    }
}
