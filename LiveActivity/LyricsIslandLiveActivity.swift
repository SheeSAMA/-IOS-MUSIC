import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

@main
struct LyricsIslandLiveActivityBundle: WidgetBundle {
    init() {
        SharedFontRegistrar.registerFontsFromAppGroup()
    }

    var body: some Widget {
        LyricsIslandLiveActivityWidget()
    }
}

struct LyricsIslandLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsIslandAttributes.self) { context in
            LockScreenLyricsView(context: context)
                .activityBackgroundTint(Color(hex: "101014"))
                .activitySystemActionForegroundColor(Color(hex: context.state.accentHex))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ExpandedArtwork(context: context)
                        .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityWaveform(isPlaying: context.state.isPlaying, color: Color(hex: context.state.accentHex), compact: false)
                        .frame(width: 28, height: 28)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    ExpandedSongHeading(context: context)
                        .padding(.horizontal, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedLyricsAndControls(context: context)
                        .padding(.top, 4)
                }
            } compactLeading: {
                CompactLeadingLyrics(context: context)
            } compactTrailing: {
                ActivityWaveform(isPlaying: context.state.isPlaying, color: Color(hex: context.state.accentHex), compact: true)
                    .frame(width: 22, height: 20)
            } minimal: {
                MinimalActivityView(context: context)
            }
            .keylineTint(Color(hex: context.state.accentHex))
            .widgetURL(URL(string: "lyricsisland://player"))
        }
    }
}

private struct CompactLeadingLyrics: View {
    let context: ActivityViewContext<LyricsIslandAttributes>

    var body: some View {
        HStack(spacing: 5) {
            ActivityArtwork(url: context.attributes.coverURL, fileName: context.attributes.coverFileName, cornerRadius: 8)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                if context.state.isInterlude {
                    Text("♪ ♪ ♪ 间奏中…")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                } else {
                    ActivityLyricText(state: context.state, fallback: currentLine, size: 13.5, weight: .semibold, compact: true)
                        .foregroundStyle(Color(hex: context.state.accentHex))
                }
                Text(context.state.isInterlude ? countdownText : context.state.nextLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .frame(maxWidth: 115, alignment: .leading)
        }
        .padding(.leading, 1)
    }

    private var currentLine: String {
        guard !context.state.lyricLine.isEmpty else { return context.attributes.songTitle }
        return context.state.lyricLine
    }

    private var countdownText: String {
        let seconds = ActivityClock.remainingSeconds(state: context.state)
        if context.state.nextLine.isEmpty { return "\(seconds) 秒后" }
        return "下一句 \(seconds) 秒后：\(context.state.nextLine)"
    }
}

private struct MinimalActivityView: View {
    let context: ActivityViewContext<LyricsIslandAttributes>

