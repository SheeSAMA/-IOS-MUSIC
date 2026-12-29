import SwiftUI

// MARK: - 评论区（网易云可发表/点赞，QQ可查看）

struct CommentsSheet: View {
    let song: Song
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [MusicComment] = []
    @State private var draft = ""
    @State private var loading = true
    @State private var sending = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if loading {
                    Spacer(); ProgressView().tint(theme.primary); Spacer()
                } else if comments.isEmpty {
                    Spacer()
                    Text(errorText ?? "暂无评论，来抢沙发").foregroundStyle(.secondary)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(comments) { comment in
                                HStack(alignment: .top, spacing: 10) {
                                    CoverImage(url: comment.avatarURL ?? song.coverURL, size: 34, radius: 17)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(comment.nickname).font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(.secondary).lineLimit(1)
                                            if !comment.timeText.isEmpty {
                                                Text(comment.timeText).font(.system(size: 10)).foregroundStyle(.tertiary)
                                            }
                                        }
                                        Text(comment.content).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 4)
                                    if song.source == .netease {
                                        Button { like(comment) } label: {
                                            VStack(spacing: 2) {
                                                Image(systemName: comment.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                                    .font(.system(size: 13))
                                                Text("\(comment.likedCount)").font(.system(size: 10))
                                            }
                                            .foregroundStyle(comment.liked ? theme.primary : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                    } else if comment.likedCount > 0 {
                                        Text("赞 \(comment.likedCount)").font(.system(size: 10)).foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                Divider().opacity(0.25).padding(.leading, 60)
                            }
                        }
                    }
                }
                if song.source == .netease {
                    HStack(spacing: 10) {
                        TextField(account.isLoggedIn ? "发表评论…" : "登录网易云后发表评论", text: $draft)
                            .font(.system(size: 14))
                            .padding(.horizontal, 14).frame(height: 40)
                            .background(.white.opacity(0.06), in: Capsule())
                        Button { send() } label: {
                            if sending { ProgressView().controlSize(.small) }
                            else { Text("发送").font(.system(size: 14, weight: .semibold)) }
                        }
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || sending || !account.isLoggedIn)
                        .foregroundStyle(theme.primary)
                    }
                    .padding(12)
                } else {
                    Text("QQ音乐评论为只读同步（QQ未开放第三方发表接口）")
                        .font(.system(size: 11)).foregroundStyle(.tertiary).padding(10)
                }
            }
            .navigationTitle("\(song.source.displayName)评论 · \(song.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        do {
            comments = song.source == .qq
                ? try await QQMusicAPI.shared.fetchComments(song: song)
                : try await NeteaseAPIClient.shared.fetchComments(songID: song.id)
            errorText = nil
        } catch { errorText = error.localizedDescription }
        loading = false
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        Task {
            do {
                try await NeteaseAPIClient.shared.postComment(songID: song.id, content: text)
                draft = ""
                await load()
            } catch { errorText = error.localizedDescription }
            sending = false
        }
    }

    private func like(_ comment: MusicComment) {
        guard let index = comments.firstIndex(where: { $0.id == comment.id }) else { return }
        let newLiked = !comments[index].liked
        comments[index].liked = newLiked
        comments[index].likedCount += newLiked ? 1 : -1
        Task {
            try? await NeteaseAPIClient.shared.likeComment(songID: song.id, commentID: comment.id, liked: newLiked)
        }
    }
}

// MARK: - 社交页：一起听 / 私信 / QQ音乐

