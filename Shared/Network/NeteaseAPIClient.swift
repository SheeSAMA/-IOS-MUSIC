import Foundation
import CommonCrypto
import CryptoKit

struct NeteaseUser: Codable, Hashable {
    let id: Int64
    let nickname: String
    let avatarURL: URL?
    var backgroundURL: URL?
    var signature: String = ""
    var follows: Int = 0
    var followeds: Int = 0
    var level: Int = 0
    var listenSongs: Int = 0
    var vipType: Int = 0
}

struct SongURLInfo: Hashable {
    let url: URL
    let level: AudioQuality
    let bitrate: Int
    let format: String

    var displayText: String {
        let kbps = bitrate > 0 ? " · \(bitrate / 1000)kbps" : ""
        let formatText = format.isEmpty ? "" : " · \(format.uppercased())"
        return "\(level.title)\(formatText)\(kbps)"
    }
}

struct QRLoginSession: Hashable {
    let key: String
    let qrURL: URL
}

enum NeteaseAPIError: LocalizedError {
    case invalidResponse
    case server(code: Int, message: String)
    case missingValue(String)
    case playbackUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "网易云返回了无法解析的响应"
        case let .server(code, message): return "网易云接口错误 \(code)：\(message)"
        case let .missingValue(value): return "接口缺少字段：\(value)"
        case .playbackUnavailable: return "当前歌曲暂时无法播放，请检查账号权益或版权状态"
        }
    }
}

