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
             accentHex: String = "E94560") {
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
        }
    }

    var songTitle: String
    var artist: String
    var coverURL: String
    var duration: TimeInterval
}
