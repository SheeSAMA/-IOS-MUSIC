import Foundation
import SwiftUI

enum SongSource: String, Codable, Hashable {
    case netease
    case qq
    var displayName: String { self == .qq ? "QQ音乐" : "网易云" }
}

struct Song: Identifiable, Codable, Hashable {
    let id: Int64
    let title: String
    let artist: String
    let album: String
    let coverURL: URL
    let duration: TimeInterval
    var liked: Bool
    var playable: Bool
    var source: SongSource = .netease
    var qqMid: String = ""
    var qqMediaMid: String = ""

    init(id: Int64, title: String, artist: String, album: String, coverURL: URL,
         duration: TimeInterval, liked: Bool, playable: Bool,
         source: SongSource = .netease, qqMid: String = "", qqMediaMid: String = "") {
        self.id = id; self.title = title; self.artist = artist; self.album = album
        self.coverURL = coverURL; self.duration = duration; self.liked = liked
        self.playable = playable; self.source = source; self.qqMid = qqMid; self.qqMediaMid = qqMediaMid
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        artist = try c.decode(String.self, forKey: .artist)
        album = try c.decodeIfPresent(String.self, forKey: .album) ?? ""
        coverURL = try c.decode(URL.self, forKey: .coverURL)
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        liked = try c.decodeIfPresent(Bool.self, forKey: .liked) ?? false
        playable = try c.decodeIfPresent(Bool.self, forKey: .playable) ?? true
        source = try c.decodeIfPresent(SongSource.self, forKey: .source) ?? .netease
        qqMid = try c.decodeIfPresent(String.self, forKey: .qqMid) ?? ""
        qqMediaMid = try c.decodeIfPresent(String.self, forKey: .qqMediaMid) ?? ""
    }

    var durationText: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

struct Playlist: Identifiable, Codable, Hashable {
    let id: Int64
    let name: String
    let coverURL: URL
    let trackCount: Int
    var songs: [Song]
    var subtitle: String = ""
}

struct LyricWord: Codable, Hashable {
    let text: String
    let start: TimeInterval
    let end: TimeInterval
}

struct LyricLine: Identifiable, Codable, Hashable {
    let id: UUID
    let words: [LyricWord]
    let start: TimeInterval
    let end: TimeInterval

    init(id: UUID = UUID(), words: [LyricWord], start: TimeInterval, end: TimeInterval) {
        self.id = id
        self.words = words
        self.start = start
        self.end = end
    }

    var plainText: String { words.map(\.text).joined() }
}

enum BackgroundMode: String, CaseIterable, Codable, Identifiable {
    case coverBlur
    case dynamicGradient
    case customImage
    case presetGradient

    var id: String { rawValue }
    var title: String {
        switch self {
        case .coverBlur: return "封面模糊"
        case .dynamicGradient: return "动态渐变"
        case .customImage: return "自定义图片"
        case .presetGradient: return "渐变预设"
        }
    }
}

enum AppearanceMode: String, CaseIterable, Codable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

enum LyricAnimationStyle: String, CaseIterable, Codable, Identifiable {
    case shimmer
    case bounce
    case wave
    case focus
    case minimal

    var id: String { rawValue }
    var title: String {
        switch self {
        case .shimmer: return "逐字流光"
        case .bounce: return "逐字弹跳"
        case .wave: return "波浪起伏"
        case .focus: return "模糊聚焦"
        case .minimal: return "极简整句"
        }
    }
    var description: String {
        switch self {
        case .shimmer: return "已唱字带轻微发光，适合沉浸聆听"
        case .bounce: return "字词依次弹起，像卡拉 OK 一样"
        case .wave: return "每个字跟随节拍柔和起伏"
        case .focus: return "焦点清晰，前后句逐级虚化"
        case .minimal: return "只保留整句换色，最省电"
        }
    }
}

enum PlaybackMode: String, CaseIterable, Codable, Identifiable {
    case sequence
    case shuffle
    case repeatOne

    var id: String { rawValue }
    var title: String {
        switch self {
        case .sequence: return "顺序播放"
        case .shuffle: return "随机播放"
        case .repeatOne: return "单曲循环"
        }
    }
}

struct ThemePreset: Identifiable, Hashable {
    let id: String
    let name: String
    let primaryHex: String
    let secondaryHex: String
    let darkBackgroundHex: String
    let lightBackgroundHex: String

    var primary: Color { Color(hex: primaryHex) }
    var secondary: Color { Color(hex: secondaryHex) }
    var darkBackground: Color { Color(hex: darkBackgroundHex) }
    var lightBackground: Color { Color(hex: lightBackgroundHex) }

