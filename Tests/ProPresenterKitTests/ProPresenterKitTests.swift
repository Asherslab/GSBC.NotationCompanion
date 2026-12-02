import XCTest
@testable import ProPresenterKit

final class StatusUpdateTests: XCTestCase {
    func testSplitsChunksAcrossReads() {
        var s = ChunkSplitter()
        XCTAssertEqual(s.feed(Data("{\"url\":\"a\"}\r\n\r\n{\"url\":".utf8)).count, 1)
        let rest = s.feed(Data("\"b\"}\r\n\r\n".utf8))
        XCTAssertEqual(rest.count, 1)
        XCTAssertEqual(String(decoding: rest[0], as: UTF8.self), "{\"url\":\"b\"}")
    }

    func testDecodesSlideStatus() {
        let json = #"{"url":"status/slide","data":{"current":{"text":"Silent night","notes":"","uuid":"A"},"next":{"text":"All is calm","notes":"","uuid":"B"}}}"#
        guard case let .slide(cur, next)? = StatusUpdate.decode(Data(json.utf8)) else { return XCTFail() }
        XCTAssertEqual(cur?.text, "Silent night")
        XCTAssertEqual(next?.uuid, "B")
    }

    func testDecodesNullPresentationAndIndex() {
        // Observed from ProPresenter 22.0.1 with nothing live.
        XCTAssertEqual(StatusUpdate.decode(Data(#"{"url":"presentation/current","data":{"presentation":null}}"#.utf8)),
                       .presentation(uuid: nil, name: nil))
        XCTAssertEqual(StatusUpdate.decode(Data(#"{"url":"presentation/slide_index","data":{"presentation_index":null}}"#.utf8)),
                       .slideIndex(index: nil, presentationUUID: nil, presentationName: nil))
        let idx = #"{"url":"presentation/slide_index","data":{"presentation_index":{"index":3,"presentation_id":{"uuid":"U","name":"Joy","index":2}}}}"#
        XCTAssertEqual(StatusUpdate.decode(Data(idx.utf8)), .slideIndex(index: 3, presentationUUID: "U", presentationName: "Joy"))
    }

    func testIgnoresOtherUpdates() {
        XCTAssertEqual(StatusUpdate.decode(Data(#"{"url":"timer/system_time","data":1796191359}"#.utf8)), .other(url: "timer/system_time"))
    }
}
