import Foundation
import Metal
import CoreGraphics
import CSyphonShim

/// Publishes frames as a Syphon server (same Mac only). Syphon.framework is found at runtime in the
/// app's Frameworks folder or ./vendor (see scripts/build-syphon.sh).
@MainActor
public final class SyphonOutput {
    public enum SyphonError: Error, CustomStringConvertible {
        case frameworkMissing([String]), noMetal, serverFailed
        public var description: String {
            switch self {
            case .frameworkMissing(let p): "Syphon.framework not found (run scripts/build-syphon.sh). Looked in: \(p.joined(separator: ", "))"
            case .noMetal: "No Metal device."
            case .serverFailed: "Could not create the Syphon server."
            }
        }
    }

    public static var frameworkPaths: [String] {
        var p: [String] = []
        if let fw = Bundle.main.privateFrameworksPath { p.append(fw + "/Syphon.framework") }
        // Development: the package's vendor folder, relative to the built executable or the working directory.
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        var dir = exe.deletingLastPathComponent()
        for _ in 0..<5 { p.append(dir.appendingPathComponent("vendor/Syphon.framework").path); dir = dir.deletingLastPathComponent() }
        p.append(FileManager.default.currentDirectoryPath + "/vendor/Syphon.framework")
        return p
    }

    /// Visible Syphon servers (for checking the output); empty if Syphon can't be loaded.
    public static func visibleServers() -> [String] {
        guard CSyphonLoad(frameworkPaths) != nil else { return [] }
        return CSyphonServerNames()
    }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let server: CSyphonServer
    private var texture: MTLTexture?
    public let name: String

    public init(name: String) throws {
        guard CSyphonLoad(Self.frameworkPaths) != nil else { throw SyphonError.frameworkMissing(Self.frameworkPaths) }
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw SyphonError.noMetal }
        guard let s = CSyphonServer(name: name, device: d) else { throw SyphonError.serverFailed }
        device = d; queue = q; server = s; self.name = name
    }

    deinit { server.stop() }

    public var hasClients: Bool { server.hasClients }

    /// Publishes a premultiplied BGRA frame. Syphon clients keep the last frame, so call this only on change.
    public func publish(_ frame: Frame) {
        if texture?.width != frame.width || texture?.height != frame.height {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: frame.width, height: frame.height, mipmapped: false)
            desc.usage = [.shaderRead]
            desc.storageMode = .managed
            texture = device.makeTexture(descriptor: desc)
        }
        guard let texture, let data = frame.premultiplied.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return }
        texture.replace(region: MTLRegionMake2D(0, 0, frame.width, frame.height), mipmapLevel: 0,
                        withBytes: bytes, bytesPerRow: frame.premultiplied.bytesPerRow)
        guard let cb = queue.makeCommandBuffer() else { return }
        server.publishTexture(texture, commandBuffer: cb)
        cb.commit()
    }
}