    static let all: [ThemePreset] = [
        ThemePreset(id: "red", name: "默认红", primaryHex: "E94560", secondaryHex: "FF9A9E", darkBackgroundHex: "16141B", lightBackgroundHex: "FFF7F4"),
        ThemePreset(id: "klein", name: "克莱因蓝", primaryHex: "2854FF", secondaryHex: "70B5FF", darkBackgroundHex: "101521", lightBackgroundHex: "F3F7FF"),
        ThemePreset(id: "mint", name: "薄荷绿", primaryHex: "46D5B3", secondaryHex: "B5F4D2", darkBackgroundHex: "111A1A", lightBackgroundHex: "F1FFFB"),
        ThemePreset(id: "pink", name: "樱花粉", primaryHex: "F77EB5", secondaryHex: "FFD3E7", darkBackgroundHex: "1C151D", lightBackgroundHex: "FFF4F9"),
        ThemePreset(id: "amber", name: "琥珀橙", primaryHex: "FFB74D", secondaryHex: "FFE0A3", darkBackgroundHex: "1B1814", lightBackgroundHex: "FFF8EC"),
        ThemePreset(id: "graphite", name: "石墨灰", primaryHex: "A8B0C0", secondaryHex: "E3E8F0", darkBackgroundHex: "111317", lightBackgroundHex: "F6F7F9")
    ]
}

extension Color {
    init(hex: String) {
        let value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var integer: UInt64 = 0
        Scanner(string: value).scanHexInt64(&integer)
        let red, green, blue, alpha: UInt64
        switch value.count {
        case 3:
            (red, green, blue, alpha) = ((integer >> 8) * 17, (integer >> 4 & 0xF) * 17, (integer & 0xF) * 17, 255)
        case 6:
            (red, green, blue, alpha) = (integer >> 16, integer >> 8 & 0xFF, integer & 0xFF, 255)
        case 8:
            (red, green, blue, alpha) = (integer >> 24, integer >> 16 & 0xFF, integer >> 8 & 0xFF, integer & 0xFF)
        default:
            (red, green, blue, alpha) = (20, 20, 24, 255)
        }
        self.init(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, opacity: Double(alpha) / 255)
    }
}

/// 网易云播放音质档位，level 与 /song/enhance/player/url/v1 接口一致。
enum AudioQuality: String, CaseIterable, Codable, Identifiable {
    case sky        // 沉浸环绕声 Surround Audio
    case jymaster   // 超清母带 Master
    case jyeffect   // 高清臻音 Spatial Audio
    case hires      // Hi-Res
    case lossless   // 无损 SQ
    case exhigh     // 极高 HQ
    case higher     // 较高
    case standard   // 标准

    var id: String { rawValue }
    var level: String { rawValue }

    var title: String {
        switch self {
        case .sky: return "沉浸环绕声"
        case .jymaster: return "超清母带"
        case .jyeffect: return "高清臻音"
        case .hires: return "Hi-Res"
        case .lossless: return "无损 SQ"
        case .exhigh: return "极高 HQ"
        case .higher: return "较高"
        case .standard: return "标准"
        }
    }

    var subtitle: String {
        switch self {
        case .sky: return "Surround Audio · 环绕音感 最高5.1声道"
        case .jymaster: return "Master · 极致细节 192kHz/24bit"
        case .jyeffect: return "Spatial Audio · 清晰沉浸感 96kHz/24bit"
        case .hires: return "高解析度无损 最高192kHz/24bit"
        case .lossless: return "高保真无损 最高48kHz/16bit"
        case .exhigh: return "320kbps"
        case .higher: return "192kbps"
        case .standard: return "128kbps"
        }
    }

    var badge: String? {
        switch self {
        case .sky, .jymaster: return "SVIP"
        case .jyeffect, .hires, .lossless: return "VIP"
        case .exhigh, .higher, .standard: return nil
        }
    }

    var icon: String {
        switch self {
        case .sky: return "speaker.wave.3.fill"
        case .jymaster: return "circle.dotted.circle"
        case .jyeffect: return "diamond.fill"
        case .hires: return "waveform.path.ecg"
        case .lossless: return "hifispeaker.fill"
        case .exhigh, .higher, .standard: return "music.note"
        }
    }

    /// 请求不到所选档位时逐级降级，特殊声效先试本身再降到普通音质序列。
    var fallbackChain: [AudioQuality] {
        switch self {
        case .sky: return [.sky, .jymaster, .jyeffect, .hires, .lossless, .exhigh, .higher, .standard]
        case .jymaster: return [.jymaster, .jyeffect, .hires, .lossless, .exhigh, .higher, .standard]
        case .jyeffect: return [.jyeffect, .hires, .lossless, .exhigh, .higher, .standard]
        case .hires: return [.hires, .lossless, .exhigh, .higher, .standard]
        case .lossless: return [.lossless, .exhigh, .higher, .standard]
        case .exhigh: return [.exhigh, .higher, .standard]
        case .higher: return [.higher, .standard]
        case .standard: return [.standard]
        }
    }

