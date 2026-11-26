import Foundation
import Testing
@testable import LCManagerKit

struct SourceURLListTests {
    @Test
    func reviewsNewURLsInOrderAndIgnoresAlreadySavedSubscriptions() throws {
        let existing = try SourceClient.url(from: "https://example.com/saved")
        let input = "\u{FEFF}# Sources\r\nHTTPS://EXAMPLE.COM:443/first#old\r\n\r\n"
            + "http://example.com/insecure\nhttps://example.com/first\nhttps://example.com/saved\n"
            + "https://example.com/second%2Fsource?q=1\n"
        let review = try SourceURLList(text: input, excluding: [existing])
        #expect(review.urls.map(\.absoluteString) == [
            "https://example.com/first", "https://example.com/second%2Fsource?q=1"
        ])
        #expect(review.invalidLines == [4])
        #expect(review.duplicateCount == 2)
    }

    @Test
    func exportedListRoundTripsThroughAUTF8File() throws {
        let input = try SourceURLList(text: "https://example.com/source?q=1\nhttps://example.org/")
        let data = try SourceURLList.encode(input.urls)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try data.write(to: file)

        let restored = try SourceURLList(text: SourceURLList.readText(from: file))
        #expect(restored.urls == input.urls)
        #expect(restored.invalidLines.isEmpty)

        try Data([0xFF]).write(to: file)
        #expect(throws: SourceError.invalidSourceListEncoding) {
            try SourceURLList.readText(from: file)
        }
        try Data(count: SourceURLList.maximumBytes + 1).write(to: file)
        #expect(throws: SourceError.sourceListTooLarge) {
            try SourceURLList.readText(from: file)
        }
    }
}
