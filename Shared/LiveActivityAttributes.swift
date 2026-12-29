import ActivityKit
import Foundation

struct LyricsIslandAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var currentLineIndex: Int
        var lyricLine: String
        var nextLine: String
        var progress: Double
        var playbackPosition: TimeInterval
        var anchorDate: Date
        var currentWords: [LyricWord]
        var isPlaying: Bool
        var isInterlude: Bool
        var secondsUntilNextLine: Int
        var lyricFontName: String?
        var accentHex: String
        var secondaryHex: String
        var islandStyle: String

        init(currentLineIndex: Int = 0,
             lyricLine: String = "",
             nextLine: String = "",
             progress: Double = 0,
             playbackPosition: TimeInterval = 0,
             anchorDate: Date = .now,
             currentWords: [LyricWord] = [],
             isPlaying: Bool = true,
             isInterlude: Bool = false,
             secondsUntilNextLine: Int = 0,
             lyricFontName: String? = nil,
             accentHex: String = "E94560",
             secondaryHex: String = "FF9A9E",
             islandStyle: String = IslandLyricStyle.karaoke.rawValue) {
            self.currentLineIndex = currentLineIndex
            self.lyricLine = lyricLine
            self.nextLine = nextLine
            self.progress = progress
            self.playbackPosition = playbackPosition
            self.anchorDate = anchorDate
            self.currentWords = currentWords
            self.isPlaying = isPlaying
            self.isInterlude = isInterlude
            self.secondsUntilNextLine = secondsUntilNextLine
            self.lyricFontName = lyricFontName
            self.accentHex = accentHex
            self.secondaryHex = secondaryHex
            self.islandStyle = islandStyle
        }

        private enum CodingKeys: String, CodingKey {
            case currentLineIndex, lyricLine, nextLine, progress, playbackPosition
            case anchorDate, currentWords, isPlaying, isInterlude, secondsUntilNextLine
            case lyricFontName, accentHex, secondaryHex, islandStyle
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            currentLineIndex = try container.decodeIfPresent(Int.self, forKey: .currentLineIndex) ?? 0
            lyricLine = try container.decodeIfPresent(String.self, forKey: .lyricLine) ?? ""
            nextLine = try container.decodeIfPresent(String.self, forKey: .nextLine) ?? ""
            progress = try container.decodeIfPresent(Double.self, forKey: .progress) ?? 0
            playbackPosition = try container.decodeIfPresent(TimeInterval.self, forKey: .playbackPosition) ?? 0
            anchorDate = try container.decodeIfPresent(Date.self, forKey: .anchorDate) ?? .now
            currentWords = try container.decodeIfPresent([LyricWord].self, forKey: .currentWords) ?? []
            isPlaying = try container.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false
            isInterlude = try container.decodeIfPresent(Bool.self, forKey: .isInterlude) ?? false
            secondsUntilNextLine = try container.decodeIfPresent(Int.self, forKey: .secondsUntilNextLine) ?? 0
            lyricFontName = try container.decodeIfPresent(String.self, forKey: .lyricFontName)
            accentHex = try container.decodeIfPresent(String.self, forKey: .accentHex) ?? "E94560"
            secondaryHex = try container.decodeIfPresent(String.self, forKey: .secondaryHex) ?? "FF9A9E"
            islandStyle = try container.decodeIfPresent(String.self, forKey: .islandStyle) ?? IslandLyricStyle.karaoke.rawValue
        }
    }

    var songTitle: String
    var artist: String
    var coverURL: String
    /// 封面在 App Group 容器里的文件名，扩展优先读本地图，避免 AsyncImage 加载失败。
    var coverFileName: String
    var duration: TimeInterval
}
