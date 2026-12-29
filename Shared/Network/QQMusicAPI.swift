import Foundation

/// QQ音乐非官方网页接口。账号同步靠用户粘贴 y.qq.com 登录后的 Cookie
/// （含 uin 与 qqmusic_key / qm_keyst），存 Keychain，只在本机使用。
final class QQMusicAPI {
    static let shared = QQMusicAPI()
    private let keychain = KeychainStore.shared
    private let session = URLSession(configuration: .default)

    var cookie: String? { keychain.readCookie(account: "qqmusic-cookie") }
    var isLoggedIn: Bool { uin != nil && cookie?.contains("qqmusic_key") == true || cookie?.contains("qm_keyst") == true }

    var uin: String? {
        guard let cookie else { return nil }
        for part in cookie.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces) == "uin" {
                let value = kv[1].trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "o", with: "")
                if !value.isEmpty, value != "0" { return value }
            }
        }
        return nil
    }

    func saveCookie(_ cookie: String) throws {
        try keychain.saveCookie(cookie.trimmingCharacters(in: .whitespacesAndNewlines), account: "qqmusic-cookie")
    }

    func clearCookie() { keychain.deleteCookie(account: "qqmusic-cookie") }

    private var gtk: Int {
        // g_tk 由 p_skey / skey 哈希而来
        guard let cookie else { return 5381 }
        var key = ""
        for name in ["p_skey", "skey"] {
            for part in cookie.split(separator: ";") {
                let kv = part.split(separator: "=", maxSplits: 1)
                if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces) == name {
                    key = kv[1].trimmingCharacters(in: .whitespaces)
                }
            }
            if !key.isEmpty { break }
        }
        var hash = 5381
        for scalar in key.unicodeScalars { hash += (hash << 5) + Int(scalar.value) }
        return hash & 0x7fffffff
    }

    private func getJSON(_ urlString: String) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw NeteaseAPIError.invalidResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        if let cookie { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, _) = try await session.data(for: request)
        var text = String(data: data, encoding: .utf8) ?? ""
        // 去掉 JSONP 包裹
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            text = String(text[start...end])
        }
        guard let obj = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw NeteaseAPIError.invalidResponse
        }
        return obj
    }

    private static func song(from row: [String: Any]) -> Song? {
        let mid = (row["songmid"] as? String) ?? (row["mid"] as? String) ?? ""
        guard !mid.isEmpty, let title = (row["songname"] as? String) ?? (row["name"] as? String) else { return nil }
        let singers = ((row["singer"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        let albumMid = (row["albummid"] as? String) ?? ((row["album"] as? [String: Any])?["mid"] as? String) ?? ""
        let cover = albumMid.isEmpty
            ? URL(string: "https://y.qq.com")!
            : URL(string: "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albumMid).jpg")!
        let interval = (row["interval"] as? Double) ?? (row["interval"] as? Int).map(Double.init) ?? 0
        let songID = (row["songid"] as? Int64) ?? (row["songid"] as? Int).map(Int64.init)
            ?? (row["id"] as? Int).map(Int64.init) ?? Int64(abs(mid.hashValue % 1_000_000_000))
        return Song(id: songID, title: title, artist: singers.joined(separator: " · "),
                    album: (row["albumname"] as? String) ?? ((row["album"] as? [String: Any])?["name"] as? String) ?? "",
                    coverURL: cover, duration: interval, liked: false, playable: true,
                    source: .qq, qqMid: mid,
                    qqMediaMid: (row["strMediaMid"] as? String) ?? (row["media_mid"] as? String) ?? mid)
    }

    /// 按歌单 ID / 分享链接导入公开歌单
    func fetchPlaylist(idOrLink: String) async throws -> Playlist {
        let digits = idOrLink.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .filter { $0.count >= 5 }
            .max(by: { $0.count < $1.count }) ?? idOrLink
        let url = "https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&json=1&utf8=1&onlysong=0&disstid=\(digits)&format=json&g_tk=\(gtk)&loginUin=\(uin ?? "0")&hostUin=0&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0"
        let json = try await getJSON(url)
        guard let cd = (json["cdlist"] as? [[String: Any]])?.first else {
            throw NeteaseAPIError.server(code: -1, message: "没找到这个QQ歌单，确认链接/ID 是否正确")
        }
        let songs = ((cd["songlist"] as? [[String: Any]]) ?? []).compactMap(Self.song(from:))
        let logo = (cd["logo"] as? String).flatMap { URL(string: $0.replacingOccurrences(of: "http://", with: "https://")) }
        return Playlist(id: Int64(digits) ?? 0,
                        name: cd["dissname"] as? String ?? "QQ歌单",
                        coverURL: logo ?? songs.first?.coverURL ?? URL(string: "https://y.qq.com")!,
                        trackCount: songs.count, songs: songs,
                        subtitle: "QQ音乐 · \(cd["nickname"] as? String ?? "")")
    }

    /// 登录后同步我的歌单（我喜欢 + 自建/收藏）
    func fetchMyPlaylists() async throws -> [Playlist] {
        guard let uin else { throw NeteaseAPIError.server(code: -1, message: "先粘贴QQ音乐 Cookie 登录") }
        let url = "https://c.y.qq.com/rsc/fcgi-bin/fcg_get_profile_homepage.fcg?g_tk=\(gtk)&loginUin=\(uin)&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0&cid=205360838&ct=20&userid=\(uin)&reqfrom=1&reqtype=0"
        let json = try await getJSON(url)
        let data = (json["data"] as? [String: Any]) ?? json
        var playlists: [Playlist] = []
        // mymusic: 我喜欢/本地等系统列表；mydiss: 自建歌单
        for key in ["mymusic", "mydiss"] {
            for row in (data[key] as? [[String: Any]]) ?? [] {
                let dissID = (row["id"] as? Int64) ?? (row["id"] as? Int).map(Int64.init)
                    ?? (row["dissid"] as? String).flatMap(Int64.init) ?? 0
                guard dissID != 0 else { continue }
                let pic = (row["picurl"] as? String) ?? (row["logo"] as? String) ?? ""
                playlists.append(Playlist(
                    id: dissID,
                    name: (row["title"] as? String) ?? (row["dissname"] as? String) ?? "QQ歌单",
                    coverURL: URL(string: pic.replacingOccurrences(of: "http://", with: "https://")) ?? URL(string: "https://y.qq.com")!,
                    trackCount: (row["songnum"] as? Int) ?? (row["subtitle"] as? String).flatMap { Int($0.filter(\.isNumber)) } ?? 0,
                    songs: [], subtitle: "QQ音乐"))
            }
        }
        if playlists.isEmpty {
            throw NeteaseAPIError.server(code: -1, message: "没同步到歌单，Cookie 可能已过期，请重新粘贴")
        }
        return playlists
    }

    func search(keyword: String) async throws -> [Song] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let url = "https://c.y.qq.com/soso/fcgi-bin/client_search_cp?ct=24&qqmusic_ver=1298&new_json=1&remoteplace=txt.yqq.song&searchid=1&t=0&aggr=1&cr=1&catZhida=1&lossless=0&flag_qc=0&p=1&n=20&w=\(encoded)&g_tk=\(gtk)&loginUin=\(uin ?? "0")&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0"
        let json = try await getJSON(url)
        let list = (((json["data"] as? [String: Any])?["song"] as? [String: Any])?["list"] as? [[String: Any]]) ?? []
        return list.compactMap { row in
            var normalized = row
            if normalized["songmid"] == nil { normalized["songmid"] = row["mid"] }
            if normalized["songname"] == nil { normalized["songname"] = row["name"] }
            if normalized["songid"] == nil { normalized["songid"] = row["id"] }
            if let album = row["album"] as? [String: Any] {
                normalized["albummid"] = album["mid"]
                normalized["albumname"] = album["name"]
            }
            if let file = row["file"] as? [String: Any] {
                normalized["strMediaMid"] = file["media_mid"]
            }
            return Self.song(from: normalized)
        }
    }

    /// 取播放地址（musicu vkey）。无 Cookie 时只能播免费歌；有绿钻 Cookie 可播会员歌。
    func fetchSongURL(song: Song) async throws -> URL {
        let guid = String(Int.random(in: 100_000_000...999_999_999))
        let filename = "M500\(song.qqMid)\(song.qqMediaMid).mp3"
        let payload: [String: Any] = [
            "req_0": ["module": "vkey.GetVkeyServer", "method": "CgiGetVkey",
                      "param": ["guid": guid, "songmid": [song.qqMid], "songtype": [0],
                                "uin": uin ?? "0", "loginflag": 1, "platform": "20",
                                "filename": [filename]]],
            "comm": ["uin": uin ?? "0", "format": "json", "ct": 24, "cv": 0]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let encoded = String(data: data, encoding: .utf8)?
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let json = try await getJSON("https://u.y.qq.com/cgi-bin/musicu.fcg?format=json&data=\(encoded)")
        let req = (json["req_0"] as? [String: Any])?["data"] as? [String: Any]
        let info = (req?["midurlinfo"] as? [[String: Any]])?.first
        if let purl = info?["purl"] as? String, !purl.isEmpty,
           let url = URL(string: "https://dl.stream.qqmusic.qq.com/\(purl)") {
            return url
        }
        throw NeteaseAPIError.server(code: -1, message: isLoggedIn
            ? "QQ音乐没给播放地址（可能是付费专辑/版权限制）"
            : "这首QQ歌曲需要登录，在「社交」页粘贴QQ音乐 Cookie 后再试")
    }

    func fetchLyrics(song: Song) async throws -> [LyricLine] {
        let url = "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=\(song.qqMid)&g_tk=\(gtk)&loginUin=\(uin ?? "0")&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0"
        let json = try await getJSON(url)
        var lyric = json["lyric"] as? String ?? ""
        if let decoded = Data(base64Encoded: lyric), let text = String(data: decoded, encoding: .utf8) {
            lyric = text
        }
        return LyricParser.parse(yrc: nil, lrc: lyric)
    }

    func fetchComments(song: Song) async throws -> [MusicComment] {
        let url = "https://c.y.qq.com/base/fcgi-bin/fcg_global_comment_h5.fcg?g_tk=\(gtk)&format=json&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0&cid=205360772&reqtype=2&biztype=1&topid=\(song.id)&cmd=8&needmusiccrit=0&pagenum=0&pagesize=25&lasthotcommentid=&domain=qq.com&ct=24&cv=10101010"
        let json = try await getJSON(url)
        let hot = ((json["hot_comment"] as? [String: Any])?["commentlist"] as? [[String: Any]]) ?? []
        let latest = ((json["comment"] as? [String: Any])?["commentlist"] as? [[String: Any]]) ?? []
        var seen = Set<Int64>()
        return (hot + latest).compactMap { row in
            let id = (row["commentid"] as? String).flatMap(Int64.init)
                ?? (row["commentid"] as? Int).map(Int64.init) ?? Int64(abs((row["rootcommentcontent"] as? String ?? "").hashValue % 1_000_000))
            guard seen.insert(id).inserted else { return nil }
            return MusicComment(id: id,
                                nickname: row["nick"] as? String ?? "QQ用户",
                                avatarURL: (row["avatarurl"] as? String).flatMap { URL(string: $0.replacingOccurrences(of: "http://", with: "https://")) },
                                content: row["rootcommentcontent"] as? String ?? "",
                                likedCount: (row["praisenum"] as? Int) ?? 0,
                                liked: false, timeText: "", source: .qq)
        }
    }
}
