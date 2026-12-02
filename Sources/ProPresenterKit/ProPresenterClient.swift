import Foundation

/// What the companion needs to know about ProPresenter at any moment.
public struct ProPresenterState: Equatable, Sendable {
    public var connected = false
    public var hostDescription: String?
    public var presentationName: String?
    public var presentationUUID: String?
    public var slideIndex: Int?
    public var currentText: String?
    public var currentNotes: String?
    public var currentSlideUUID: String?
    public var nextText: String?
    public var lastError: String?
    public init() {}
}

/// One update from `POST /v1/status/updates`.
public enum StatusUpdate: Equatable, Sendable {
    case slide(current: SlideStatus?, next: SlideStatus?)
    case slideIndex(index: Int?, presentationUUID: String?, presentationName: String?)
    case presentation(uuid: String?, name: String?)
    case other(url: String)

    public struct SlideStatus: Equatable, Sendable {
        public var text: String
        public var notes: String
        public var uuid: String
    }

    /// Decodes one chunk: `{"url":"status/slide","data":{...}}`.
    public static func decode(_ data: Data) -> StatusUpdate? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawURL = obj["url"] as? String else { return nil }
        let url = rawURL.hasPrefix("/v1/") ? String(rawURL.dropFirst(4)) : rawURL
        let d = obj["data"] as? [String: Any]
        switch url {
        case "status/slide":
            func slide(_ k: String) -> SlideStatus? {
                guard let s = d?[k] as? [String: Any] else { return nil }
                let text = s["text"] as? String ?? ""
                let uuid = s["uuid"] as? String ?? ""
                if text.isEmpty && uuid.isEmpty { return nil }
                return SlideStatus(text: text, notes: s["notes"] as? String ?? "", uuid: uuid)
            }
            return .slide(current: slide("current"), next: slide("next"))
        case "presentation/slide_index":
            let pi = d?["presentation_index"] as? [String: Any]
            let pid = pi?["presentation_id"] as? [String: Any]
            return .slideIndex(index: pi?["index"] as? Int, presentationUUID: pid?["uuid"] as? String, presentationName: pid?["name"] as? String)
        case "presentation/current", "presentation/active":
            let p = d?["presentation"] as? [String: Any]
            let id = p?["id"] as? [String: Any]
            return .presentation(uuid: id?["uuid"] as? String, name: id?["name"] as? String)
        default:
            return .other(url: url)
        }
    }
}

/// Splits the chunked stream into JSON objects (separated by CRLF CRLF, though any blank line is accepted).
public struct ChunkSplitter {
    private var buffer = Data()
    public init() {}

    public mutating func feed(_ bytes: Data) -> [Data] {
        buffer.append(bytes)
        var out: [Data] = []
        while let r = buffer.range(of: Data("\n\n".utf8)) ?? buffer.range(of: Data("\r\n\r\n".utf8)) {
            let chunk = buffer[..<r.lowerBound]
            buffer.removeSubrange(..<r.upperBound)
            let trimmed = Data(String(decoding: chunk, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).utf8)
            if !trimmed.isEmpty { out.append(trimmed) }
        }
        return out
    }
}

/// Follows ProPresenter over its HTTP API and publishes state changes.
@MainActor
public final class ProPresenterClient {
    public private(set) var state = ProPresenterState()
    public var onChange: ((ProPresenterState) -> Void)?

    public var host: String
    public var port: Int
    private var task: Task<Void, Never>?
    private let session: URLSession

    public init(host: String = "127.0.0.1", port: Int = 50001) {
        self.host = host; self.port = port
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3600 * 24
        cfg.timeoutIntervalForResource = 3600 * 24 * 7
        session = URLSession(configuration: cfg)
    }

    var base: URL { URL(string: "http://\(host):\(port)/")! }

    public func start() {
        stop()
        task = Task { [weak self] in await self?.runForever() }
    }

    public func stop() {
        task?.cancel(); task = nil
        update { $0.connected = false }
    }