struct SocialView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var player: PlayerStore
    let onOpenPlayer: () -> Void

    @State private var room: TogetherRoom?
    @State private var conversations: [PrivateConversation] = []
    @State private var statusText: String?
    @State private var busy = false
    @State private var qqCookieDraft = ""
    @State private var qqPlaylistInput = ""
    @State private var importedPlaylist: Playlist?
    @State private var heartbeatTask: Task<Void, Never>?
    @State private var showingQQLogin = false
    @State private var qqTogetherInput = ""
    @State private var qqTogetherLink: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    dualAccountSection
                    togetherSection
                    qqSection
                    messagesSection
                    if let statusText {
                        Text(statusText).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .padding(18)
            }
            .navigationTitle("社交")
            .refreshable { await refreshAll() }
            .task { await refreshAll() }
            .sheet(item: $importedPlaylist) { playlist in
                NavigationStack {
                    QQPlaylistDetailView(playlist: playlist, onOpenPlayer: onOpenPlayer)
                }
            }
            .sheet(isPresented: $showingQQLogin) {
                QQLoginView { syncQQPlaylists() }
            }
            .sheet(item: Binding(get: { qqTogetherLink.map { TogetherLinkItem(link: $0) } },
                                 set: { qqTogetherLink = $0?.link })) { item in
                QQTogetherJoinView(link: item.link)
            }
        }
    }

    private var dualAccountSection: some View {
        HStack(spacing: 12) {
            accountBadge(name: "网易云", detail: account.user?.nickname ?? "未登录",
                         active: account.isLoggedIn, color: Color(red: 0.85, green: 0.15, blue: 0.15))
            accountBadge(name: "QQ音乐", detail: QQMusicAPI.shared.isLoggedIn ? "uin \(QQMusicAPI.shared.uin ?? "")" : "未登录",
                         active: QQMusicAPI.shared.isLoggedIn, color: Color(red: 0.1, green: 0.75, blue: 0.35))
        }
    }

    private func accountBadge(name: String, detail: String, active: Bool, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(active ? color : Color.gray.opacity(0.4)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .bold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(theme.primary)
            Text(title).font(.system(size: 17, weight: .bold, design: .rounded))
            Spacer()
            if busy { ProgressView().controlSize(.small) }
        }
    }

    private var togetherSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("网易云一起听", icon: "person.2.wave.2")
            if !account.isLoggedIn {
                Text("先在歌单页扫码登录网易云").font(.system(size: 13)).foregroundStyle(.secondary)
            } else if let room {
                VStack(alignment: .leading, spacing: 6) {
                    Text("房间 \(room.roomID)").font(.system(size: 14, weight: .semibold))
                    if !room.memberNames.isEmpty {
                        Text("成员：\(room.memberNames.joined(separator: "、"))")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if !room.currentSongTitle.isEmpty {
                        Text("正在听：\(room.currentSongTitle)").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Text("在私信里选一位好友点「邀请」，对方在网易云里打开邀请即可加入；好友发来的邀请会在下方私信里出现，可一键加入。")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                Button(role: .destructive) { endRoom() } label: {
                    Text("结束一起听").font(.system(size: 14, weight: .semibold))
                }
            } else {
                Text("开启后生成一起听房间，再从私信好友里发出邀请。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Button { createRoom() } label: {
                    Text("开启一起听").font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 18).frame(height: 40)
                        .background(theme.primary, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var qqSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("QQ音乐", icon: "music.note.list")
            if QQMusicAPI.shared.isLoggedIn {
                HStack {
                    Text("已同步账号 uin \(QQMusicAPI.shared.uin ?? "")")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Button("同步我的歌单") { syncQQPlaylists() }.font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primary)
                    Button("退出") {
                        QQMusicAPI.shared.clearCookie()
                        account.qqPlaylists = []
                        statusText = "已清除QQ音乐登录"
                    }
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                }
            } else {
                Button { showingQQLogin = true } label: {
                    Label("扫码登录QQ音乐", systemImage: "qrcode.viewfinder")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 18).frame(height: 40)
                        .background(theme.primary, in: Capsule()).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Text("用手机QQ扫码即可，与网易云账号同时登录、互不影响。也可以在电脑浏览器打开 y.qq.com 登录后复制 Cookie（含 uin 和 qqmusic_key）粘贴到这里。")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
                TextField("粘贴QQ音乐 Cookie", text: $qqCookieDraft, axis: .vertical)
                    .font(.system(size: 12)).lineLimit(2...4)
                    .padding(10)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                Button { saveQQCookie() } label: {
                    Text("保存并同步").font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 18).frame(height: 38)
                        .background(theme.primary, in: Capsule()).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(qqCookieDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack(spacing: 10) {
                TextField("QQ歌单链接或ID，导入公开歌单", text: $qqPlaylistInput)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(.white.opacity(0.06), in: Capsule())
                Button("导入") { importQQPlaylist() }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.primary)
                    .disabled(qqPlaylistInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Divider().opacity(0.3)
            Text("QQ一起听：粘贴好友发来的邀请链接，用你的QQ账号加入")
                .font(.system(size: 12, weight: .semibold))
            HStack(spacing: 10) {
                TextField("粘贴QQ一起听邀请链接", text: $qqTogetherInput)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(.white.opacity(0.06), in: Capsule())
                Button("加入") {
                    let link = qqTogetherInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if link.hasPrefix("http") { qqTogetherLink = link }
                    else { statusText = "邀请链接不对，粘贴完整的 https 链接" }
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.primary)
                .disabled(qqTogetherInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(account.qqPlaylists) { playlist in
                Button { openQQPlaylist(playlist) } label: { PlaylistRow(playlist: playlist) }
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var messagesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("网易云私信", icon: "envelope")
            if !account.isLoggedIn {
                Text("登录网易云后同步私信与一起听邀请").font(.system(size: 13)).foregroundStyle(.secondary)
            } else if conversations.isEmpty {
                Text(busy ? "同步中…" : "暂无私信").font(.system(size: 13)).foregroundStyle(.secondary)
            } else {
                ForEach(conversations) { conversation in
                    HStack(spacing: 11) {
                        CoverImage(url: conversation.avatarURL ?? URL(string: "https://music.163.com")!, size: 42, radius: 21)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(conversation.nickname).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                if conversation.unread > 0 {
                                    Text("\(conversation.unread)").font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(theme.primary, in: Capsule()).foregroundStyle(.white)
                                }
                            }
                            Text(conversation.lastText).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if conversation.togetherRoomID != nil {
                            Button("加入一起听") { acceptInvite(conversation) }
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
                        } else if room != nil {
                            Button("邀请") { invite(conversation) }
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
                        }
                        NavigationLink {
                            PrivateChatView(conversation: conversation)
                        } label: {
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(16)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func refreshAll() async {
        guard account.isLoggedIn else { return }
        busy = true
        async let roomResult = try? NeteaseAPIClient.shared.togetherStatus()
        async let convResult = try? NeteaseAPIClient.shared.fetchPrivateConversations()
        room = await roomResult ?? nil
        conversations = await convResult ?? []
        busy = false
        startHeartbeatIfNeeded()
    }

    private func startHeartbeatIfNeeded() {
        heartbeatTask?.cancel()
        guard let roomID = room?.roomID else { return }
        heartbeatTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(50))
                await NeteaseAPIClient.shared.togetherHeartbeat(roomID: roomID)
            }
        }
    }

    private func createRoom() {
        busy = true
        Task {
            do {
                room = try await NeteaseAPIClient.shared.togetherCreate()
                statusText = room == nil ? "房间创建了但没读到状态，下拉刷新看看" : "一起听已开启，从下方私信好友里点「邀请」"
                startHeartbeatIfNeeded()
            } catch { statusText = "开启失败：\(error.localizedDescription)" }
            busy = false
        }
    }

    private func endRoom() {
        guard let roomID = room?.roomID else { return }
        busy = true
        Task {
            try? await NeteaseAPIClient.shared.togetherEnd(roomID: roomID)
            room = nil
            heartbeatTask?.cancel()
            statusText = "一起听已结束"
            busy = false
        }
    }

    private func acceptInvite(_ conversation: PrivateConversation) {
        guard let roomID = conversation.togetherRoomID else { return }
        busy = true
        Task {
            do {
                room = try await NeteaseAPIClient.shared.togetherAccept(
                    roomID: roomID, inviterID: conversation.togetherInviterID ?? conversation.userID)
                statusText = "已加入 \(conversation.nickname) 的一起听"
                startHeartbeatIfNeeded()
            } catch { statusText = "加入失败：\(error.localizedDescription)" }
            busy = false
        }
    }

    private func invite(_ conversation: PrivateConversation) {
        guard let room else { return }
        busy = true
        Task {
            do {
                let text = "来一起听歌吧！房间号 \(room.roomID)，在网易云音乐里打开一起听加入。roomId=\(room.roomID)&inviterId=\(account.user?.id ?? 0)"
                try await NeteaseAPIClient.shared.sendPrivateText(userID: conversation.userID, text: text)
                statusText = "已私信邀请 \(conversation.nickname)"
                await refreshAll()
            } catch { statusText = "邀请失败：\(error.localizedDescription)" }
            busy = false
        }
    }

    private func saveQQCookie() {
        do {
            try QQMusicAPI.shared.saveCookie(qqCookieDraft)
            qqCookieDraft = ""
            statusText = QQMusicAPI.shared.isLoggedIn ? "QQ音乐已登录，正在同步歌单…" : "Cookie 里没找到 uin/qqmusic_key，请确认复制完整"
            syncQQPlaylists()
        } catch { statusText = "保存失败：\(error.localizedDescription)" }
    }

    private func syncQQPlaylists() {
        busy = true
        Task {
            do {
                account.qqPlaylists = try await QQMusicAPI.shared.fetchMyPlaylists()
                statusText = "已同步 \(account.qqPlaylists.count) 个QQ歌单"
            } catch { statusText = "同步失败：\(error.localizedDescription)" }
            busy = false
        }
    }

    private func importQQPlaylist() {
        busy = true
        Task {
            do {
                importedPlaylist = try await QQMusicAPI.shared.fetchPlaylist(idOrLink: qqPlaylistInput)
                qqPlaylistInput = ""
            } catch { statusText = "导入失败：\(error.localizedDescription)" }
            busy = false
        }
    }

    private func openQQPlaylist(_ playlist: Playlist) {
        busy = true
        Task {
            do {
                importedPlaylist = try await QQMusicAPI.shared.fetchPlaylist(idOrLink: "\(playlist.id)")
            } catch { statusText = "打开失败：\(error.localizedDescription)" }
            busy = false
        }
    }
}

struct QQPlaylistDetailView: View {
    let playlist: Playlist
    let onOpenPlayer: () -> Void
    @EnvironmentObject private var player: PlayerStore
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    CoverImage(url: playlist.coverURL, size: 84, radius: 14)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(playlist.name).font(.system(size: 18, weight: .bold)).lineLimit(2)
                        Text("\(playlist.subtitle) · \(playlist.songs.count) 首")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        Button {
                            if let first = playlist.songs.first {
                                player.play(song: first, queue: playlist.songs)
                                onOpenPlayer()
                            }
                        } label: {
                            Label("播放全部", systemImage: "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(theme.primary, in: Capsule()).foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
                ForEach(Array(playlist.songs.enumerated()), id: \.element.id) { index, song in
                    SongRow(song: song, index: index + 1,
                            isCurrent: player.currentSong?.id == song.id && player.currentSong?.source == .qq) {
                        player.play(song: song, queue: playlist.songs)
                        onOpenPlayer()
                    } onLike: {}
                }
            }
            .padding(18)
        }
        .navigationTitle("QQ歌单")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivateChatView: View {
    let conversation: PrivateConversation
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var account: AccountStore
    @State private var messages: [PrivateMessage] = []
    @State private var draft = ""
    @State private var statusText: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(messages) { message in
                        HStack {
                            if message.fromMe { Spacer(minLength: 50) }
                            VStack(alignment: message.fromMe ? .trailing : .leading, spacing: 3) {
                                Text(message.text).font(.system(size: 14))
                                    .padding(.horizontal, 13).padding(.vertical, 9)
                                    .background(message.fromMe ? theme.primary : Color.white.opacity(0.09),
                                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .foregroundStyle(message.fromMe ? .white : .primary)
                                if message.togetherRoomID != nil {
                                    Button("加入这个一起听") { accept(message) }
                                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.primary)
                                }
                                Text(message.timeText).font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                            if !message.fromMe { Spacer(minLength: 50) }
                        }
                    }
                }
                .padding(16)
            }
            if let statusText {
                Text(statusText).font(.system(size: 11)).foregroundStyle(.secondary).padding(.bottom, 4)
            }
            HStack(spacing: 10) {
                TextField("发私信…", text: $draft)
                    .font(.system(size: 14))
                    .padding(.horizontal, 14).frame(height: 40)
                    .background(.white.opacity(0.06), in: Capsule())
                Button("发送") { send() }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.primary)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .navigationTitle(conversation.nickname)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        messages = (try? await NeteaseAPIClient.shared.fetchPrivateHistory(
            userID: conversation.userID, myID: account.user?.id ?? 0)) ?? []
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Task {
            do {
                try await NeteaseAPIClient.shared.sendPrivateText(userID: conversation.userID, text: text)
                draft = ""
                await load()
            } catch { statusText = "发送失败：\(error.localizedDescription)" }
        }
    }

    private func accept(_ message: PrivateMessage) {
        guard let roomID = message.togetherRoomID else { return }
        Task {
            do {
                _ = try await NeteaseAPIClient.shared.togetherAccept(
                    roomID: roomID, inviterID: message.togetherInviterID ?? conversation.userID)
                statusText = "已加入一起听，回到社交页查看房间状态"
            } catch { statusText = "加入失败：\(error.localizedDescription)" }
        }
    }
}


struct TogetherLinkItem: Identifiable {
    let link: String
    var id: String { link }
}
