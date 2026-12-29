import SwiftUI

@main
struct LyricsIslandApp: App {
    @StateObject private var themeStore: ThemeStore
    @StateObject private var fontStore: FontStore
    @StateObject private var accountStore: AccountStore
    @StateObject private var playerStore: PlayerStore

    init() {
        let theme = ThemeStore()
        _themeStore = StateObject(wrappedValue: theme)
        _fontStore = StateObject(wrappedValue: FontStore(themeStore: theme))
        _accountStore = StateObject(wrappedValue: AccountStore())
        _playerStore = StateObject(wrappedValue: PlayerStore(themeStore: theme))
    }

    var body: some Scene {
        WindowGroup {
            LyricsIslandRootView()
                .environmentObject(themeStore)
                .environmentObject(fontStore)
                .environmentObject(accountStore)
                .environmentObject(playerStore)
                .preferredColorScheme(themeStore.appearanceMode == .dark ? .dark : (themeStore.appearanceMode == .light ? .light : nil))
                .tint(themeStore.primary)
                .environment(\.font, themeStore.interfaceFont)
        }
    }
}

enum MainTab: Hashable {
    case collections
    case daily
    case social
    case settings
}

struct LyricsIslandRootView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var fonts: FontStore
    @EnvironmentObject private var player: PlayerStore
    @State private var selectedTab: MainTab = .collections
    @State private var showingPlayer = false

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                Group {
                    switch selectedTab {
                    case .collections: CollectionsNavigationView(onOpenPlayer: { showingPlayer = true })
                    case .daily: DailyView(onOpenPlayer: { showingPlayer = true })
                    case .social: SocialView(onOpenPlayer: { showingPlayer = true })
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if player.currentSong != nil {
                    MiniPlayerBar(onOpen: { showingPlayer = true })
                        .padding(.horizontal, 12)
                        .padding(.top, 7)
                        .padding(.bottom, 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                MainTabBar(selection: $selectedTab)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.84), value: player.currentSong?.id)
        .fullScreenCover(isPresented: $showingPlayer) {
            if player.currentSong != nil {
                PlayerScreen(onDismiss: { showingPlayer = false })
                    .environmentObject(theme)
                    .environmentObject(player)
            }
        }
        .onOpenURL { url in
            if ["ttf", "otf"].contains(url.pathExtension.lowercased()) {
                fonts.importFont(from: url)
                return
            }
            guard url.scheme == "lyricsisland" else { return }
            switch url.pathComponents.last {
            case "previous": player.previous()
            case "toggle": player.togglePlayback()
            case "next": player.next()
            default: showingPlayer = player.currentSong != nil
            }
        }
    }
}

