import ActivityKit
import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

@MainActor
final class PlayerStore: ObservableObject {
    @Published private(set) var queue: [Song] = SampleData.songs
    @Published private(set) var currentSong: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var currentLineIndex = -1
    @Published private(set) var currentWordIndex = -1
    @Published var mode: PlaybackMode = .sequence
    @Published var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published var audioQuality: AudioQuality {
        didSet { preferences.set(audioQuality.rawValue, forKey: "lyrics-island.audio-quality") }
    }
    @Published private(set) var currentQualityInfo: SongURLInfo?
    @Published var soundEffect: SoundEffectPreset {
        didSet {
            preferences.set(soundEffect.rawValue, forKey: "lyrics-island.sound-effect")
            eqProcessor.setGains(soundEffect.eqGains)
        }
    }
    @Published var islandStyle: IslandLyricStyle {
        didSet { preferences.set(islandStyle.rawValue, forKey: "lyrics-island.island-style"); updateActivity(force: true) }
    }
    @Published var islandColor: IslandColorTheme {
        didSet { preferences.set(islandColor.rawValue, forKey: "lyrics-island.island-color"); updateActivity(force: true) }
    }
    /// 开启时不发布系统 Now Playing 信息，让灵动岛在播放时也显示歌词 Live Activity，
    /// 而不是被系统播放岛（封面+波形）占住。代价是锁屏系统媒体卡片不显示。
    @Published var islandLyricsPriority: Bool {
        didSet {
            preferences.set(islandLyricsPriority, forKey: "lyrics-island.island-lyrics-priority")
            updateNowPlayingInfo()
            if isPlaying { startActivityIfNeeded(); updateActivity(force: true) }
        }
    }
    @Published var wifiOnlyHighQuality: Bool {
        didSet { preferences.set(wifiOnlyHighQuality, forKey: "lyrics-island.wifi-only-high-quality") }
    }
    @Published var liveActivityEnabled: Bool {
        didSet {
            preferences.set(liveActivityEnabled, forKey: "lyrics-island.live-activity-enabled")
            if !liveActivityEnabled { endActivity() }
            else if isPlaying { startActivityIfNeeded(); updateActivity(force: true) }
        }
    }
    @Published var liveWordHighlightEnabled: Bool {
        didSet { preferences.set(liveWordHighlightEnabled, forKey: "lyrics-island.live-word-highlight-enabled") }
    }
    @Published var liveNextLineEnabled: Bool {
        didSet { preferences.set(liveNextLineEnabled, forKey: "lyrics-island.live-next-line-enabled"); updateActivity(force: true) }
    }
    @Published var liveAccentFollowsCover: Bool {
        didSet { preferences.set(liveAccentFollowsCover, forKey: "lyrics-island.live-accent-follows-cover"); updateActivity(force: true) }
    }
    @Published private(set) var cachedSongCount = 0
    @Published private(set) var cacheSizeText = "0 MB"
    @Published var playbackRate: Float = 1
    @Published var sleepTimerMinutes: Int = 0
    private var sleepTimerTask: Task<Void, Never>?