    var body: some View {
        HStack(spacing: 2) {
            ActivityArtwork(url: context.attributes.coverURL, fileName: context.attributes.coverFileName, cornerRadius: 6)
                .frame(width: 20, height: 20)
            Text(context.state.isInterlude ? "♪" : (context.state.lyricLine.isEmpty ? context.attributes.songTitle : context.state.lyricLine))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(hex: context.state.accentHex))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

private struct ExpandedArtwork: View {
    let context: ActivityViewContext<LyricsIslandAttributes>

    var body: some View {
        ActivityArtwork(url: context.attributes.coverURL, fileName: context.attributes.coverFileName, cornerRadius: 12)
            .frame(width: 52, height: 52)
    }
}

private struct ExpandedSongHeading: View {
    let context: ActivityViewContext<LyricsIslandAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(context.attributes.songTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(context.attributes.artist)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ExpandedLyricsAndControls: View {
    let context: ActivityViewContext<LyricsIslandAttributes>

    var body: some View {
        VStack(spacing: 7) {
            if context.state.isInterlude {
                VStack(spacing: 2) {
                    Text("♪ ♪ ♪ 間奏中…")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))
                    Text(context.state.nextLine.isEmpty ? "下一句 \(ActivityClock.remainingSeconds(state: context.state)) 秒后" : "下一句 \(ActivityClock.remainingSeconds(state: context.state)) 秒后：\(context.state.nextLine)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 2) {
                    ActivityLyricText(state: context.state,
                                      fallback: context.state.lyricLine.isEmpty ? context.attributes.songTitle : context.state.lyricLine,
                                      size: 15,
                                      weight: .bold)
                        .foregroundStyle(Color(hex: context.state.accentHex))
                    if !context.state.nextLine.isEmpty {
                        Text(context.state.nextLine)
                            .font(lyricFont(size: 12, weight: .medium, name: context.state.lyricFontName))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    if !context.state.lyricLine.isEmpty {
                        Text(context.attributes.songTitle + " · " + context.attributes.artist)
                            .font(.system(size: 9, weight: .regular))
                            .foregroundStyle(.white.opacity(0.38))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            ActivityProgressBar(state: context.state, duration: context.attributes.duration, color: Color(hex: context.state.accentHex))
                .frame(height: 4)

            HStack(spacing: 34) {
                ActivityControlLink(action: "previous", symbol: "backward.end.fill", label: "上一首")
                ActivityControlLink(action: "toggle", symbol: context.state.isPlaying ? "pause.fill" : "play.fill", label: context.state.isPlaying ? "暂停" : "播放", prominent: true)
                ActivityControlLink(action: "next", symbol: "forward.end.fill", label: "下一首")
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 3)
    }
}

private struct ActivityControlLink: View {
    let action: String
    let symbol: String
    let label: String
    var prominent: Bool = false

    var body: some View {
        Link(destination: URL(string: "lyricsisland://player/\(action)")!) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 18 : 15, weight: .semibold))
                .foregroundStyle(.white.opacity(prominent ? 1 : 0.82))
                .frame(width: prominent ? 34 : 24, height: 26)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
}

private struct LockScreenLyricsView: View {
    let context: ActivityViewContext<LyricsIslandAttributes>

    var body: some View {
        HStack(spacing: 14) {
            ActivityArtwork(url: context.attributes.coverURL, fileName: context.attributes.coverFileName, cornerRadius: 13)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.songTitle)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(context.attributes.artist)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    ActivityWaveform(isPlaying: context.state.isPlaying, color: Color(hex: context.state.accentHex), compact: false)
                        .frame(width: 28, height: 24)
                }

                if context.state.isInterlude {
                    Text("♪ ♪ ♪ 间奏中…")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))
                        .lineLimit(1)
                } else {
                    ActivityLyricText(state: context.state,
                                      fallback: context.state.lyricLine.isEmpty ? "纯音乐" : context.state.lyricLine,
                                      size: 14,
                                      weight: .semibold)
                        .foregroundStyle(Color(hex: context.state.accentHex))
                }
                if context.state.isInterlude && !context.state.nextLine.isEmpty {
                    Text("下一句 \(ActivityClock.remainingSeconds(state: context.state)) 秒后：\(context.state.nextLine)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }

                ActivityProgressBar(state: context.state, duration: context.attributes.duration, color: Color(hex: context.state.accentHex))
                    .frame(height: 3)

                HStack(spacing: 28) {
                    ActivityControlLink(action: "previous", symbol: "backward.end.fill", label: "上一首")
                    ActivityControlLink(action: "toggle", symbol: context.state.isPlaying ? "pause.fill" : "play.fill", label: context.state.isPlaying ? "暂停" : "播放", prominent: true)
                    ActivityControlLink(action: "next", symbol: "forward.end.fill", label: "下一首")
                    Spacer(minLength: 0)
                }
                .frame(height: 24)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(hex: "101014"))
        .widgetURL(URL(string: "lyricsisland://player"))
    }
}

private struct ActivityArtwork: View {
    let url: String
    var fileName: String = ""
    var cornerRadius: CGFloat = 8

    var body: some View {
        Group {
            if let localImage {
                Image(uiImage: localImage).resizable().scaledToFill()
            } else {
                AsyncImage(url: URL(string: url)) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            LinearGradient(colors: [Color(hex: "34313D"), Color(hex: "17151C")], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "waveform")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color(hex: "E94560"))
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 0.5))
    }

    private var localImage: UIImage? {
        guard !fileName.isEmpty, let container = AppGroup.containerURL else { return nil }
        return UIImage(contentsOfFile: container.appendingPathComponent(fileName).path)
    }
}

private struct ActivityWaveform: View {
    let isPlaying: Bool
    let color: Color
    let compact: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !isPlaying)) { timeline in
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: compact ? 2 : 3) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(isPlaying ? color : Color.white.opacity(0.42))
                        .frame(width: compact ? 3 : 4,
                               height: isPlaying ? barHeight(index: index, time: elapsed) : max(4, compact ? 5 : 6))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel(isPlaying ? "正在播放" : "已暂停")
    }

    private func barHeight(index: Int, time: TimeInterval) -> CGFloat {
        let phase = time * (2 * .pi / 0.7) + Double(index) * 2 * .pi * 0.15 / 0.7
        let base: Double = compact ? 10.5 : 15
        let amplitude: Double = compact ? 5.5 : 9
        return CGFloat(base + sin(phase) * amplitude)
    }
}

private struct ActivityProgressBar: View {
    let state: LyricsIslandAttributes.ContentState
    let duration: TimeInterval
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule()
                    .fill(color)
                    .frame(width: max(2, proxy.size.width * progress))
            }
        }
        .accessibilityLabel("播放进度 \(Int(progress * 100))%")
    }

    private var progress: CGFloat {
        guard duration > 0 else { return 0 }
        let base = min(max(state.progress, 0), 1)
        let elapsed = state.isPlaying ? max(0, Date.now.timeIntervalSince(state.anchorDate)) : 0
        return CGFloat(min(1, max(0, base + elapsed / duration)))
    }
}

