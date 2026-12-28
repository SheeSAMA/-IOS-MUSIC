import SwiftUI

struct DailyView: View {
    let onOpenPlayer: () -> Void
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var player: PlayerStore
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("今天，听一点新的").font(.system(size: 25, weight: .bold, design: .rounded))
                        Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await account.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    guard let first = account.dailySongs.first else { return }
                    player.play(song: first, queue: account.dailySongs)
                    onOpenPlayer()
                } label: {
                    ZStack(alignment: .bottomLeading) {
                        CoverImage(url: account.dailySongs.first?.coverURL ?? SampleData.coverB, size: 340, radius: 22)
                            .frame(maxWidth: .infinity)
                            .frame(height: 220)
                            .clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 7) {
                            Text("DAILY MIX").font(.system(size: 10, weight: .bold, design: .rounded)).tracking(1.6)
                            Text("每日推荐").font(.system(size: 28, weight: .bold, design: .rounded))
                            Text("\(account.dailySongs.count) 首为你挑选 · 立即播放")
                                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                        }
                        .foregroundStyle(.white).padding(18)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Image(systemName: account.isLoggedIn ? "checkmark.circle.fill" : "info.circle.fill")
                        .foregroundStyle(account.isLoggedIn ? theme.primary : .secondary)
                    Text(account.isLoggedIn ? "推荐内容来自你的网易云音乐账号" : "当前展示体验曲目，登录账号后同步每日推荐")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13).padding(.vertical, 11)
                .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("为你挑选").font(.system(size: 20, weight: .bold, design: .rounded))
                        Spacer()
                        Button {
                            guard let first = account.dailySongs.first else { return }
                            player.play(song: first, queue: account.dailySongs)
                            onOpenPlayer()
                        } label: {
                            Label("播放全部", systemImage: "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.primary)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(Array(account.dailySongs.enumerated()), id: \.element.id) { index, song in
                        SongRow(song: song, index: index + 1) {
                            player.play(song: song, queue: account.dailySongs)
                            onOpenPlayer()
                        } onLike: { account.setLiked(song, liked: !song.liked) }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 24)
        }
        .refreshable { await account.refresh() }
        .background(theme.background)
    }
}

struct PlaylistDetailView: View {
    let playlist: Playlist
    let onOpenPlayer: () -> Void
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var player: PlayerStore
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    @State private var detail: Playlist

    init(playlist: Playlist, onOpenPlayer: @escaping () -> Void) {
        self.playlist = playlist
        self.onOpenPlayer = onOpenPlayer
        _detail = State(initialValue: playlist)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                header
                HStack {
                    Text("歌曲").font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("\(detail.songs.count)").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button { player.setMode(.sequence) } label: { Label("顺序播放", systemImage: "list.number") }
                        Button { player.setMode(.shuffle) } label: { Label("随机播放", systemImage: "shuffle") }
                        Button { player.setMode(.repeatOne) } label: { Label("单曲循环", systemImage: "repeat.1") }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold))
                            .frame(width: 36, height: 36).background(.white.opacity(0.06), in: Circle())
                    }
                }
                LazyVStack(spacing: 3) {
                    ForEach(Array(detail.songs.enumerated()), id: \.element.id) { index, song in
                        SongRow(song: song, index: index + 1,
                                isCurrent: player.currentSong?.id == song.id,
                                action: {
                            player.play(song: song, queue: detail.songs)
                            onOpenPlayer()
                        }, onLike: { account.setLiked(song, liked: !song.liked) })
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
        }
        .background(theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain).padding(.leading, 17).padding(.top, 8)
        }
        .task {
            if detail.songs.isEmpty { detail = await account.loadPlaylist(playlist) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 15) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: detail.coverURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { LinearGradient(colors: [theme.primary.opacity(0.7), theme.secondary.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                }
                .frame(height: 285).frame(maxWidth: .infinity).clipped()
                LinearGradient(colors: [.clear, theme.background.opacity(0.9)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 7) {
                    Text(detail.name).font(.system(size: 25, weight: .bold, design: .rounded)).lineLimit(2)
                    Text("\(detail.trackCount) 首歌曲").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 9)

            HStack(spacing: 10) {
                Button {
                    guard let first = detail.songs.first else { return }
                    player.play(song: first, queue: detail.songs)
                    onOpenPlayer()
                } label: {
                    Label("播放全部", systemImage: "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 43)
                        .background(theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    player.setMode(.shuffle)
                    guard let first = detail.songs.randomElement() else { return }
                    player.play(song: first, queue: detail.songs)
                    onOpenPlayer()
                } label: {
                    Image(systemName: "shuffle").font(.system(size: 15, weight: .medium))
                        .frame(width: 43, height: 43).background(.white.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                Spacer()
                if account.isLoadingPlaylistID == detail.id { ProgressView().tint(theme.primary) }
            }
        }
    }
}

struct SongRow: View {
    let song: Song
    let index: Int?
    var isCurrent: Bool = false
    let action: () -> Void
    let onLike: () -> Void
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        HStack(spacing: 11) {
            if let index {
                Text(String(format: "%02d", index))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(isCurrent ? theme.primary : Color.secondary)
                    .frame(width: 25, alignment: .center)
            }
            CoverImage(url: song.coverURL, size: 43, radius: 9)
            Button(action: action) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title).font(.system(size: 14, weight: isCurrent ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? theme.primary : .primary).lineLimit(1)
                    Text(song.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isCurrent {
                WaveformMark(color: theme.primary, isPlaying: true)
            } else {
                Button(action: onLike) {
                    Image(systemName: song.liked ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(song.liked ? theme.primary : .secondary.opacity(0.7))
                        .frame(width: 34, height: 40)
                }
                .buttonStyle(.plain)
            }
            Text(song.durationText).font(.system(size: 10, design: .rounded)).foregroundStyle(.tertiary)
                .frame(width: 31, alignment: .trailing)
        }
        .frame(minHeight: 58)
        .opacity(song.playable ? 1 : 0.42)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.035)).frame(height: 0.5) }
    }
}

struct WaveformMark: View {
    let color: Color
    let isPlaying: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                Capsule().fill(isPlaying ? color : .gray)
                    .frame(width: 2.5, height: isPlaying ? ((phase ? 7 : 13) + CGFloat(index % 2) * 2) : 4)
                    .animation(isPlaying ? .easeInOut(duration: 0.35).repeatForever().delay(Double(index) * 0.09) : .default, value: phase)
            }
        }
        .frame(width: 18, height: 20)
        .onAppear { phase = true }
        .accessibilityLabel(isPlaying ? "正在播放" : "已暂停")
    }
}

struct MiniPlayerBar: View {
    let onOpen: () -> Void
    @EnvironmentObject private var player: PlayerStore
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        guard let song = player.currentSong else { return AnyView(EmptyView()) }
        let line = player.currentLineIndex >= 0 && player.currentLineIndex < player.lyrics.count ? player.lyrics[player.currentLineIndex].plainText : "正在播放 · 歌词岛"
        return AnyView(
            HStack(spacing: 10) {
                Button(action: onOpen) {
                    HStack(spacing: 10) {
                        CoverImage(url: song.coverURL, size: 39, radius: 9)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(song.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(line).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { player.togglePlayback() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 38)
                }.buttonStyle(.plain).accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                Button { player.next() } label: {
                    Image(systemName: "forward.end.fill").font(.system(size: 14, weight: .medium)).frame(width: 30, height: 38)
                }.buttonStyle(.plain).accessibilityLabel("下一首")
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.08), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .onTapGesture(perform: onOpen)
        )
    }
}
