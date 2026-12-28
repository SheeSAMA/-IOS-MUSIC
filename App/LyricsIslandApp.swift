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

    private var profileHeader: some View {
        HStack(spacing: 12) {
            Button { showLogin = true } label: {
                ZStack {
                    Circle().fill(LinearGradient(colors: [theme.primary.opacity(0.8), theme.secondary.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(account.displayName.prefix(1)).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                Text(account.displayName).font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(account.isLoggedIn ? "网易云音乐已连接" : "登录后同步你的音乐")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { showLogin = true } label: {
                Image(systemName: account.isLoggedIn ? "person.crop.circle.badge.checkmark" : "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.84))
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.055), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(account.isLoggedIn ? "账号" : "登录网易云音乐")
        }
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
