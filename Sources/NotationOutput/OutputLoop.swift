import Foundation

/// Keeps sending the current frame to NDI at a steady rate on a background thread.
/// NDI receivers (ProPresenter included) expect a continuous stream, even when the picture is still.
public final class OutputLoop: @unchecked Sendable {
    private let lock = NSLock()
    private var frame: Frame?
    private var sender: NDISender?
    private var thread: Thread?
    private var running = false
    public let fps: Int

    public init(fps: Int = 30) { self.fps = fps }

    public var isRunning: Bool { lock.withLock { running } }
    public var connections: Int { lock.withLock { sender?.connections ?? 0 } }
    public var senderName: String? { lock.withLock { sender?.name } }

    public func setFrame(_ f: Frame) { lock.withLock { frame = f } }

    public func start(ndiName: String) throws {
        stop()
        let s = try NDISender(name: ndiName)
        lock.withLock { sender = s; running = true }
        let t = Thread { [weak self] in self?.run() }
        t.name = "NDI output"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
    }

    public func stop() {
        lock.withLock { running = false }
        // The loop exits after its current send; drop the sender once it has.
        while thread?.isExecuting == true { usleep(5_000) }
        thread = nil
        lock.withLock { sender = nil }
    }

    private func run() {
        while true {
            let (s, f, go): (NDISender?, Frame?, Bool) = lock.withLock { (sender, frame, running) }
            guard go, let s else { return }
            if let f {
                s.send(bytes: f.straight, width: f.width, height: f.height, stride: f.stride, fps: fps)
            } else {
                usleep(useconds_t(1_000_000 / fps))
            }
        }
    }
}
