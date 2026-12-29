import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct PlayerScreen: View {
    let onDismiss: () -> Void
    @EnvironmentObject private var player: PlayerStore
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var account: AccountStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var dragOffset: CGSize = .zero
    @State private var browsingLyrics = false
    @State private var returnTask: Task<Void, Never>?
    @State private var showingError = false
    @State private var showingComments = false
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                PlayerBackdrop(song: player.currentSong, theme: theme, isPlaying: player.isPlaying, reduceMotion: reduceMotion || isLowPower)
                    .ignoresSafeArea()
                Color.black.opacity(0.25).ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 24)
                        .padding(.top, max(geometry.safeAreaInsets.top, 12) + 3)
                    Spacer(minLength: 14)
                    artwork(size: min(320, geometry.size.width - 74, geometry.size.height * 0.37))
                    songMetadata
                        .padding(.top, 24)
                    lyricsSection
                        .frame(maxHeight: .infinity)
                        .padding(.top, 14)
                    PlaybackScrubber(currentTime: player.currentTime, duration: player.duration, seek: player.seek(to:))
                        .padding(.horizontal, 26)
                        .padding(.bottom, 14)
                    controls
                        .padding(.horizontal, 34)
                        .padding(.bottom, max(geometry.safeAreaInsets.bottom, 18) + 4)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .offset(y: max(0, dragOffset.height))
                .scaleEffect(1 - min(0.08, max(0, dragOffset.height) / 900))
                .opacity(1 - min(0.32, max(0, dragOffset.height) / 800))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20)
                .onChanged { value in
                    if value.translation.height > 0 { dragOffset = value.translation }
                }
                .onEnded { value in
                    if value.translation.height > 120 { close() }
                    else { withAnimation(.spring(response: 0.5, dampingFraction: 0.84)) { dragOffset = .zero } }
                })
        }
        .sheet(isPresented: $showingComments) {
            if let song = player.currentSong {
                CommentsSheet(song: song)
                    .environmentObject(theme)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .onChange(of: player.errorMessage) { showingError = $0 != nil }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .alert("播放状态", isPresented: $showingError) {
            Button("好", role: .cancel) { player.errorMessage = nil }
        } message: { Text(player.errorMessage ?? "") }
    }

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(PressScaleStyle())
            Spacer()
            VStack(spacing: 3) {
                Text("正在播放").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                Text(player.mode.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.primary)
            }
            Spacer()
            Menu {
                Button { player.setMode(.sequence) } label: { Label("顺序播放", systemImage: "list.number") }
                Button { player.setMode(.shuffle) } label: { Label("随机播放", systemImage: "shuffle") }
                Button { player.setMode(.repeatOne) } label: { Label("单曲循环", systemImage: "repeat.1") }
                Divider()
                Menu("播放音质") {
                    ForEach(AudioQuality.allCases) { quality in
                        Button {
                            player.setAudioQuality(quality)
                        } label: {
                            if player.audioQuality == quality {
                                Label(quality.title, systemImage: "checkmark")
                            } else {
                                Text(quality.title)
                            }
                        }
                    }
                }
                Menu("音效滤镜") {
                    ForEach(SoundEffectPreset.allCases) { preset in
                        Button {
                            player.soundEffect = preset
                        } label: {
                            if player.soundEffect == preset {
                                Label(preset.title, systemImage: "checkmark")
                            } else {
                                Text(preset.title)
                            }
                        }
                    }
                }
                Divider()
                Button { showingComments = true } label: { Label("评论区", systemImage: "text.bubble") }
                Menu("睡眠定时") {
                    Button("关闭") { player.setSleepTimer(minutes: 0) }
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        Button("\(minutes) 分钟后停止") { player.setSleepTimer(minutes: minutes) }
                    }
                }
                Divider()
                Button("播放速度 0.75×") { player.setPlaybackRate(0.75) }
                Button("播放速度 1×") { player.setPlaybackRate(1) }
                Button("播放速度 1.25×") { player.setPlaybackRate(1.25) }
                Button("播放速度 1.5×") { player.setPlaybackRate(1.5) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
    }

    private func artwork(size: CGFloat) -> some View {
        ZStack {
            if let song = player.currentSong {
                AsyncImage(url: song.coverURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { CoverFallback(color: theme.primary) }
                }
            } else {
                CoverFallback(color: theme.primary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: theme.primary.opacity(player.isPlaying ? 0.22 : 0.07), radius: 32, y: 14)
        .scaleEffect(player.isPlaying && !reduceMotion && !isLowPower ? 1.01 : (player.isPlaying ? 1 : 0.95))
        .brightness(player.isPlaying ? 0 : -0.12)
        .animation(reduceMotion || isLowPower ? nil : .easeInOut(duration: 4).repeatForever(autoreverses: true), value: player.isPlaying)
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .gesture(DragGesture(minimumDistance: 35).onEnded { value in
            if value.translation.width < -45 { player.next() }
            if value.translation.width > 45 { player.previous() }
        })
        .accessibilityLabel("專輯封面，左右滑動切歌")
    }

    private var songMetadata: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(player.currentSong?.title ?? "選擇一首歌")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(player.currentSong?.artist ?? "在歌單中點選歌曲开始播放")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.63))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let info = player.currentQualityInfo {
                        Text(info.displayText)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(theme.primary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().stroke(theme.primary.opacity(0.6), lineWidth: 0.7))
                    }
                    if player.soundEffect != .original {
                        Text(player.soundEffect.title)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 0.7))
                    }
                }
            }
            Spacer(minLength: 6)
            Button {
                guard let song = player.currentSong else { return }
                let liked = !song.liked
                player.setLikedLocally(liked)
                account.setLiked(song, liked: liked)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: player.currentSong?.liked == true ? "heart.fill" : "heart")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(player.currentSong?.liked == true ? theme.primary : .white.opacity(0.78))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(player.currentSong?.liked == true ? "取消喜欢" : "喜欢")
        }
        .padding(.horizontal, 28)
    }

    private var lyricsSection: some View {
        GeometryReader { proxy in
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        if player.lyrics.isEmpty {
                            VStack(spacing: 9) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 24, weight: .light))
                                    .foregroundStyle(theme.primary.opacity(0.82))
                                Text("纯音乐").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white.opacity(0.78))
                                Text("这首歌暂无可用歌词").font(.system(size: 12)).foregroundStyle(.white.opacity(0.42))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: proxy.size.height * 0.72)
                        } else {
                            ForEach(player.lyrics.indices, id: \.self) { index in
                                lyricRow(index: index, width: proxy.size.width)
                                    .id(index)
                                    .contentShape(Rectangle())
                                    .onTapGesture { player.seek(to: player.lyrics[index].start) }
                            }
                            .padding(.vertical, proxy.size.height * 0.32)
                        }
                    }
                    .frame(width: proxy.size.width)
                }
                .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in userBrowsedLyrics() })
                .onChange(of: player.currentLineIndex) { index in
                    guard !browsingLyrics, index >= 0 else { return }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.85)) {
                        scrollProxy.scrollTo(index, anchor: .center)
                    }
                }
                .onAppear {
                    if player.currentLineIndex >= 0 { scrollProxy.scrollTo(player.currentLineIndex, anchor: .center) }
                }
            }
        }
        .overlay(alignment: .top) {
            if browsingLyrics {
                Text("手动浏览歌词")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.52))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 2)
            }
        }
    }

    @ViewBuilder private func lyricRow(index: Int, width: CGFloat) -> some View {
        let distance = abs(index - player.currentLineIndex)
        let isCurrent = index == player.currentLineIndex
        let line = player.lyrics[index]
        let simple = reduceMotion || isLowPower || theme.lyricAnimationStyle == .minimal
        if isCurrent {
            AnimatedLyricLine(line: line,
                              player: player,
                              style: simple ? .minimal : theme.lyricAnimationStyle,
                              theme: theme,
                              strength: theme.animationStrength,
                              reduceMotion: reduceMotion || isLowPower,
                              maxWidth: width - 48)
                .font(theme.lyricFont)
                .foregroundStyle(theme.primary)
                .frame(width: width - 48)
                .clipped()
                .scaleEffect(simple ? 1 : 1.05)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(line.plainText)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(distance == 1 ? 0.55 : 0.3))
                .blur(radius: theme.lyricAnimationStyle == .focus ? CGFloat(min(distance, 3) * 2) * CGFloat(theme.animationStrength) : 0)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: width - 48)
        }
    }

    private var controls: some View {
        VStack(spacing: 13) {
            HStack(spacing: 0) {
                Button { player.cycleMode() } label: {
                    Image(systemName: modeIcon)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(theme.primary)
                        .frame(width: 45, height: 42)
                }
                .buttonStyle(PressScaleStyle())
                Spacer()
                Button { player.previous() } label: {
                    Image(systemName: "backward.end.fill").font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                }
                .buttonStyle(PressScaleStyle())
                Spacer()
                Button { player.togglePlayback() } label: {
                    ZStack {
                        Circle().fill(theme.primary).frame(width: 64, height: 64)
                        if player.isLoading { ProgressView().tint(.white).scaleEffect(1.05) }
                        else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 23, weight: .bold)).foregroundStyle(.white).offset(x: player.isPlaying ? 0 : 2) }
                    }
                    .shadow(color: theme.primary.opacity(0.3), radius: 15, y: 5)
                }
                .buttonStyle(PressScaleStyle())
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                    let rates: [Float] = [0.75, 1, 1.25, 1.5, 2]
                    let current = rates.firstIndex(where: { abs($0 - player.playbackRate) < 0.01 }) ?? 1
                    player.setPlaybackRate(rates[(current + 1) % rates.count])
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                })
                Spacer()
                Button { player.next() } label: {
                    Image(systemName: "forward.end.fill").font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                }
                .buttonStyle(PressScaleStyle())
                Spacer()
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                        Button("\(rate, specifier: "%.2g")×") { player.setPlaybackRate(rate) }
                    }
                } label: {
                    Text("\(player.playbackRate, specifier: "%.2g")×")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 45, height: 42)
                }
            }
            Text(player.mode.title + " · \(player.currentSong?.durationText ?? "--:--")")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.38))
        }
    }

    private var modeIcon: String {
        switch player.mode {
        case .sequence: return "list.number"
        case .shuffle: return "shuffle"
        case .repeatOne: return "repeat.1"
        }
    }

    private func userBrowsedLyrics() {
        browsingLyrics = true
        returnTask?.cancel()
        returnTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await MainActor.run { browsingLyrics = false }
        }
    }

    private func close() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.84)) {
            dragOffset = .zero
            onDismiss()
        }
    }
}