struct MainTabBar: View {
    @Binding var selection: MainTab
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        HStack(spacing: 0) {
            tab(.collections, icon: "square.stack.3d.up", title: "歌单")
            tab(.daily, icon: "sparkles", title: "每日推荐")
            tab(.social, icon: "person.2.wave.2", title: "社交")
            tab(.settings, icon: "slider.horizontal.3", title: "设置")
        }
        .padding(.top, 8)
        .padding(.bottom, 3)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5) }
    }

    private func tab(_ tab: MainTab, icon: String, title: String) -> some View {
        let active = selection == tab
        return Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.84)) { selection = tab }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: active ? .semibold : .regular))
                Text(title).font(.system(size: 10, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? theme.primary : .secondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

struct CollectionsNavigationView: View {
    let onOpenPlayer: () -> Void
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var player: PlayerStore
    @State private var searchText = ""
    @State private var showLogin = false
    @State private var path: [Playlist] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    profileHeader
                    SearchField(text: $searchText, isSearching: account.isSearching)
                    if !searchText.isEmpty {
                        searchResults
                    } else {
                        dailyFeature
                        playlistSection
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .refreshable { await account.refresh() }
            .background(theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Playlist.self) { playlist in
                PlaylistDetailView(playlist: playlist, onOpenPlayer: onOpenPlayer)
            }
            .sheet(isPresented: $showLogin) { QRLoginView() }
        }
        .onChange(of: searchText) { query in account.search(query) }
    }

    /// 网易云风格的个性化主页头：背景图 + 头像 + 昵称签名 + 数据 + 快捷入口，无广告。
    private var profileHeader: some View {
        ZStack(alignment: .bottomLeading) {
            // 背景：优先用户主页背景图，其次每日推荐封面
            AsyncImage(url: account.user?.backgroundURL ?? account.dailySongs.first?.coverURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [theme.primary.opacity(0.75), theme.secondary.opacity(0.45), Color(hex: "17151C")],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(height: 252)
            .frame(maxWidth: .infinity)
            .clipped()
            LinearGradient(colors: [.black.opacity(0.08), .black.opacity(0.55), theme.background.opacity(0.96)],
                           startPoint: .top, endPoint: .bottom)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 12) {
                    Button { showLogin = true } label: {
                        ZStack {
                            Circle().fill(LinearGradient(colors: [theme.primary, theme.secondary],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                            if let avatarURL = account.user?.avatarURL {
                                AsyncImage(url: avatarURL) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                }
                                .clipShape(Circle())
                            } else {
                                Text(account.displayName.prefix(1))
                                    .font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 68, height: 68)
                        .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 2))
                        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(account.isLoggedIn ? "账号" : "登录网易云音乐")

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(account.displayName)
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if let user = account.user, user.vipType > 0 {
                                Text("SVIP")
                                    .font(.system(size: 9, weight: .black, design: .rounded))
                                    .foregroundStyle(Color(hex: "3A2A12"))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(LinearGradient(colors: [Color(hex: "F6D48A"), Color(hex: "D9A94A")],
                                                               startPoint: .leading, endPoint: .trailing),
                                                in: Capsule())
                            }
                        }
                        Text(account.user?.signature.isEmpty == false ? account.user!.signature
                             : (account.isLoggedIn ? "永远不能忘" : "登录后同步你的音乐"))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                if let user = account.user {
                    HStack(spacing: 16) {
                        profileStat(value: "\(user.follows)", label: "关注")
                        profileStat(value: "\(user.followeds)", label: "粉丝")
                        profileStat(value: "Lv.\(user.level)", label: "等级")
                        profileStat(value: "\(user.listenSongs)", label: "累计听歌")
                        Spacer(minLength: 0)
                    }
                }

                HStack(spacing: 9) {
                    shortcutCard(icon: "calendar", title: "每日推荐") {
                        if let daily = account.playlists.first(where: { $0.id == -1 }) { path.append(daily) }
                    }
                    shortcutCard(icon: "heart.fill", title: "我喜欢的") {
                        if let favorites = account.playlists.first(where: { $0.name == "我喜欢的音乐" }) { path.append(favorites) }
                    }
                    shortcutCard(icon: "music.note.list", title: "我的歌单") {
                        if let first = account.playlists.first(where: { $0.id != -1 }) { path.append(first) }
                    }
                    shortcutCard(icon: account.isLoggedIn ? "arrow.clockwise" : "qrcode",
                                 title: account.isLoggedIn ? "同步" : "扫码登录") {
                        if account.isLoggedIn { Task { await account.refresh() } } else { showLogin = true }
                    }
                }
            }
            .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 18, y: 9)
    }

    private func profileStat(value: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(value).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text(label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.72))
        }
    }

    private func shortcutCard(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private var dailyFeature: some View {
        Button {
            if let daily = account.playlists.first(where: { $0.id == -1 }) ?? SampleData.playlists.first(where: { $0.name == "每日推荐" }) {
                path.append(daily)
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: account.dailySongs.first?.coverURL ?? SampleData.coverB) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Rectangle().fill(Color(hex: "332B41")) }
                }
                .frame(height: 178)
                .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text(Date.now.formatted(.dateTime.month(.abbreviated).day()))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    Text("每日推荐").font(.system(size: 25, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("为今天挑选的 \(max(account.dailySongs.count, 30)) 首歌")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                }
                .padding(17)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.09), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的歌单").font(.system(size: 21, weight: .bold, design: .rounded))
                Spacer()
                Text("\(account.playlists.filter { $0.name != "每日推荐" }.count) 个收藏")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 5) {
                ForEach(account.playlists.filter { $0.name != "每日推荐" }) { playlist in
                    NavigationLink(value: playlist) {
                        PlaylistRow(playlist: playlist)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("搜索结果").font(.system(size: 20, weight: .bold, design: .rounded))
                Spacer()
                if account.isSearching { ProgressView().tint(theme.primary) }
            }
            if account.searchResults.isEmpty && !account.isSearching {
                Text(account.isLoggedIn ? "没有找到相关歌曲" : "登录网易云音乐后搜索你的曲库")
                    .font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 12)
            }
            ForEach(account.searchResults) { song in
                SongRow(song: song, index: nil) {
                    player.play(song: song, queue: account.searchResults)
                    onOpenPlayer()
                } onLike: { account.setLiked(song, liked: !song.liked) }
            }
            if !account.qqSearchResults.isEmpty {
                Text("QQ音乐").font(.system(size: 15, weight: .bold, design: .rounded)).padding(.top, 8)
                ForEach(account.qqSearchResults) { song in
                    SongRow(song: song, index: nil) {
                        player.play(song: song, queue: account.qqSearchResults)
                        onOpenPlayer()
                    } onLike: {}
                }
            }
        }
    }
}

struct PlaylistRow: View {
    let playlist: Playlist
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: playlist.coverURL, size: 52, radius: 11)
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text("\(playlist.trackCount) 首 · \(playlist.subtitle.isEmpty ? "私人收藏" : playlist.subtitle)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 5)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .frame(minHeight: 66)
        .contentShape(Rectangle())
    }
}

struct SearchField: View {
    @Binding var text: String
    let isSearching: Bool
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            TextField("搜索歌曲或歌手", text: $text).focused($focused).submitLabel(.search).font(.system(size: 14))
            if isSearching { ProgressView().controlSize(.small) }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).frame(height: 44)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.06), lineWidth: 1))
    }
}

struct CoverImage: View {
    let url: URL
    var size: CGFloat = 44
    var radius: CGFloat = 10

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else {
                ZStack {
                    LinearGradient(colors: [Color(hex: "403451"), Color(hex: "1E2638")], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "waveform").font(.system(size: size * 0.34, weight: .light)).foregroundStyle(.white.opacity(0.65))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(0.07), lineWidth: 1))
    }
}