actor NeteaseAPIClient {
    static let shared = NeteaseAPIClient()
    private let session: URLSession
    private let baseURL = URL(string: "https://music.163.com")!
    private let keychain = KeychainStore.shared
    /// QR login is bound to the session that created the unikey: the same
    /// device id and the cookies the server set (notably NMTID) must be
    /// sent back on every poll, otherwise the server does not recognise
    /// the key.
    private let qrDeviceID = UUID().uuidString.uppercased()
    private var qrSessionCookies: [String: String] = [:]

    init(session: URLSession = .shared) {
        self.session = session
    }

    func requestQRLoginSession() async throws -> QRLoginSession {
        // The old weapi QR login (type 1) is rejected by NetEase risk
        // control with code 8821 once the user confirms on their phone.
        // The current desktop flow uses the eapi endpoints with type 3.
        qrSessionCookies = [:]
        let keyJSON = try await requestEAPIJSON(path: "/api/login/qrcode/unikey", parameters: ["type": 3])
        guard let key = keyJSON["unikey"] as? String else { throw NeteaseAPIError.missingValue("unikey") }
        let qr = URL(string: "https://music.163.com/login?codekey=\(key)")!
        return QRLoginSession(key: key, qrURL: qr)
    }

    /// Codes 801/802/803 represent waiting, scanned and confirmed.
    /// Risk-control codes such as 8821 and -462 are returned (with the
    /// server's message) instead of thrown, so the caller can stop
    /// polling and tell the user what happened. A confirmed cookie is
    /// persisted on-device.
    func pollQRLogin(key: String) async throws -> (status: Int, cookie: String?, message: String?) {
        let json = try await requestEAPIJSON(path: "/api/login/qrcode/client/login", parameters: ["key": key, "type": 3], allowedCodes: nil)
        let status = (json["code"] as? Int) ?? 801
        let message = (json["message"] as? String) ?? (json["msg"] as? String)
        var cookie = json["cookie"] as? String
        if status == 803 {
            // On this flow the login cookie arrives via Set-Cookie
            // headers rather than in the JSON body.
            if cookie == nil || cookie?.contains("MUSIC_U=") != true {
                let merged = qrSessionCookies
                    .sorted { $0.key < $1.key }
                    .map { "\($0.key)=\($0.value)" }
                    .joined(separator: "; ")
                if merged.contains("MUSIC_U=") { cookie = merged }
            }
            if let cookie, cookie.contains("MUSIC_U=") { try keychain.saveCookie(cookie) }
        }
        return (status, cookie, message)
    }

    func currentCookie() -> String? { keychain.readCookie() }
    func logout() { keychain.deleteCookie() }

    func fetchUser() async throws -> NeteaseUser {
        let json = try await requestJSON(path: "/weapi/nuser/account/get", parameters: [:])
        guard let profile = json["profile"] as? [String: Any],
              let id = Self.int64(profile["userId"]),
              let nickname = profile["nickname"] as? String else {
            throw NeteaseAPIError.missingValue("profile")
        }
        var user = Self.user(from: profile, id: id, nickname: nickname)
        // 用户详情里有等级和累计听歌数，拿不到不影响登录。
        if let detail = try? await requestJSON(path: "/weapi/v1/user/detail/\(id)", parameters: [:]) {
            user.level = Self.intValue(detail["level"]) ?? user.level
            user.listenSongs = Self.intValue(detail["listenSongs"]) ?? user.listenSongs
            if let detailProfile = detail["profile"] as? [String: Any] {
                let merged = Self.user(from: detailProfile, id: id, nickname: nickname)
                if user.backgroundURL == nil { user.backgroundURL = merged.backgroundURL }
                if user.signature.isEmpty { user.signature = merged.signature }
                if user.follows == 0 { user.follows = merged.follows }
                if user.followeds == 0 { user.followeds = merged.followeds }
            }
        }
        return user
    }

    private static func user(from profile: [String: Any], id: Int64, nickname: String) -> NeteaseUser {
        NeteaseUser(id: id,
                    nickname: nickname,
                    avatarURL: neteaseImageURL(profile["avatarUrl"] as? String, size: 300),
                    backgroundURL: neteaseImageURL(profile["backgroundUrl"] as? String, size: 1080),
                    signature: profile["signature"] as? String ?? "",
                    follows: intValue(profile["follows"]) ?? 0,
                    followeds: intValue(profile["followeds"]) ?? 0,
                    vipType: intValue(profile["vipType"]) ?? 0)
    }

    /// 网易云图片接口返回的是 http 地址，会被 ATS 拦掉导致封面空白；
    /// 统一升级为 https 并带上缩略图参数。
    static func neteaseImageURL(_ string: String?, size: Int = 300) -> URL? {
        guard var string, !string.isEmpty else { return nil }
        if string.hasPrefix("http://") { string = "https://" + string.dropFirst("http://".count) }
        if string.contains("music.126.net"), !string.contains("param=") {
            string += (string.contains("?") ? "&" : "?") + "param=\(size)y\(size)"
        }
        return URL(string: string)
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? Double { return Int(number) }
        if let string = value as? String { return Int(string) }
        return nil
    }

    func fetchPlaylists(userID: Int64) async throws -> [Playlist] {
        let json = try await requestJSON(path: "/weapi/user/playlist", parameters: ["uid": "\(userID)", "limit": "100", "offset": "0"])
        guard let rows = json["playlist"] as? [[String: Any]] else { throw NeteaseAPIError.missingValue("playlist") }
        return rows.compactMap { row in
            guard let id = Self.int64(row["id"]), let name = row["name"] as? String else { return nil }
            let cover = Self.neteaseImageURL(row["coverImgUrl"] as? String, size: 600) ?? URL(string: "https://music.163.com")!
            return Playlist(id: id, name: name, coverURL: cover, trackCount: row["trackCount"] as? Int ?? 0, songs: [])
        }
    }

    func fetchPlaylistDetail(id: Int64) async throws -> Playlist {
        let json = try await requestJSON(path: "/weapi/v6/playlist/detail", parameters: ["id": "\(id)", "n": "500", "s": "0"])
        guard let playlist = json["playlist"] as? [String: Any], let name = playlist["name"] as? String else { throw NeteaseAPIError.missingValue("playlist") }
        let cover = Self.neteaseImageURL(playlist["coverImgUrl"] as? String, size: 600) ?? URL(string: "https://music.163.com")!
        let rows = playlist["tracks"] as? [[String: Any]] ?? []
        let songs = rows.compactMap { Self.song(from: $0, fallbackCover: cover) }
        return Playlist(id: id, name: name, coverURL: cover, trackCount: songs.count, songs: songs)
    }

    func fetchDailyRecommendations() async throws -> [Song] {
        let json = try await requestJSON(path: "/weapi/v1/discovery/recommend/songs", parameters: [:])
        return ((json["dailySongs"] as? [[String: Any]]) ?? []).compactMap { Self.song(from: $0) }
    }

    func fetchSongURL(id: Int64, quality: Int = 320000) async throws -> URL {
        try await fetchSongURL(id: id, level: AudioQuality.fromLegacyBitrate(quality)).url
    }

    /// 按所选音质档位取播放地址，拿不到时逐级降级；
    /// 返回实际拿到的档位、码率和格式，供界面展示。
    func fetchSongURL(id: Int64, level preferred: AudioQuality) async throws -> SongURLInfo {
        var lastError: Error = NeteaseAPIError.playbackUnavailable
        for level in preferred.fallbackChain {
            do {
                let json = try await requestJSON(path: "/weapi/song/enhance/player/url/v1",
                                                 parameters: ["ids": "[\(id)]", "level": level.level, "encodeType": level.encodeType])
                guard let row = (json["data"] as? [[String: Any]])?.first,
                      let urlString = row["url"] as? String, !urlString.isEmpty,
                      let url = URL(string: urlString) else {
                    lastError = NeteaseAPIError.playbackUnavailable
                    continue
                }
                let actualLevel = (row["level"] as? String).flatMap(AudioQuality.init(rawValue:)) ?? level
                return SongURLInfo(url: url,
                                   level: actualLevel,
                                   bitrate: Self.intValue(row["br"]) ?? 0,
                                   format: row["type"] as? String ?? "")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    func fetchLyrics(id: Int64) async throws -> [LyricLine] {
        let json = try await requestJSON(path: "/weapi/song/lyric", parameters: ["id": "\(id)", "lv": "-1", "kv": "-1", "tv": "-1"])
        let yrc = ((json["yrc"] as? [String: Any])?["lyric"] as? String)
        let lrc = ((json["lrc"] as? [String: Any])?["lyric"] as? String)
        return LyricParser.parse(yrc: yrc, lrc: lrc)
    }

    func like(id: Int64, liked: Bool) async throws {
        _ = try await requestJSON(path: "/weapi/song/like", parameters: ["trackId": "\(id)", "like": liked ? "true" : "false", "alg": "itembased"])
    }

    func search(keyword: String) async throws -> [Song] {
        let json = try await requestJSON(path: "/weapi/cloudsearch/pc", parameters: ["s": keyword, "type": "1", "offset": "0", "limit": "30"])
        return (((json["result"] as? [String: Any])?["songs"] as? [[String: Any]]) ?? []).compactMap { Self.song(from: $0) }
    }


    // MARK: - 评论 / 私信 / 一起听

    private var csrfToken: String {
        guard let cookie = keychain.readCookie() else { return "" }
        for part in cookie.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces) == "__csrf" {
                return kv[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    func fetchComments(songID: Int64) async throws -> [MusicComment] {
        let json = try await requestJSON(path: "/weapi/v1/resource/comments/R_SO_4_\(songID)",
                                         parameters: ["rid": "R_SO_4_\(songID)", "offset": "0", "total": "true",
                                                      "limit": "30", "csrf_token": csrfToken])
        let hot = (json["hotComments"] as? [[String: Any]]) ?? []
        let latest = (json["comments"] as? [[String: Any]]) ?? []
        var seen = Set<Int64>()
        return (hot + latest).compactMap { row -> MusicComment? in
            guard let id = Self.int64(row["commentId"]), seen.insert(id).inserted else { return nil }
            let user = row["user"] as? [String: Any]
            return MusicComment(id: id,
                                nickname: user?["nickname"] as? String ?? "网易云用户",
                                avatarURL: Self.neteaseImageURL(user?["avatarUrl"] as? String, size: 100),
                                content: row["content"] as? String ?? "",
                                likedCount: Self.intValue(row["likedCount"]) ?? 0,
                                liked: row["liked"] as? Bool ?? false,
                                timeText: row["timeStr"] as? String ?? "",
                                source: .netease)
        }
    }

    func postComment(songID: Int64, content: String) async throws {
        _ = try await requestJSON(path: "/weapi/resource/comments/add",
                                  parameters: ["threadId": "R_SO_4_\(songID)", "content": content,
                                               "commentId": "", "csrf_token": csrfToken])
    }

    func likeComment(songID: Int64, commentID: Int64, liked: Bool) async throws {
        _ = try await requestJSON(path: "/weapi/v1/comment/like",
                                  parameters: ["threadId": "R_SO_4_\(songID)", "commentId": "\(commentID)",
                                               "type": liked ? "1" : "0", "csrf_token": csrfToken])
    }

    private static func parseTogetherInvite(_ text: String) -> (roomID: String, inviterID: Int64?)? {
        // 一起听邀请私信里带 roomId / inviterId（JSON 或链接参数）
        func value(_ key: String) -> String? {
            for pattern in ["\"\(key)\"\\s*:\\s*\"?(\\d+)", "\(key)=(\\d+)"] {
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                   let range = Range(match.range(at: 1), in: text) {
                    return String(text[range])
                }
            }
            return nil
        }
        guard text.contains("一起听") || text.contains("roomId") || text.contains("listentogether"),
              let room = value("roomId") else { return nil }
        return (room, value("inviterId").flatMap(Int64.init))
    }

    private static func messageText(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return raw }
        if let msg = obj["msg"] as? String, !msg.isEmpty { return msg }
        switch Self.intValue(obj["type"]) {
        case 6: return "[一起听邀请]"
        case 1: return "[分享歌曲]"
        case 2: return "[分享歌单]"
        case 3: return "[分享专辑]"
        default: return obj["title"] as? String ?? "[消息]"
        }
    }

    func fetchPrivateConversations() async throws -> [PrivateConversation] {
        let json = try await requestJSON(path: "/weapi/msg/private/users",
                                         parameters: ["offset": "0", "limit": "30", "total": "true", "csrf_token": csrfToken])
        let rows = (json["msgs"] as? [[String: Any]]) ?? []
        return rows.compactMap { row in
            guard let user = row["fromUser"] as? [String: Any],
                  let uid = Self.int64(user["userId"]) else { return nil }
            let raw = row["lastMsg"] as? String ?? ""
            let invite = Self.parseTogetherInvite(raw)
            return PrivateConversation(userID: uid,
                                       nickname: user["nickname"] as? String ?? "网易云用户",
                                       avatarURL: Self.neteaseImageURL(user["avatarUrl"] as? String, size: 100),
                                       lastText: Self.messageText(raw),
                                       unread: Self.intValue(row["newMsgCount"]) ?? 0,
                                       togetherRoomID: invite?.roomID,
                                       togetherInviterID: invite?.inviterID)
        }
    }

    func fetchPrivateHistory(userID: Int64, myID: Int64) async throws -> [PrivateMessage] {
        let json = try await requestJSON(path: "/weapi/msg/private/history",
                                         parameters: ["userId": "\(userID)", "limit": "50", "time": "0", "csrf_token": csrfToken])
        let rows = (json["msgs"] as? [[String: Any]]) ?? []
        return rows.compactMap { row in
            let raw = row["msg"] as? String ?? ""
            let from = row["fromUser"] as? [String: Any]
            let fromID = Self.int64(from?["userId"]) ?? 0
            let invite = Self.parseTogetherInvite(raw)
            let time = (row["time"] as? Double) ?? 0
            let formatter = DateFormatter(); formatter.dateFormat = "MM-dd HH:mm"
            return PrivateMessage(id: Self.int64(row["id"]) ?? Int64(time),
                                  fromMe: fromID == myID,
                                  text: Self.messageText(raw),
                                  timeText: time > 0 ? formatter.string(from: Date(timeIntervalSince1970: time / 1000)) : "",
                                  togetherRoomID: invite?.roomID,
                                  togetherInviterID: invite?.inviterID)
        }.reversed()
    }

    func sendPrivateText(userID: Int64, text: String) async throws {
        _ = try await requestJSON(path: "/weapi/msg/private/send",
                                  parameters: ["type": "text", "userIds": "[\(userID)]", "msg": text,
                                               "csrf_token": csrfToken])
    }

    private func loadSavedCookiesIntoSession() {
        guard let cookie = keychain.readCookie() else { return }
        for part in cookie.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                qrSessionCookies[kv[0].trimmingCharacters(in: .whitespaces)] =
                    kv[1].trimmingCharacters(in: .whitespaces)
            }
        }
    }

    private static func togetherRoom(from json: [String: Any]) -> TogetherRoom? {
        let data = (json["data"] as? [String: Any]) ?? json
        let room = (data["room"] as? [String: Any]) ?? data
        let roomID = (room["roomId"] as? String) ?? Self.int64(room["roomId"]).map(String.init)
            ?? (data["roomId"] as? String) ?? Self.int64(data["roomId"]).map(String.init)
        guard let roomID, roomID != "0" else { return nil }
        let members = ((room["users"] as? [[String: Any]]) ?? (data["users"] as? [[String: Any]]) ?? [])
            .compactMap { $0["nickname"] as? String }
        let song = (room["currentSong"] as? [String: Any])?["name"] as? String ?? ""
        return TogetherRoom(roomID: roomID,
                            inviterID: Self.int64(room["inviterId"]) ?? Self.int64(data["inviterId"]),
                            memberNames: members, currentSongTitle: song)
    }

    func togetherStatus() async throws -> TogetherRoom? {
        loadSavedCookiesIntoSession()
        let json = try await requestEAPIJSON(path: "/api/listen/together/status", parameters: [:])
        return Self.togetherRoom(from: json)
    }

    func togetherCreate() async throws -> TogetherRoom? {
        loadSavedCookiesIntoSession()
        let json = try await requestEAPIJSON(path: "/api/listen/together/room/create",
                                             parameters: ["refer": "inbox_invite"])
        if let room = Self.togetherRoom(from: json) { return room }
        return try await togetherStatus()
    }

    func togetherAccept(roomID: String, inviterID: Int64?) async throws -> TogetherRoom? {
        loadSavedCookiesIntoSession()
        var params: [String: Any] = ["roomId": roomID, "refer": "inbox_invite"]
        if let inviterID { params["inviterId"] = inviterID }
        let json = try await requestEAPIJSON(path: "/api/listen/together/play/invitation/accept", parameters: params)
        if let room = Self.togetherRoom(from: json) { return room }
        return try await togetherStatus()
    }

    func togetherEnd(roomID: String) async throws {
        loadSavedCookiesIntoSession()
        _ = try await requestEAPIJSON(path: "/api/listen/together/end", parameters: ["roomId": roomID])
    }

    func togetherHeartbeat(roomID: String) async {
        loadSavedCookiesIntoSession()
        _ = try? await requestEAPIJSON(path: "/api/listen/together/heartbeat", parameters: ["roomId": roomID])
    }

    /// eapi request used by the current QR login flow. `allowedCodes`
    /// lists the business codes that count as success; pass nil to return
    /// every code to the caller (QR polling needs 800-803 and the
    /// risk-control codes).
    private func requestEAPIJSON(path: String, parameters: [String: Any], allowedCodes: Set<Int>? = [200]) async throws -> [String: Any] {
        let header: [String: String] = [
            "osver": "Microsoft-Windows-10-Professional-build-19045-64bit",
            "deviceId": qrDeviceID,
            "os": "pc",
            "appver": "3.1.17.204416",
            "versioncode": "140",
            "mobilename": "",
            "buildver": "\(Int(Date().timeIntervalSince1970))",
            "resolution": "1920x1080",
            "__csrf": qrSessionCookies["__csrf"] ?? "",
            "channel": "netease",
            "requestId": "\(Int(Date().timeIntervalSince1970 * 1000))_\(String(format: "%04d", Int.random(in: 0..<1000)))"
        ]
        var payload = parameters
        payload["e_r"] = false
        var payloadHeader = header
        if let nmtid = qrSessionCookies["NMTID"] { payloadHeader["NMTID"] = nmtid }
        payload["header"] = payloadHeader

        guard let url = URL(string: "https://interfacepc.music.163.com/eapi/" + String(path.dropFirst("/api/".count))) else {
            throw NeteaseAPIError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("NeteaseMusic 9.0.90/5038 (iPhone; iOS 16.2; zh_CN)", forHTTPHeaderField: "User-Agent")
        var cookieParts = payloadHeader.map { "\($0.key)=\(Self.percentEncode($0.value))" }
        for (name, value) in qrSessionCookies where payloadHeader[name] == nil {
            cookieParts.append("\(name)=\(Self.percentEncode(value))")
        }
        request.setValue(cookieParts.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        request.httpBody = try EAPIEncoder.formBody(uri: path, payload: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NeteaseAPIError.invalidResponse }
        // Keep the session cookies (NMTID on unikey, MUSIC_U on success)
        // so the next poll / the saved login cookie can use them.
        var headerFields: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { headerFields[name] = value }
        }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url) {
            qrSessionCookies[cookie.name] = cookie.value
        }
        guard (200...299).contains(http.statusCode) else { throw NeteaseAPIError.server(code: http.statusCode, message: "HTTP error") }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw NeteaseAPIError.invalidResponse }
        if let allowedCodes, let code = object["code"] as? Int, !allowedCodes.contains(code) {
            throw NeteaseAPIError.server(code: code, message: (object["message"] as? String) ?? (object["msg"] as? String) ?? "未知错误")
        }
        return object
    }

    private static func percentEncode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func requestJSON(path: String, parameters: [String: String]) async throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw NeteaseAPIError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        if let cookie = keychain.readCookie() { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        request.httpBody = try WeAPIEncoder.formBody(parameters)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NeteaseAPIError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw NeteaseAPIError.server(code: http.statusCode, message: "HTTP error") }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw NeteaseAPIError.invalidResponse }
        if let code = object["code"] as? Int, ![200, 800, 801, 802, 803].contains(code) {
            throw NeteaseAPIError.server(code: code, message: (object["message"] as? String) ?? (object["msg"] as? String) ?? "未知错误")
        }
        return object
    }

    private static func song(from row: [String: Any], fallbackCover: URL? = nil) -> Song? {
        guard let id = int64(row["id"]), let title = row["name"] as? String else { return nil }
        let artistRows = (row["ar"] as? [[String: Any]]) ?? (row["artists"] as? [[String: Any]]) ?? []
        let artists = artistRows.compactMap { $0["name"] as? String }.joined(separator: " · ")
        let albumRow = (row["al"] as? [String: Any]) ?? (row["album"] as? [String: Any])
        let album = albumRow?["name"] as? String ?? ""
        let cover = neteaseImageURL(albumRow?["picUrl"] as? String, size: 600)
            ?? neteaseImageURL(row["picUrl"] as? String, size: 600)
            ?? fallbackCover
            ?? URL(string: "https://music.163.com")!
        let durationValue = (row["dt"] as? Double) ?? (row["duration"] as? Double)
            ?? (row["dt"] as? Int).map(Double.init) ?? 180000
        return Song(id: id, title: title, artist: artists, album: album, coverURL: cover,
                    duration: durationValue / 1000, liked: false, playable: true)
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? Int64 { return number }
        if let number = value as? Int { return Int64(number) }
        if let string = value as? String { return Int64(string) }
        return nil
    }
}

