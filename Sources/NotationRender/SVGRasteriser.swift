import Foundation
import WebKit

/// Rasterises SVG with WebKit (CoreSVG/NSImage mis-renders Verovio's nested SVG and <use> glyphs).
/// The SVG is drawn into an offscreen <canvas>, so the PNG keeps real alpha.
@MainActor
public final class SVGRasteriser: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private var ready: CheckedContinuation<Void, Error>?

    public override init() {
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 16, height: 16), configuration: WKWebViewConfiguration())
        super.init()
        webView.navigationDelegate = self
    }

    public func prepare() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            ready = c
            webView.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: nil)
        }
    }

    nonisolated public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { ready?.resume(); ready = nil }
    }

    /// Returns PNG data of the SVG scaled to `pixelWidth`.
    public func png(svg: String, pixelWidth: Int) async throws -> Data {
        let js = """
        const blob = new Blob([svg], {type: 'image/svg+xml'});
        const url = URL.createObjectURL(blob);
        const img = new Image();
        await new Promise((ok, fail) => { img.onload = ok; img.onerror = () => fail('svg decode failed'); img.src = url; });
        const w = width, h = Math.round(img.naturalHeight * width / img.naturalWidth);
        const c = document.createElement('canvas'); c.width = w; c.height = h;
        c.getContext('2d').drawImage(img, 0, 0, w, h);
        URL.revokeObjectURL(url);
        return c.toDataURL('image/png');
        """
        let result = try await webView.callAsyncJavaScript(js, arguments: ["svg": svg, "width": pixelWidth], contentWorld: .page)
        guard let dataURL = result as? String, let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else {
            throw ScoreRenderer.RenderError.svgDecodeFailed
        }
        return data
    }
}
