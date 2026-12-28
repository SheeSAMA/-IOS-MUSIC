import Foundation

struct LyricPosition: Equatable {
    let lineIndex: Int
    let wordIndex: Int
}

enum LyricParser {
    private static let lrcRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\](.*)$"#)
    private static let yrcHeaderRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\]"#)
    private static let yrcWordRegex = try! NSRegularExpression(pattern: #"\((\d+),(\d+),([^)]*)\)"#)

    static func parseYRC(_ text: String) -> [LyricLine] {
        let parsed = text.split(whereSeparator: \.isNewline).compactMap { rawLine -> LyricLine? in
            let line = String(rawLine)
            let fullRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let header = yrcHeaderRegex.firstMatch(in: line, range: fullRange),
                  let startRange = Range(header.range(at: 1), in: line),
                  let durationRange = Range(header.range(at: 2), in: line),
                  let startMS = Double(line[startRange]),
                  let durationMS = Double(line[durationRange]) else { return nil }

            let lineStart = startMS / 1000
            let lineEnd = lineStart + durationMS / 1000
            let wordMatches = yrcWordRegex.matches(in: line, range: fullRange)
            let words = wordMatches.compactMap { match -> LyricWord? in
                guard let offsetRange = Range(match.range(at: 1), in: line),
                      let durationRange = Range(match.range(at: 2), in: line),
                      let textRange = Range(match.range(at: 3), in: line),
                      let offsetMS = Double(line[offsetRange]),
                      let wordDurationMS = Double(line[durationRange]) else { return nil }
                let start = lineStart + offsetMS / 1000
                return LyricWord(text: String(line[textRange]), start: start, end: start + wordDurationMS / 1000)
            }
            guard !words.isEmpty else { return nil }
            return LyricLine(words: words, start: lineStart, end: max(lineEnd, words.last?.end ?? lineEnd))
        }
        return parsed.sorted { $0.start < $1.start }
    }

    static func parseLRC(_ text: String) -> [LyricLine] {
        var rows: [(time: TimeInterval, text: String)] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = lrcRegex.matches(in: line, range: range)
            guard !matches.isEmpty else { continue }
            for match in matches {
                guard let minRange = Range(match.range(at: 1), in: line),
                      let secRange = Range(match.range(at: 2), in: line),
                      let textRange = Range(match.range(at: 4), in: line),
                      let minutes = Double(line[minRange]),
                      let seconds = Double(line[secRange]) else { continue }
                let fraction: Double
                if match.range(at: 3).location == NSNotFound {
                    fraction = 0
                } else if let fractionRange = Range(match.range(at: 3), in: line), let rawFraction = Double(line[fractionRange]) {
                    let divisor = line[fractionRange].count == 1 ? 10.0 : (line[fractionRange].count == 2 ? 100.0 : 1000.0)
                    fraction = rawFraction / divisor
                } else {
                    fraction = 0
                }
                rows.append((minutes * 60 + seconds + fraction, String(line[textRange]).trimmingCharacters(in: .whitespaces)))
            }
        }
        rows.sort { $0.time < $1.time }
        return rows.enumerated().compactMap { index, row in
            guard !row.text.isEmpty else { return nil }
            let nextStart = rows[(index + 1)...].first(where: { !$0.text.isEmpty })?.time ?? row.time + 5
            let end = max(row.time + 0.2, nextStart)
            let chars = Array(row.text)
            let duration = (end - row.time) / Double(max(chars.count, 1))
            let words = chars.enumerated().map { offset, char in
                LyricWord(text: String(char), start: row.time + Double(offset) * duration, end: row.time + Double(offset + 1) * duration)
            }
            return LyricLine(words: words, start: row.time, end: end)
        }
    }

    static func parse(yrc: String?, lrc: String?) -> [LyricLine] {
        if let yrc, !yrc.isEmpty {
            let lines = parseYRC(yrc)
            if !lines.isEmpty { return lines }
        }
        return parseLRC(lrc ?? "")
    }

    static func position(at time: TimeInterval, in lines: [LyricLine]) -> LyricPosition? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        let lineIndex = max(0, low - 1)
        guard lines[lineIndex].start <= time, time < max(lines[lineIndex].end, lines[lineIndex].start + 0.2) else { return nil }
        let words = lines[lineIndex].words
        var wordLow = 0
        var wordHigh = words.count
        while wordLow < wordHigh {
            let mid = (wordLow + wordHigh) / 2
            if words[mid].start <= time { wordLow = mid + 1 } else { wordHigh = mid }
        }
        let wordIndex = max(0, min(words.count - 1, wordLow - 1))
        return LyricPosition(lineIndex: lineIndex, wordIndex: wordIndex)
    }
}