private struct AnimatedLyricLine: View {
    let line: LyricLine
    @ObservedObject var player: PlayerStore
    let style: LyricAnimationStyle
    @ObservedObject var theme: ThemeStore
    let strength: Double
    let reduceMotion: Bool
    var maxWidth: CGFloat = 320

    var body: some View {
        // 单个 Text + AttributedString 逐字上色：长句能正常换行/缩放，
        // 不会像逐字 HStack 那样把整个播放页撑出屏幕。
        Text(attributedLine)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.center)
            .shadow(color: style == .shimmer ? theme.primary.opacity(0.45 * strength) : .clear,
                    radius: style == .shimmer ? 6 * strength : 0)
            .offset(y: waveOffset)
            .frame(width: maxWidth)
            .accessibilityLabel(line.plainText)
    }

    private var waveOffset: CGFloat {
        guard style == .wave, !reduceMotion else { return 0 }
        return CGFloat(sin(player.currentTime * 2 * .pi / max(1, line.end - line.start))) * 3 * strength
    }

    private var attributedLine: AttributedString {
        var result = AttributedString()
        for word in line.words {
            var piece = AttributedString(word.text)
            let spoken = player.currentTime >= word.start
            piece.foregroundColor = spoken ? theme.primary : Color.white.opacity(0.78)
            result += piece
        }
        return result
    }
}

