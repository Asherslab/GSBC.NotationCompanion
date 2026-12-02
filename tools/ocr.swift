import Vision
import AppKit
import Foundation
// usage: ocr <png>... ; prints JSON {path: text} using only the lyric band (middle of the system)
var out: [String: String] = [:]
for path in CommandLine.arguments.dropFirst() {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let req = VNRecognizeTextRequest()
    req.recognitionLevel = .accurate
    req.usesLanguageCorrection = false
    // lyrics sit between the staves; credits sit at the bottom of the final line
    req.regionOfInterest = CGRect(x: 0, y: 0.30, width: 1, height: 0.45)
    try? VNImageRequestHandler(cgImage: cg).perform([req])
    let obs = (req.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
    out[path] = obs.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
}
let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
print(String(data: data, encoding: .utf8)!)