private struct ActivityLyricText: View {
    let state: LyricsIslandAttributes.ContentState
    let fallback: String
    let size: CGFloat
    let weight: Font.Weight
    var compact: Bool = false

    private var style: IslandLyricStyle { IslandLyricStyle(rawValue: state.islandStyle) ?? .karaoke }
    private var accent: Color { Color(hex: state.accentHex) }
    private var secondary: Color { Color(hex: state.secondaryHex) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !state.isPlaying)) { timeline in
            let playhead = state.playbackPosition + (state.isPlaying ? max(0, timeline.date.timeIntervalSince(state.anchorDate)) : 0)
            content(playhead: playhead)
                .font(lyricFont(size: size, weight: weight, name: state.lyricFontName))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityLabel(fallback)
        }
    }

    @ViewBuilder
    private func content(playhead: TimeInterval) -> some View {
        switch style {
        case .minimal:
            Text(fallback).foregroundStyle(accent)
        case .gradient:
            Text(fallback)
                .foregroundStyle(LinearGradient(colors: [accent, secondary],
                                                startPoint: .leading, endPoint: .trailing))
        case .neon:
            Text(fallback)
                .foregroundStyle(accent)
                .shadow(color: accent.opacity(0.85), radius: 6)
                .shadow(color: secondary.opacity(0.5), radius: 12)
        case .karaoke, .bounce, .wave:
            if compact {
                // 紧凑岛宽度有限：单个 Text 逐字上色，避免逐字 HStack 挤压重叠。
                Text(attributedLine(playhead: playhead))
                    .shadow(color: style == .karaoke ? accent.opacity(0.4) : .clear, radius: 4)
                    .offset(y: style == .wave && state.isPlaying ? CGFloat(sin(playhead * 4)) * 1.6 : 0)
            } else if state.currentWords.isEmpty {
                Text(fallback).foregroundStyle(accent)
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(state.currentWords.enumerated()), id: \.offset) { index, word in
                        wordView(word: word, index: index, playhead: playhead)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func wordView(word: LyricWord, index: Int, playhead: TimeInterval) -> some View {
        let spoken = playhead >= word.start
        let active = playhead >= word.start && playhead < word.end
        let progress = min(1, max(0, (playhead - word.start) / max(0.001, word.end - word.start)))
        Text(word.text)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .allowsTightening(true)
            .foregroundStyle(spoken ? accent : .white.opacity(0.68))
            .shadow(color: style == .karaoke && spoken ? accent.opacity(0.45) : .clear, radius: 5)
            .offset(y: offsetY(index: index, active: active, progress: progress, playhead: playhead))
            .scaleEffect(style == .bounce && active ? 1 + 0.18 * sin(progress * .pi) : 1)
    }

    private func attributedLine(playhead: TimeInterval) -> AttributedString {
        var result = AttributedString()
        if state.currentWords.isEmpty {
            var piece = AttributedString(fallback)
            piece.foregroundColor = accent
            return piece
        }
        for word in state.currentWords {
            var piece = AttributedString(word.text)
            piece.foregroundColor = playhead >= word.start ? accent : Color.white.opacity(0.68)
            result += piece
        }
        return result
    }

    private func offsetY(index: Int, active: Bool, progress: Double, playhead: TimeInterval) -> CGFloat {
        switch style {
        case .bounce:
            return active ? -3.5 * sin(progress * .pi) : 0
        case .wave:
            return state.isPlaying ? CGFloat(sin(playhead * 4 + Double(index) * 0.55)) * 2.2 : 0
        default:
            return 0
        }
    }
}

private enum ActivityClock {
    static func remainingSeconds(state: LyricsIslandAttributes.ContentState) -> Int {
        guard state.isPlaying else { return max(0, state.secondsUntilNextLine) }
        let elapsed = max(0, Date.now.timeIntervalSince(state.anchorDate))
        return max(0, state.secondsUntilNextLine - Int(elapsed))
    }
}

private func lyricFont(size: CGFloat, weight: Font.Weight, name: String?) -> Font {
    guard let name, !name.isEmpty else { return .system(size: size, weight: weight) }
    return .custom(name, size: size, relativeTo: .headline)
}