/// Implements the eapi parameter encryption: AES-128-ECB over
/// `uri-36cd479b6b5-json-36cd479b6b5-md5`, hex encoded.
private enum EAPIEncoder {
    private static let key = Data("e82ckenh8dichen8".utf8)

    static func formBody(uri: String, payload: [String: Any]) throws -> Data {
        let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        guard let json = String(data: jsonData, encoding: .utf8) else { throw NeteaseAPIError.invalidResponse }
        let digest = Insecure.MD5.hash(data: Data("nobody\(uri)use\(json)md5forencrypt".utf8))
            .map { String(format: "%02x", $0) }.joined()
        let plain = Data("\(uri)-36cd479b6b5-\(json)-36cd479b6b5-\(digest)".utf8)
        let encrypted = try aesECB(plain)
        let params = encrypted.map { String(format: "%02X", $0) }.joined()
        return Data("params=\(params)".utf8)
    }

    private static func aesECB(_ data: Data) throws -> Data {
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status: CCCryptorStatus = key.withUnsafeBytes { keyBytes in
            data.withUnsafeBytes { dataBytes in
                output.withUnsafeMutableBytes { outputBytes in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
                            keyBytes.baseAddress, kCCKeySizeAES128, nil,
                            dataBytes.baseAddress, data.count, outputBytes.baseAddress, outputBytes.count, &outputLength)
                }
            }
        }
        guard status == kCCSuccess else { throw NeteaseAPIError.server(code: Int(status), message: "AES 参数加密失败") }
        return Data(output.prefix(outputLength))
    }
}

