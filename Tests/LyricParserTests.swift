import XCTest
@testable import LyricsIsland

final class LyricParserTests: XCTestCase {
    func testYRCParsesAbsoluteWordTiming() {
        let input = "[1000,1200](0,400,夜)(400,800,航星)\n[2500,800](0,800,再见)"
        let lines = LyricParser.parseYRC(input)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].plainText, "夜航星")
        XCTAssertEqual(lines[0].start, 1, accuracy: 0.001)
        XCTAssertEqual(lines[0].words[1].start, 1.4, accuracy: 0.001)
        XCTAssertEqual(lines[0].words[1].end, 2.2, accuracy: 0.001)
    }

    func testLRCParsesMultipleTimestampsAndDistributesWords() {
        let lines = LyricParser.parseLRC("[00:01.50][00:03.00]海风吹过\n[00:05.20]月亮")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].start, 1.5, accuracy: 0.001)
        XCTAssertEqual(lines[1].start, 3, accuracy: 0.001)
        XCTAssertEqual(lines[0].plainText, "海风吹过")
        XCTAssertGreaterThan(lines[0].words[1].start, lines[0].words[0].start)
    }

    func testYRCPreferredAndLRCFallback() {
        let yrc = "[2000,1000](0,500,逐字)(500,500,歌词)"
        let result = LyricParser.parse(yrc: yrc, lrc: "[00:00.00]整句歌词")
        XCTAssertEqual(result.first?.plainText, "逐字歌词")
        let fallback = LyricParser.parse(yrc: "not yrc", lrc: "[00:00.00]整句歌词")
        XCTAssertEqual(fallback.first?.plainText, "整句歌词")
    }

    func testBinarySearchFindsLineAndWord() {
        let lines = LyricParser.parseYRC("[1000,1000](0,500,夜)(500,500,航)\n[3000,1000](0,1000,星)")
        XCTAssertEqual(LyricParser.position(at: 1.25, in: lines), LyricPosition(lineIndex: 0, wordIndex: 0))
        XCTAssertEqual(LyricParser.position(at: 1.75, in: lines), LyricPosition(lineIndex: 0, wordIndex: 1))
        XCTAssertNil(LyricParser.position(at: 2.5, in: lines))
        XCTAssertEqual(LyricParser.position(at: 3.2, in: lines), LyricPosition(lineIndex: 1, wordIndex: 0))
    }

    func testEmptyAndMalformedLyricsReturnNoLines() {
        XCTAssertTrue(LyricParser.parseYRC("").isEmpty)
        XCTAssertTrue(LyricParser.parseLRC("").isEmpty)
        XCTAssertTrue(LyricParser.parse(yrc: "[oops](bad)", lrc: "[00:xx]broken").isEmpty)
        XCTAssertNil(LyricParser.position(at: 0, in: []))
    }
}