private struct PlayerBackdrop: View {
    let song: Song?
    @ObservedObject var theme: ThemeStore
    let isPlaying: Bool
    let reduceMotion: Bool
    @AppStorage("lyrics-island.backgroundPreset") private var preset = 0
    @AppStorage("lyrics-island.backgroundBlur") private var blur = 60.0
    @AppStorage("lyrics-island.backgroundDim") private var dim = 0.5
    @AppStorage("lyrics-island.customBackgroundPath") private var customPath = ""

    private let presets: [[Color]] = [
        [Color(hex: "111827"), Color(hex: "392A50")], [Color(hex: "F48C75"), Color(hex: "734A7C")],
        [Color(hex: "173B3A"), Color(hex: "6AC7A7")], [Color(hex: "5C304B"), Color(hex: "F3A6C3")],
        [Color(hex: "101114"), Color(hex: "535967")], [Color(hex: "102D48"), Color(hex: "45A3BA")],
        [Color(hex: "753D3F"), Color(hex: "F7AE5C")], [Color(hex: "162F43"), Color(hex: "8E6BC1")]
    ]

    var body: some View {
        ZStack {
            theme.background
            switch theme.backgroundMode {
            case .coverBlur:
                coverBackground
            case .dynamicGradient:
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion || !isPlaying)) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate / 8
                    AngularGradient(colors: [theme.primary.opacity(0.55), theme.secondary.opacity(0.28), Color(hex: "12111A"), theme.primary.opacity(0.4)],
                                    center: .init(x: 0.45 + 0.08 * sin(phase), y: 0.42 + 0.08 * cos(phase)),
                                    startAngle: .degrees(phase * 45),
                                    endAngle: .degrees(360 + phase * 45))
                        .blur(radius: 45)
                }
            case .customImage:
                if let image = UIImage(contentsOfFile: customPath) {
                    Image(uiImage: image).resizable().scaledToFill().blur(radius: CGFloat(blur))
                    Color.black.opacity(dim)
                } else { coverBackground }
            case .presetGradient:
                LinearGradient(colors: presets[min(max(preset, 0), presets.count - 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            LinearGradient(colors: [.black.opacity(0.12), .black.opacity(0.28), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
        }
        .clipped()
    }

    private var coverBackground: some View {
        Group {
            if let url = song?.coverURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill().blur(radius: 60) }
                    else { theme.background }
                }
            } else { theme.background }
        }
        .overlay(Color.black.opacity(0.45))
    }
}