    func setSleepTimer(minutes: Int) {
        sleepTimerMinutes = minutes
        sleepTimerTask?.cancel()
        guard minutes > 0 else { return }
        sleepTimerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.isPlaying == true { self?.togglePlayback() }
                self?.sleepTimerMinutes = 0
            }
        }
    }

    let player = AVPlayer()
    private let api: NeteaseAPIClient
    private let themeStore: ThemeStore?
    private let preferences = UserDefaults(suiteName: SharedFontRegistrar.appGroupID) ?? .standard
    private var periodicObserver: Any?
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailureObserver: NSObjectProtocol?
    private var remoteCommandTargets: [Any] = []
    private var preloaded: [Int64: PreloadedTrack] = [:]
    private var retryCountForSong: [Int64: Int] = [:]
    private var currentActivity: Activity<LyricsIslandAttributes>?
    private var lastActivityLineIndex = Int.min
    private var lastActivityUpdateAt: Date = .distantPast
    private var nowPlayingArtworkTask: Task<Void, Never>?
    private let eqProcessor = AudioEQProcessor()
    private var progressUpdateTask: Task<Void, Never>?

    private struct PreloadedTrack {
        let url: URL
        let lyrics: [LyricLine]
        var qualityInfo: SongURLInfo?
    }

    init(api: NeteaseAPIClient = .shared, themeStore: ThemeStore? = nil) {
        self.api = api
        self.themeStore = themeStore
        if let savedQuality = preferences.string(forKey: "lyrics-island.audio-quality"),
           let parsed = AudioQuality(rawValue: savedQuality) {
            audioQuality = parsed
        } else {
            audioQuality = AudioQuality.fromLegacyBitrate(preferences.object(forKey: "lyrics-island.quality") as? Int ?? 320000)
        }
        soundEffect = SoundEffectPreset(rawValue: preferences.string(forKey: "lyrics-island.sound-effect") ?? "") ?? .original
        islandStyle = IslandLyricStyle(rawValue: preferences.string(forKey: "lyrics-island.island-style") ?? "") ?? .karaoke
        islandColor = IslandColorTheme(rawValue: preferences.string(forKey: "lyrics-island.island-color") ?? "") ?? .followTheme
        islandLyricsPriority = preferences.object(forKey: "lyrics-island.island-lyrics-priority") as? Bool ?? true
        wifiOnlyHighQuality = preferences.object(forKey: "lyrics-island.wifi-only-high-quality") as? Bool ?? true
        liveActivityEnabled = preferences.object(forKey: "lyrics-island.live-activity-enabled") as? Bool ?? true
        liveWordHighlightEnabled = preferences.object(forKey: "lyrics-island.live-word-highlight-enabled") as? Bool ?? true
        liveNextLineEnabled = preferences.object(forKey: "lyrics-island.live-next-line-enabled") as? Bool ?? true
        liveAccentFollowsCover = preferences.object(forKey: "lyrics-island.live-accent-follows-cover") as? Bool ?? true
        eqProcessor.setGains(soundEffect.eqGains)
        configureAudioSession()
        installPeriodicObserver()
        installRemoteCommands()
        installNotifications()
        updateNowPlayingInfo()
        Task { await refreshCacheSummary() }
    }

    deinit {
        if let periodicObserver { player.removeTimeObserver(periodicObserver) }
        if let itemEndObserver { NotificationCenter.default.removeObserver(itemEndObserver) }
        if let itemFailureObserver { NotificationCenter.default.removeObserver(itemFailureObserver) }
        nowPlayingArtworkTask?.cancel()
        progressUpdateTask?.cancel()
    }

    func setQueue(_ songs: [Song], startingAt index: Int = 0, autoplay: Bool = true) {
        guard !songs.isEmpty else {
            queue = []
            currentSong = nil
            lyrics = []
            player.pause()
            isPlaying = false
            return
        }
        queue = songs
        let safeIndex = min(max(0, index), songs.count - 1)
        if autoplay {
            play(songs[safeIndex])
        } else {
            currentSong = songs[safeIndex]
            duration = songs[safeIndex].duration
            currentTime = 0
            lyrics = SampleData.lyrics[songs[safeIndex].id] ?? []
            updateNowPlayingInfo()
        }
    }

    func play(_ song: Song) {
        if !queue.contains(where: { $0.id == song.id }) { queue.insert(song, at: 0) }
        Task { await loadAndPlay(song, refreshURL: false) }
    }

    func play(song: Song, queue newQueue: [Song]) {
        queue = newQueue.isEmpty ? [song] : newQueue
        if !queue.contains(where: { $0.id == song.id }) { queue.insert(song, at: 0) }
        Task { await loadAndPlay(song, refreshURL: false) }
    }

    /// 切换音质后立即以新档位重新加载当前歌曲，并保持播放进度。
    func setAudioQuality(_ quality: AudioQuality) {
        guard quality != audioQuality else { return }
        audioQuality = quality
        preloaded.removeAll()
        guard let song = currentSong, player.currentItem != nil else { return }
        let resumeAt = currentTime
        let wasPlaying = isPlaying
        Task { await loadAndPlay(song, refreshURL: true, resumeAt: resumeAt, autoplay: wasPlaying) }
    }

    func setMode(_ newMode: PlaybackMode) {
        mode = newMode
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = min(max(rate, 0.5), 2)
        if isPlaying { player.rate = playbackRate }
    }

    var hasLoadedItem: Bool { player.currentItem != nil }

    func clearCache() {
        Task {
            await AudioCache.shared.clear()
            await refreshCacheSummary()
        }
    }

    private func refreshCacheSummary() async {
        let summary = await AudioCache.shared.summary()
        cachedSongCount = summary.count
        let megabytes = Double(summary.bytes) / 1_048_576
        cacheSizeText = String(format: "%.1f MB", megabytes)
    }

    func togglePlayback() {
        if isPlaying {
            player.pause()
            isPlaying = false
            updateNowPlayingInfo()
            updateActivity(force: true)
        } else if player.currentItem != nil {
            player.play()
            isPlaying = true
            updateNowPlayingInfo()
            startActivityIfNeeded()
            updateActivity(force: true)
        } else if let currentSong {
            play(currentSong)
        }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if mode == .repeatOne, let currentSong {
            seek(to: 0)
            player.play()
            isPlaying = true
            return
        }
        let nextIndex: Int
        if mode == .shuffle {
            let candidates = queue.indices.filter { queue[$0].id != currentSong?.id }
            nextIndex = candidates.randomElement() ?? 0
        } else if let index = queue.firstIndex(where: { $0.id == currentSong?.id }) {
            nextIndex = (index + 1) % queue.count
        } else {
            nextIndex = 0
        }
        Task { await loadAndPlay(queue[nextIndex], refreshURL: false) }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        let index = queue.firstIndex(where: { $0.id == currentSong?.id }) ?? 0
        let previousIndex = (index - 1 + queue.count) % queue.count
        Task { await loadAndPlay(queue[previousIndex], refreshURL: false) }
    }

    func seek(to time: TimeInterval) {
        let target = min(max(time, 0), max(duration, 0))
        currentTime = target
        let cmTime = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.updateLyricPosition(at: target)
                self.updateNowPlayingInfo()
                self.updateActivity(force: true)
            }
        }
    }

    func cycleMode() {
        switch mode {
        case .sequence: mode = .shuffle
        case .shuffle: mode = .repeatOne
        case .repeatOne: mode = .sequence
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func toggleLike() {
        guard let song = currentSong, let index = queue.firstIndex(where: { $0.id == song.id }) else { return }
        let liked = !song.liked
        queue[index].liked = liked
        currentSong?.liked = liked
        Task {
            do {
                try await api.like(id: song.id, liked: liked)
            } catch {
                guard let currentIndex = queue.firstIndex(where: { $0.id == song.id }) else { return }
                queue[currentIndex].liked = !liked
                if currentSong?.id == song.id { currentSong?.liked = !liked }
                errorMessage = "收藏同步失败：\(error.localizedDescription)"
            }
        }
    }

    func setLikedLocally(_ liked: Bool) {
        guard let song = currentSong else { return }
        if let index = queue.firstIndex(where: { $0.id == song.id }) { queue[index].liked = liked }
        currentSong?.liked = liked
    }

    func playOrPause() { togglePlayback() }

    func prepare(_ songs: [Song]) {
        queue = songs
        guard let first = songs.first else { return }
        play(first)
    }

    func lyric(at time: TimeInterval) -> (line: Int, word: Int) {
        guard !lyrics.isEmpty else { return (-1, -1) }
        let line = Self.binarySearchLine(in: lyrics, at: time)
        guard line >= 0 else { return (-1, -1) }
        let word = Self.binarySearchWord(in: lyrics[line].words, at: time)
        return (line, word)
    }

    static func binarySearchLine(in lines: [LyricLine], at time: TimeInterval) -> Int {
        guard !lines.isEmpty else { return -1 }
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        let index = low - 1
        guard index >= 0, time <= lines[index].end else { return -1 }
        return index
    }

    static func binarySearchWord(in words: [LyricWord], at time: TimeInterval) -> Int {
        guard !words.isEmpty else { return -1 }
        var low = 0
        var high = words.count
        while low < high {
            let mid = (low + high) / 2
            if words[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        let index = low - 1
        guard index >= 0, time <= words[index].end else { return -1 }
        return index
    }

    private func loadAndPlay(_ song: Song, refreshURL: Bool, resumeAt: TimeInterval = 0, autoplay: Bool = true) async {
        guard song.playable else {
            errorMessage = "這首歌曲不可播放，已跳过"
            next()
            return
        }
        currentSong = song
        currentTime = resumeAt
        duration = song.duration
        currentLineIndex = -1
        currentWordIndex = -1
        isLoading = true
        errorMessage = nil
        retryCountForSong[song.id] = refreshURL ? 1 : 0
        player.pause()

        do {
            let track: PreloadedTrack
            if !refreshURL, let cached = preloaded.removeValue(forKey: song.id) {
                track = cached
            } else {
                let cachedAudio = refreshURL ? nil : await AudioCache.shared.audioURL(for: song.id, quality: audioQuality)
                let cachedLyrics = await AudioCache.shared.lyricLines(for: song.id)
                let url: URL
                let fetchedLyrics: [LyricLine]
                var fetchedQuality: SongURLInfo?
                if let cachedAudio {
                    url = cachedAudio
                    fetchedQuality = SongURLInfo(url: cachedAudio, level: audioQuality, bitrate: 0, format: cachedAudio.pathExtension)
                    if let cachedLyrics {
                        fetchedLyrics = cachedLyrics
                    } else {
                        fetchedLyrics = song.source == .qq ? ((try? await QQMusicAPI.shared.fetchLyrics(song: song)) ?? []) : ((try? await api.fetchLyrics(id: song.id)) ?? [])
                    }
                } else if song.source == .qq {
                    url = try await QQMusicAPI.shared.fetchSongURL(song: song)
                    fetchedQuality = SongURLInfo(url: url, level: .exhigh, bitrate: 128000, format: "mp3")
                    if let cachedLyrics {
                        fetchedLyrics = cachedLyrics
                    } else {
                        fetchedLyrics = (try? await QQMusicAPI.shared.fetchLyrics(song: song)) ?? []
                    }
                    if !fetchedLyrics.isEmpty { await AudioCache.shared.saveLyrics(fetchedLyrics, for: song.id) }
                } else {
                    let info = try await api.fetchSongURL(id: song.id, level: audioQuality)
                    url = info.url
                    fetchedQuality = info
                    if let cachedLyrics {
                        fetchedLyrics = cachedLyrics
                    } else {
                        fetchedLyrics = (try? await api.fetchLyrics(id: song.id)) ?? []
                    }
                    if !fetchedLyrics.isEmpty { await AudioCache.shared.saveLyrics(fetchedLyrics, for: song.id) }
                    Task { [audioQuality] in await AudioCache.shared.cacheAudio(from: url, for: song.id, quality: audioQuality) }
                }
                track = PreloadedTrack(url: url, lyrics: fetchedLyrics, qualityInfo: fetchedQuality)
            }
            guard currentSong?.id == song.id else { return }
            lyrics = track.lyrics.isEmpty ? (SampleData.lyrics[song.id] ?? []) : track.lyrics
            currentQualityInfo = track.qualityInfo
            let item = AVPlayerItem(url: track.url)
            item.preferredForwardBufferDuration = 8
            await attachEQ(to: item)
            guard currentSong?.id == song.id else { return }
            player.replaceCurrentItem(with: item)
            if resumeAt > 0 {
                await player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600),
                                  toleranceBefore: .zero, toleranceAfter: .zero)
            }
            if autoplay {
                player.play()
                if playbackRate != 1 { player.rate = playbackRate }
            }
            isPlaying = autoplay
            isLoading = false
            duration = item.asset.duration.seconds.isFinite && item.asset.duration.seconds > 0 ? item.asset.duration.seconds : song.duration
            updateLyricPosition(at: resumeAt)
            updateNowPlayingInfo()
            let coverFileName = await saveCoverToAppGroup(song)
            guard currentSong?.id == song.id else { return }
            startActivityIfNeeded(coverFileName: coverFileName)
            updateActivity(force: true)
            preloadNext(after: song)
        } catch {
            guard currentSong?.id == song.id else { return }
            isLoading = false
            isPlaying = false
            errorMessage = "无法取得播放地址：\(error.localizedDescription)"
            updateNowPlayingInfo()
            endActivity()
        }
    }

    private func preloadNext(after song: Song) {
        guard queue.count > 1 else { return }
        let nextSong: Song?
        if mode == .shuffle {
            nextSong = queue.filter { $0.id != song.id }.randomElement()
        } else if let index = queue.firstIndex(where: { $0.id == song.id }) {
            nextSong = queue[(index + 1) % queue.count]
        } else {
            nextSong = queue.first
        }
        guard let nextSong, nextSong.source == .netease, preloaded[nextSong.id] == nil else { return }
        Task {
            do {
                async let info = api.fetchSongURL(id: nextSong.id, level: audioQuality)
                async let lyricLines = api.fetchLyrics(id: nextSong.id)
                let value = try await info
                let words = (try? await lyricLines) ?? []
                preloaded[nextSong.id] = PreloadedTrack(url: value.url, lyrics: words, qualityInfo: value)
            } catch {
                // A failed prefetch does not interrupt the current item. The URL is fetched when needed.
            }
        }
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.allowAirPlay])
            try session.setActive(true)
        } catch {
            errorMessage = "音频会话初始化失败：\(error.localizedDescription)"
        }
    }

    private func installPeriodicObserver() {
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        periodicObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let seconds = time.seconds
                guard seconds.isFinite else { return }
                self.currentTime = seconds
                self.updateLyricPosition(at: seconds)
                self.updateNowPlayingProgress()
                self.updateActivity(force: false)
            }
        }
    }

    private func installRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        let playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
            return .success
        }
        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.player.pause()
                self.isPlaying = false
                self.updateNowPlayingInfo()
                self.updateActivity(force: true)
            }
            return .success
        }
        let nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        let previousTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        let seekTarget = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
        remoteCommandTargets = [playTarget, pauseTarget, nextTarget, previousTarget, seekTarget]
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
    }

    private func installNotifications() {
        itemEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      let item = notification.object as? AVPlayerItem,
                      item === self.player.currentItem else { return }
                if self.mode == .repeatOne { self.seek(to: 0); self.player.play(); self.isPlaying = true }
                else { self.next() }
            }
        }
        itemFailureObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      let item = notification.object as? AVPlayerItem,
                      item === self.player.currentItem,
                      let song = self.currentSong else { return }
                let attempts = self.retryCountForSong[song.id, default: 0]
                if attempts < 1 {
                    self.retryCountForSong[song.id] = attempts + 1
                    await self.loadAndPlay(song, refreshURL: true)
                } else {
                    self.isPlaying = false
                    self.errorMessage = "播放地址失效，刷新后仍无法播放"
                    self.next()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] notification in
            Task { @MainActor in
                guard let self,
                      let info = notification.userInfo,
                      let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                if type == .began { self.player.pause(); self.isPlaying = false }
                else if let options = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                        AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) {
                    self.player.play(); self.isPlaying = true
                }
                self.updateNowPlayingInfo()
                self.updateActivity(force: true)
            }
        }
    }

    private func updateLyricPosition(at time: TimeInterval) {
        let result = lyric(at: time)
        currentLineIndex = result.line
        currentWordIndex = result.word
    }

    private func updateNowPlayingInfo() {
        // 歌词优先时不发布 Now Playing，避免系统播放岛盖住歌词 Live Activity。
        if islandLyricsPriority && liveActivityEnabled {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
        info[MPNowPlayingInfoPropertyExternalContentIdentifier] = "lyrics-island-\(song.id)"
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        nowPlayingArtworkTask?.cancel()
        nowPlayingArtworkTask = Task {
            guard let (data, _) = try? await URLSession.shared.data(from: song.coverURL),
                  !Task.isCancelled,
                  let image = UIImage(data: data),
                  currentSong?.id == song.id else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    private func updateNowPlayingProgress() {
        if islandLyricsPriority && liveActivityEnabled { return }
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func startActivityIfNeeded(coverFileName: String? = nil) {
        guard liveActivityEnabled, ActivityAuthorizationInfo().areActivitiesEnabled, let song = currentSong else { return }
        if let current = Activity<LyricsIslandAttributes>.activities.first(where: { $0.attributes.songTitle == song.title && $0.attributes.artist == song.artist }) {
            // 旧版本留下的 Activity 可能没有封面文件/还是 http 封面地址，
            // 拿到新封面后结束旧的、重新创建，岛上才能显示封面。
            let needsCoverRefresh = !(coverFileName ?? "").isEmpty && current.attributes.coverFileName.isEmpty
            if !needsCoverRefresh {
                currentActivity = current
                return
            }
            Task { await current.end(dismissalPolicy: .immediate) }
        }
        if currentActivity != nil { endActivity() }
        let attributes = LyricsIslandAttributes(songTitle: song.title,
                                                artist: song.artist,
                                                coverURL: song.coverURL.absoluteString.replacingOccurrences(of: "param=600y600", with: "param=200y200"),
                                                coverFileName: coverFileName ?? Self.existingCoverFileName(for: song),
                                                duration: duration)
        let state = activityState()
        do {
            currentActivity = try Activity.request(attributes: attributes, contentState: state, pushType: nil)
            lastActivityLineIndex = currentLineIndex
            lastActivityUpdateAt = .now
        } catch {
            errorMessage = "无法启动 Live Activity：\(error.localizedDescription)"
        }
    }

    private func activityState() -> LyricsIslandAttributes.ContentState {
        let current = lyrics.indices.contains(currentLineIndex) ? lyrics[currentLineIndex] : nil
        let nextIndex = currentLineIndex >= 0 ? currentLineIndex + 1 : lyrics.firstIndex(where: { $0.start > currentTime })
        let next = nextIndex.flatMap { lyrics.indices.contains($0) ? lyrics[$0] : nil }
        let interlude = current == nil && next != nil
        let untilNext = next.map { max(0, Int(ceil($0.start - currentTime))) } ?? 0
        return LyricsIslandAttributes.ContentState(currentLineIndex: currentLineIndex,
                                                   lyricLine: current?.plainText ?? "纯音乐",
                                                   nextLine: liveNextLineEnabled ? (next?.plainText ?? "") : "",
                                                   progress: duration > 0 ? min(1, currentTime / duration) : 0,
                                                   playbackPosition: currentTime,
                                                   anchorDate: .now,
                                                   currentWords: liveWordHighlightEnabled ? (current?.words ?? []) : [],
                                                   isPlaying: isPlaying,
                                                   isInterlude: interlude,
                                                   secondsUntilNextLine: untilNext,
                                                   lyricFontName: themeStore?.lyricFontName,
                                                   accentHex: islandAccentHex,
                                                   secondaryHex: islandSecondaryHex,
                                                   islandStyle: islandStyle.rawValue)
    }

    private func updateActivity(force: Bool) {
        guard let activity = currentActivity else { return }
        let lineChanged = currentLineIndex != lastActivityLineIndex
        let timePassed = Date().timeIntervalSince(lastActivityUpdateAt) >= 12
        guard force || lineChanged || timePassed else { return }
        let state = activityState()
        Task {
            await activity.update(using: state)
            lastActivityLineIndex = currentLineIndex
            lastActivityUpdateAt = .now
        }
    }

    private var islandAccentHex: String {
        if let pair = islandColor.hexPair { return pair.0 }
        return liveAccentFollowsCover
            ? (themeStore?.customPrimaryHex ?? themeStore?.preset.primaryHex ?? "E94560")
            : "E94560"
    }

    private var islandSecondaryHex: String {
        if let pair = islandColor.hexPair { return pair.1 }
        return themeStore?.preset.secondaryHex ?? "FF9A9E"
    }

    private func attachEQ(to item: AVPlayerItem) async {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first,
              let tap = eqProcessor.makeTap() else { return }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        item.audioMix = mix
    }

    private static func coverFileName(for song: Song) -> String { "cover-\(song.id).jpg" }

    private static func existingCoverFileName(for song: Song) -> String {
        guard let container = AppGroup.containerURL else { return "" }
        let name = coverFileName(for: song)
        return FileManager.default.fileExists(atPath: container.appendingPathComponent(name).path) ? name : ""
    }

    /// 把封面下载到 App Group，灵动岛扩展直接读本地图，播放时也能稳定显示封面。
    private func saveCoverToAppGroup(_ song: Song) async -> String {
        let existing = Self.existingCoverFileName(for: song)
        if !existing.isEmpty { return existing }
        guard let container = AppGroup.containerURL,
              let (data, _) = try? await URLSession.shared.data(from: song.coverURL),
              let image = UIImage(data: data) else { return "" }
        let target = CGSize(width: 240, height: 240)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.82) else { return "" }
        let name = Self.coverFileName(for: song)
        do {
            try jpeg.write(to: container.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return ""
        }
    }

    private func endActivity() {
        guard let activity = currentActivity else { return }
        currentActivity = nil
        Task { await activity.end(dismissalPolicy: .immediate) }
    }
}