    var encodeType: String {
        switch self {
        case .standard, .higher, .exhigh: return "mp3"
        default: return "flac"
        }
    }

    static func fromLegacyBitrate(_ bitrate: Int) -> AudioQuality {
        if bitrate >= 999000 { return .lossless }
        if bitrate >= 320000 { return .exhigh }
        if bitrate >= 192000 { return .higher }
        return .standard
    }
}

/// 本地音效滤镜（EQ 预设），对应网易云灵感调音台一类的听感调节。
enum SoundEffectPreset: String, CaseIterable, Codable, Identifiable {
    case original
    case vocalClear
    case bassBoost
    case surround
    case bright
    case night
    case live

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原声"
        case .vocalClear: return "通透人声"
        case .bassBoost: return "燃动低音"
        case .surround: return "沉浸环绕"
        case .bright: return "清亮高音"
        case .night: return "夜晚柔和"
        case .live: return "现场感"
        }
    }

    var subtitle: String {
        switch self {
        case .original: return "不做任何均衡处理"
        case .vocalClear: return "突出人声，齿音更干净"
        case .bassBoost: return "低频更扎实有力"
        case .surround: return "声场更宽，空间感更强"
        case .bright: return "高频通透，细节更亮"
        case .night: return "压低刺激频段，适合夜听"
        case .live: return "中频饱满，像在现场"
        }
    }

    var icon: String {
        switch self {
        case .original: return "waveform"
        case .vocalClear: return "person.wave.2.fill"
        case .bassBoost: return "speaker.wave.3.fill"
        case .surround: return "hifispeaker.2.fill"
        case .bright: return "sparkles"
        case .night: return "moon.fill"
        case .live: return "music.mic"
        }
    }

    /// 5 段 EQ 增益（dB），频点 60 / 230 / 910 / 3600 / 14000 Hz。
    var eqGains: [Float] {
        switch self {
        case .original: return [0, 0, 0, 0, 0]
        case .vocalClear: return [-2, -1, 2, 4, 2]
        case .bassBoost: return [6, 4, 0, 1, 2]
        case .surround: return [3, 1, -2, 2, 4]
        case .bright: return [-1, 0, 1, 3, 5]
        case .night: return [2, 1, 0, -3, -5]
        case .live: return [2, 3, 3, 1, -1]
        }
    }
}

/// 灵动岛歌词动效风格。
enum IslandLyricStyle: String, CaseIterable, Codable, Identifiable {
    case karaoke
    case bounce
    case wave
    case gradient
    case neon
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .karaoke: return "逐字流光"
        case .bounce: return "逐字弹跳"
        case .wave: return "波浪起伏"
        case .gradient: return "渐变扫光"
        case .neon: return "霓虹发光"
        case .minimal: return "极简整句"
        }
    }

    var subtitle: String {
        switch self {
        case .karaoke: return "唱到的字依次点亮"
        case .bounce: return "当前字轻轻弹起"
        case .wave: return "整句随节拍柔和起伏"
        case .gradient: return "主色到辅色的渐变文字"
        case .neon: return "带光晕的霓虹字效"
        case .minimal: return "只保留整句换色"
        }
    }
}

/// 灵动岛配色。
enum IslandColorTheme: String, CaseIterable, Codable, Identifiable {
    case followTheme
    case neteaseRed
    case sakura
    case mint
    case klein
    case amber
    case violet
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .followTheme: return "跟随主题"
        case .neteaseRed: return "网易红"
        case .sakura: return "樱花粉"
        case .mint: return "薄荷绿"
        case .klein: return "克莱因蓝"
        case .amber: return "琥珀橙"
        case .violet: return "紫罗兰"
        case .mono: return "纯白"
        }
    }

    /// (主色, 辅色)；followTheme 返回 nil，由主题决定。
    var hexPair: (String, String)? {
        switch self {
        case .followTheme: return nil
        case .neteaseRed: return ("E94560", "FF9A9E")
        case .sakura: return ("F77EB5", "FFD3E7")
        case .mint: return ("46D5B3", "B5F4D2")
        case .klein: return ("4D7CFE", "70B5FF")
        case .amber: return ("FFB74D", "FFE0A3")
        case .violet: return ("9B7EDE", "CDB4F6")
        case .mono: return ("FFFFFF", "C9CDD6")
        }
    }
}

enum SampleData {
    static let coverA = URL(string: "https://images.unsplash.com/photo-1519608487953-e999c86e7455?auto=format&fit=crop&w=900&q=80")!
    static let coverB = URL(string: "https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?auto=format&fit=crop&w=900&q=80")!
    static let coverC = URL(string: "https://images.unsplash.com/photo-1516280440614-37939bbacd81?auto=format&fit=crop&w=900&q=80")!
    static let coverD = URL(string: "https://images.unsplash.com/photo-1514525253161-7a46d19cd819?auto=format&fit=crop&w=900&q=80")!