private struct CoverFallback: View {
    let color: Color
    var body: some View {
        ZStack {
            LinearGradient(colors: [color.opacity(0.75), Color(hex: "15131C")], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "waveform").font(.system(size: 44, weight: .ultraLight)).foregroundStyle(.white.opacity(0.78))
        }
    }
}

private struct PlaybackScrubber: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let seek: (TimeInterval) -> Void
    @EnvironmentObject private var theme: ThemeStore
    @State private var scrubTime: TimeInterval?
    @State private var dragging = false

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geometry in
                let value = max(0, min(1, (scrubTime ?? currentTime) / max(1, duration)))
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22)).frame(height: dragging ? 6 : 3)
                    Capsule().fill(theme.primary).frame(width: max(2, geometry.size.width * value), height: dragging ? 6 : 3)
                    Circle().fill(.white).frame(width: dragging ? 12 : 7, height: dragging ? 12 : 7)
                        .offset(x: max(0, min(geometry.size.width - 6, geometry.size.width * value - 3)))
                    if dragging {
                        Text(timeText(scrubTime ?? currentTime))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .offset(x: max(0, min(geometry.size.width - 44, geometry.size.width * value - 22)), y: -25)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { event in
                        dragging = true
                        scrubTime = max(0, min(duration, duration * event.location.x / max(1, geometry.size.width)))
                    }
                    .onEnded { event in
                        let target = max(0, min(duration, duration * event.location.x / max(1, geometry.size.width)))
                        seek(target)
                        dragging = false
                        scrubTime = nil
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    })
            }
            .frame(height: 16)
            HStack {
                Text(timeText(scrubTime ?? currentTime))
                Spacer()
                Text(timeText(duration))
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.52))
        }
    }

    private func timeText(_ value: TimeInterval) -> String {
        guard value.isFinite else { return "0:00" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }
}

private struct PressScaleStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.65), value: configuration.isPressed)
    }
}


