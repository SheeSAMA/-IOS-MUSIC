import Foundation
import SwiftUI

@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var user: NeteaseUser?
    @Published var playlists: [Playlist] = SampleData.playlists
    @Published var dailySongs: [Song] = Array(SampleData.songs.prefix(5))
    @Published var searchResults: [Song] = []
    @Published var qqSearchResults: [Song] = []
    @Published var qqPlaylists: [Playlist] = []
    @Published var isSearching = false
    @Published var isRefreshing = false
    @Published var isLoadingPlaylistID: Int64?
    @Published var loginSession: QRLoginSession?
    @Published var loginMessage = "扫码登录网易云音乐"
    @Published var lastError: String?
    @Published var showingLogin = false

    private let api = NeteaseAPIClient.shared
    private var searchTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?

    var isLoggedIn: Bool { user != nil }
    var displayName: String { user?.nickname ?? "访客" }

    init() {
        if KeychainStore.shared.readCookie() != nil {
            Task { await restoreSession() }
        }
    }

    func restoreSession() async {
        do {
            let profile = try await api.fetchUser()
            user = profile
            await refresh()
        } catch {
            lastError = error.localizedDescription
            user = nil
        }
    }

    func refresh() async {
        guard let user else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let freshPlaylists = try await api.fetchPlaylists(userID: user.id)
            playlists = putFavoritesFirst(freshPlaylists)
            if let freshDaily = try? await api.fetchDailyRecommendations(), !freshDaily.isEmpty {
                dailySongs = freshDaily
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func loadPlaylist(_ playlist: Playlist) async -> Playlist {
        if !playlist.songs.isEmpty { return playlist }
        isLoadingPlaylistID = playlist.id
        defer { isLoadingPlaylistID = nil }
        do {
            let loaded = try await api.fetchPlaylistDetail(id: playlist.id)
            if let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
                playlists[index] = loaded
            }
            return loaded
        } catch {
            lastError = error.localizedDescription
            return playlist
        }
    }

    func search(_ query: String) {
        searchTask?.cancel()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            searchResults = []
            qqSearchResults = []
            isSearching = false
            return
        }
        searchTask = Task {
            isSearching = true
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            async let netease = try? api.search(keyword: query)
            async let qq = try? QQMusicAPI.shared.search(keyword: query)
            searchResults = await netease ?? []
            qqSearchResults = await qq ?? []
            lastError = nil
            isSearching = false
        }
    }

    func startQRLogin() async {
        loginTask?.cancel()
        loginMessage = "正在生成登录二维码…"
        do {
            let session = try await api.requestQRLoginSession()
            loginSession = session
            loginMessage = "打开网易云音乐 App 扫描二维码"
            loginTask = Task { await pollLogin(session) }
        } catch {
            loginMessage = error.localizedDescription
            loginSession = nil
        }
    }

    func cancelLogin() {
        loginTask?.cancel()
        loginTask = nil
        loginSession = nil
    }

    func logout() {
        cancelLogin()
        Task { await api.logout() }
        user = nil
        playlists = SampleData.playlists
        dailySongs = Array(SampleData.songs.prefix(5))
    }

    func setLiked(_ song: Song, liked: Bool) {
        updateLikedLocally(songID: song.id, liked: liked)
        Task {
            do {
                try await api.like(id: song.id, liked: liked)
            } catch {
                updateLikedLocally(songID: song.id, liked: !liked)
                lastError = error.localizedDescription
            }
        }
    }

    func song(_ song: Song, in playlist: Playlist) -> Song {
        playlists.first(where: { $0.id == playlist.id })?.songs.first(where: { $0.id == song.id }) ?? song
    }

    private func pollLogin(_ session: QRLoginSession) async {
        for _ in 0..<120 {
            if Task.isCancelled { return }
            do {
                let result = try await api.pollQRLogin(key: session.key)
                switch result.status {
                case 800:
                    loginMessage = "二维码已失效，请重新生成"
                    loginSession = nil
                    return
                case 801:
                    loginMessage = "等待扫码…"
                case 802:
                    loginMessage = "已扫码，请在手机上确认…"
                case 803:
                    if result.cookie != nil {
                        loginMessage = "登录成功，正在同步歌单…"
                        let profile = try await api.fetchUser()
                        user = profile
                        await refresh()
                        showingLogin = false
                        loginSession = nil
                        return
                    }
                    loginMessage = "登录成功，但没有获取到登录凭证，请重新生成二维码"
                    loginSession = nil
                    return
                case 8821, -462:
                    // NetEase risk control rejected this login attempt;
                    // rescanning the same code will not help.
                    loginMessage = result.message ?? "网易云风控拦截了扫码登录，请切换其他登录方式或稍后再试"
                    loginSession = nil
                    return
                default:
                    loginMessage = result.message ?? "登录失败（\(result.status)），请重新生成二维码"
                    loginSession = nil
                    return
                }
            } catch {
                loginMessage = error.localizedDescription
                // Keep polling through transient network errors, but stop
                // on a definitive server error instead of hammering it.
                if !(error is URLError) {
                    loginSession = nil
                    return
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
        loginMessage = "登录等待超时，请重新生成二维码"
        loginSession = nil
    }

    private func putFavoritesFirst(_ source: [Playlist]) -> [Playlist] {
        let favorites = source.filter { $0.name == "我喜欢的音乐" }
        let rest = source.filter { $0.name != "我喜欢的音乐" && $0.name != "每日推荐" }
        let daily = Playlist(id: -1, name: "每日推荐", coverURL: SampleData.coverB, trackCount: dailySongs.count, songs: dailySongs, subtitle: "今天的灵感已经准备好")
        return favorites + [daily] + rest
    }

    private func updateLikedLocally(songID: Int64, liked: Bool) {
        for playlistIndex in playlists.indices {
            for songIndex in playlists[playlistIndex].songs.indices where playlists[playlistIndex].songs[songIndex].id == songID {
                playlists[playlistIndex].songs[songIndex].liked = liked
            }
        }
        for songIndex in dailySongs.indices where dailySongs[songIndex].id == songID {
            dailySongs[songIndex].liked = liked
        }
        searchResults = searchResults.map { current in
            guard current.id == songID else { return current }
            var changed = current
            changed.liked = liked
            return changed
        }
    }
}