/// Implements the two AES-128-CBC passes plus the reversed-secret modular RSA used by weapi.
private enum WeAPIEncoder {
    private static let nonce = Data("0CoJUm6Qyw8W8jud".utf8)
    private static let iv = Data("0102030405060708".utf8)
    private static let modulusHex = "00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7"
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    static func formBody(_ parameters: [String: String]) throws -> Data {
        let jsonData = try JSONSerialization.data(withJSONObject: parameters, options: [.sortedKeys])
        guard let json = String(data: jsonData, encoding: .utf8) else { throw NeteaseAPIError.invalidResponse }
        let secret = randomSecret()
        let first = try aesCBC(Data(json.utf8), key: nonce)
        let second = try aesCBC(first.base64EncodedData(), key: Data(secret.utf8))
        let params = second.base64EncodedString()
        let encryptedSecret = RSA1024.encryptReversedSecret(secret, modulusHex: modulusHex)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let p = params.addingPercentEncoding(withAllowedCharacters: allowed) ?? params
        let s = encryptedSecret.addingPercentEncoding(withAllowedCharacters: allowed) ?? encryptedSecret
        return Data("params=\(p)&encSecKey=\(s)".utf8)
    }

    private static func randomSecret() -> String {
        String((0..<16).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
    }

    private static func aesCBC(_ data: Data, key: Data) throws -> Data {
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status: CCCryptorStatus = key.withUnsafeBytes { keyBytes in
            iv.withUnsafeBytes { ivBytes in
                data.withUnsafeBytes { dataBytes in
                    output.withUnsafeMutableBytes { outputBytes in
                        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                keyBytes.baseAddress, kCCKeySizeAES128, ivBytes.baseAddress,
                                dataBytes.baseAddress, data.count, outputBytes.baseAddress, outputBytes.count, &outputLength)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw NeteaseAPIError.server(code: Int(status), message: "AES 参数加密失败") }
        return Data(output.prefix(outputLength))
    }
}

/// Small fixed-width unsigned integer used for the 1024-bit RSA public modular exponentiation.
private enum RSA1024 {
    private static let words = 32

    static func encryptReversedSecret(_ secret: String, modulusHex: String) -> String {
        let reversed = Data(String(secret.reversed()).utf8)
        let modulusData = hexData(String(modulusHex.drop(while: { $0 == "0" })))
        let modulus = BigUInt1024(bigEndian: modulusData)
        let input = BigUInt1024(bigEndian: reversed)
        let powered = modularPower(input, exponent: 65537, modulus: modulus)
        return powered.bigEndianData().map { String(format: "%02x", $0) }.joined()
    }

    private static func modularPower(_ base: BigUInt1024, exponent: Int, modulus: BigUInt1024) -> BigUInt1024 {
        var result = BigUInt1024.one
        var factor = base
        var power = exponent
        while power > 0 {
            if power & 1 == 1 { result = multiplyModulo(result, factor, modulus: modulus) }
            power >>= 1
            if power > 0 { factor = multiplyModulo(factor, factor, modulus: modulus) }
        }
        return result
    }

    private static func multiplyModulo(_ lhs: BigUInt1024, _ rhs: BigUInt1024, modulus: BigUInt1024) -> BigUInt1024 {
        var result = BigUInt1024.zero
        var addend = lhs
        for word in rhs.limbs {
            var bits = word
            for _ in 0..<32 {
                if bits & 1 == 1 { result = addModulo(result, addend, modulus: modulus) }
                bits >>= 1
                addend = addModulo(addend, addend, modulus: modulus)
            }
        }
        return result
    }

    private static func addModulo(_ lhs: BigUInt1024, _ rhs: BigUInt1024, modulus: BigUInt1024) -> BigUInt1024 {
        let modulusMinusRhs = subtract(modulus, rhs)
        if !less(lhs, modulusMinusRhs) { return subtract(lhs, modulusMinusRhs) }
        var output = [UInt32](repeating: 0, count: words)
        var carry: UInt64 = 0
        for index in 0..<words {
            let sum = UInt64(lhs.limbs[index]) + UInt64(rhs.limbs[index]) + carry
            output[index] = UInt32(truncatingIfNeeded: sum)
            carry = sum >> 32
        }
        return BigUInt1024(limbs: output)
    }

    private static func subtract(_ lhs: BigUInt1024, _ rhs: BigUInt1024) -> BigUInt1024 {
        var output = [UInt32](repeating: 0, count: words)
        var borrow: Int64 = 0
        for index in 0..<words {
            let value = Int64(lhs.limbs[index]) - Int64(rhs.limbs[index]) - borrow
            if value < 0 {
                output[index] = UInt32(value + (1 << 32))
                borrow = 1
            } else {
                output[index] = UInt32(value)
                borrow = 0
            }
        }
        return BigUInt1024(limbs: output)
    }

    private static func less(_ lhs: BigUInt1024, _ rhs: BigUInt1024) -> Bool {
        for index in stride(from: words - 1, through: 0, by: -1) {
            if lhs.limbs[index] != rhs.limbs[index] { return lhs.limbs[index] < rhs.limbs[index] }
        }
        return false
    }

    private static func hexData(_ hex: String) -> Data {
        var output = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            guard let byte = UInt8(hex[index..<next], radix: 16) else { break }
            output.append(byte)
            index = next
        }
        return output
    }
}

private struct BigUInt1024 {
    static let zero = BigUInt1024(limbs: [UInt32](repeating: 0, count: 32))
    static let one = BigUInt1024(limbs: [1] + [UInt32](repeating: 0, count: 31))
    let limbs: [UInt32]

    init(limbs: [UInt32]) { self.limbs = Array(limbs.prefix(32)) + [UInt32](repeating: 0, count: max(0, 32 - limbs.count)) }

    init(bigEndian data: Data) {
        let bytes = Array(data.suffix(128))
        var words = [UInt32](repeating: 0, count: 32)
        for (offset, byte) in bytes.reversed().enumerated() {
            words[offset / 4] |= UInt32(byte) << UInt32((offset % 4) * 8)
        }
        limbs = words
    }

    func bigEndianData() -> [UInt8] {
        (0..<128).map { offset in
            let byteIndex = 127 - offset
            return UInt8(truncatingIfNeeded: limbs[byteIndex / 4] >> UInt32((byteIndex % 4) * 8))
        }
    }
}