    static let songs: [Song] = [
        Song(id: 1, title: "夜航星", artist: "不才 · 霓虹旅店", album: "晚安电台", coverURL: coverA, duration: 244, liked: true, playable: true),
        Song(id: 2, title: "海风吹过的夏天", artist: "陈粒", album: "小梦大半", coverURL: coverB, duration: 208, liked: false, playable: true),
        Song(id: 3, title: "月亮失眠了", artist: "房东的猫", album: "柔软时刻", coverURL: coverC, duration: 193, liked: true, playable: true),
        Song(id: 4, title: "凌晨三点的蓝", artist: "告五人", album: "带我去找夜生活", coverURL: coverD, duration: 221, liked: false, playable: true),
        Song(id: 5, title: "潮汐收藏家", artist: "落日飞车", album: "My Jinji", coverURL: coverA, duration: 276, liked: false, playable: true),
        Song(id: 6, title: "微光", artist: "椅子乐团", album: "Room Service", coverURL: coverB, duration: 188, liked: false, playable: true)
    ]

    static let playlists: [Playlist] = [
        Playlist(id: 100, name: "我喜欢的音乐", coverURL: coverA, trackCount: 128, songs: songs, subtitle: "把心动收藏起来"),
        Playlist(id: 101, name: "每日推荐", coverURL: coverB, trackCount: 30, songs: Array(songs.prefix(5)), subtitle: "今天的 30 首新鲜推荐"),
        Playlist(id: 102, name: "晚安电台", coverURL: coverC, trackCount: 24, songs: Array(songs.prefix(4)), subtitle: "适合关掉屏幕以后"),
        Playlist(id: 103, name: "海边散步", coverURL: coverD, trackCount: 18, songs: Array(songs.suffix(4)), subtitle: "耳机里的海风"),
        Playlist(id: 104, name: "工作专注", coverURL: coverA, trackCount: 42, songs: songs, subtitle: "不被打断的两个小时")
    ]

    static let lyrics: [Int64: [LyricLine]] = [
        1: [
            LyricLine(words: [LyricWord(text: "夜色把城市", start: 0, end: 1.8), LyricWord(text: "折成一盏灯", start: 1.8, end: 3.6)], start: 0, end: 3.6),
            LyricLine(words: [LyricWord(text: "我们在风里", start: 4.2, end: 5.8), LyricWord(text: "交换沉默", start: 5.8, end: 7.8)], start: 4.2, end: 7.8),
            LyricLine(words: [LyricWord(text: "把没说完的话", start: 8.5, end: 10.6), LyricWord(text: "留给星河", start: 10.6, end: 12.5)], start: 8.5, end: 12.5),
            LyricLine(words: [LyricWord(text: "如果明天会下雨", start: 13.3, end: 15.4), LyricWord(text: "就一起撑伞吧", start: 15.4, end: 17.4)], start: 13.3, end: 17.4),
            LyricLine(words: [LyricWord(text: "让每一束微光", start: 18.2, end: 20.4), LyricWord(text: "都找到回家的路", start: 20.4, end: 23.4)], start: 18.2, end: 23.4)
        ],
        2: [
            LyricLine(words: [LyricWord(text: "海风吹过耳边", start: 0, end: 2.8), LyricWord(text: "带走了夏天", start: 2.8, end: 5)], start: 0, end: 5),
            LyricLine(words: [LyricWord(text: "你说时间很慢", start: 5.7, end: 8), LyricWord(text: "我们正好并肩", start: 8, end: 10.6)], start: 5.7, end: 10.6),
            LyricLine(words: [LyricWord(text: "把心事写在沙滩", start: 11.2, end: 14), LyricWord(text: "等潮水来念", start: 14, end: 16.5)], start: 11.2, end: 16.5)
        ]
    ]
}


struct MusicComment: Identifiable, Hashable {
    let id: Int64
    let nickname: String
    let avatarURL: URL?
    let content: String
    var likedCount: Int
    var liked: Bool
    let timeText: String
    let source: SongSource
}

struct PrivateConversation: Identifiable, Hashable {
    let userID: Int64
    let nickname: String
    let avatarURL: URL?
    let lastText: String
    let unread: Int
    let togetherRoomID: String?
    let togetherInviterID: Int64?
    var id: Int64 { userID }
}

struct PrivateMessage: Identifiable, Hashable {
    let id: Int64
    let fromMe: Bool
    let text: String
    let timeText: String
    let togetherRoomID: String?
    let togetherInviterID: Int64?
}

struct TogetherRoom: Hashable {
    var roomID: String
    var inviterID: Int64?
    var memberNames: [String] = []
    var currentSongTitle: String = ""
}