    private func update(_ f: (inout ProPresenterState) -> Void) {
        var s = state; f(&s)
        if s != state { state = s; onChange?(s) }
    }

    private func runForever() async {
        var delay: UInt64 = 1
        while !Task.isCancelled {
            do {
                try await connectOnce()
                delay = 1
            } catch is CancellationError {
                return
            } catch {
                update { $0.connected = false; $0.lastError = "\(error.localizedDescription)" }
            }
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            delay = min(delay * 2, 5)
        }
    }

    private func connectOnce() async throws {
        // Identify the host first (also a cheap reachability check).
        let (vdata, _) = try await session.data(from: base.appendingPathComponent("version"))
        let version = (try? JSONSerialization.jsonObject(with: vdata) as? [String: Any])?["host_description"] as? String

        // Prime state: the stream only reports slide status on change.
        if let primed = try? await session.data(from: base.appendingPathComponent("v1/status/slide")) {
            let wrapped = "{\"url\":\"status/slide\",\"data\":" + String(decoding: primed.0, as: UTF8.self) + "}"
            if let u = StatusUpdate.decode(Data(wrapped.utf8)) { apply(u) }
        }

        var req = URLRequest(url: base.appendingPathComponent("v1/status/updates"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["status/slide", "presentation/slide_index", "presentation/current"])
        let (bytes, response) = try await session.bytes(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "ProPresenter refused the status stream (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))"])
        }
        update { $0.connected = true; $0.hostDescription = version; $0.lastError = nil }

        // ProPresenter's stream reports a slide change about 200–350 ms late; asking directly sees it within
        // ~20 ms. Poll alongside the stream (which stays as the fallback and for anything not polled).
        let poller = Task { [weak self] in await self?.poll() }
        defer { poller.cancel() }

        var splitter = ChunkSplitter()
        var pending = Data()
        for try await byte in bytes {
            pending.append(byte)
            // Flush on newline to keep latency low without per-byte parsing.
            if byte == 0x0A {
                for chunk in splitter.feed(pending) { if let u = StatusUpdate.decode(chunk) { apply(u) } }
                pending.removeAll(keepingCapacity: true)
            }
        }
        throw URLError(.networkConnectionLost)
    }

    /// Interval between polls of the live slide. Local requests take ~1 ms, so this is cheap.
    public var pollInterval: Double = 0.03

    private func poll() async {
        var last: [String: Data] = [:]
        while !Task.isCancelled {
            for path in ["presentation/slide_index", "status/slide"] {
                guard let (d, r) = try? await session.data(from: base.appendingPathComponent("v1/" + path)),
                      (r as? HTTPURLResponse)?.statusCode == 200, last[path] != d else { continue }
                last[path] = d
                let wrapped = "{\"url\":\"\(path)\",\"data\":" + String(decoding: d, as: UTF8.self) + "}"
                if let u = StatusUpdate.decode(Data(wrapped.utf8)) { apply(u) }
            }
            try? await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
        }
    }

    func apply(_ u: StatusUpdate) {
        update { s in
            switch u {
            case let .slide(current, next):
                s.currentText = current?.text; s.currentNotes = current?.notes; s.currentSlideUUID = current?.uuid
                s.nextText = next?.text
            case let .slideIndex(index, uuid, name):
                s.slideIndex = index
                if let uuid { s.presentationUUID = uuid }
                if let name { s.presentationName = name }
            case let .presentation(uuid, name):
                s.presentationUUID = uuid; s.presentationName = name
            case .other: break
            }
        }
    }

    /// Fetches the active presentation's slides (text per slide, in order) for pre-rendering.
    public func activePresentationSlides() async throws -> [String] {
        let (d, _) = try await session.data(from: base.appendingPathComponent("v1/presentation/active"))
        guard let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let p = obj["presentation"] as? [String: Any], let groups = p["groups"] as? [[String: Any]] else { return [] }
        return groups.flatMap { ($0["slides"] as? [[String: Any]] ?? []).map { $0["text"] as? String ?? "" } }
    }
}
