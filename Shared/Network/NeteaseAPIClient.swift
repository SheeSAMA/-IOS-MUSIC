import Foundation
import CommonCrypto

struct NeteaseUser: Codable, Hashable {
    let id: Int64
    let nickname: String
    let avatarURL: URL?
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

    init(session: URLSession = .shared) {
        self.session = session
    }

    func requestQRLoginSession() async throws -> QRLoginSession {
        let keyJSON = try await requestJSON(path: "/weapi/login/qrcode/unikey", parameters: ["type": "1"])
        guard let key = keyJSON["unikey"] as? String else { throw NeteaseAPIError.missingValue("unikey") }
        let qr = URL(string: "https://music.163.com/login?codekey=\(key)")!
        return QRLoginSession(key: key, qrURL: qr)
    }

    /// Codes 801/802/803 represent waiting, scanned and confirmed. A confirmed cookie is persisted on-device.
    func pollQRLogin(key: String) async throws -> (status: Int, cookie: String?) {
        let json = try await requestJSON(path: "/weapi/login/qrcode/client/login", parameters: ["key": key, "type": "1"])
        let status = (json["code"] as? Int) ?? 801
        let cookie = json["cookie"] as? String
        if let cookie, status == 803 { try keychain.saveCookie(cookie) }
        return (status, cookie)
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
        return NeteaseUser(id: id, nickname: nickname, avatarURL: URL(string: profile["avatarUrl"] as? String ?? ""))
    }

    func fetchPlaylists(userID: Int64) async throws -> [Playlist] {
        let json = try await requestJSON(path: "/weapi/user/playlist", parameters: ["uid": "\(userID)", "limit": "100", "offset": "0"])
        guard let rows = json["playlist"] as? [[String: Any]] else { throw NeteaseAPIError.missingValue("playlist") }
        return rows.compactMap { row in
            guard let id = Self.int64(row["id"]), let name = row["name"] as? String else { return nil }
            let cover = URL(string: row["coverImgUrl"] as? String ?? "https://music.163.com")!
            return Playlist(id: id, name: name, coverURL: cover, trackCount: row["trackCount"] as? Int ?? 0, songs: [])
        }
    }

    func fetchPlaylistDetail(id: Int64) async throws -> Playlist {
        let json = try await requestJSON(path: "/weapi/v6/playlist/detail", parameters: ["id": "\(id)", "n": "500", "s": "0"])
        guard let playlist = json["playlist"] as? [String: Any], let name = playlist["name"] as? String else { throw NeteaseAPIError.missingValue("playlist") }
        let cover = URL(string: playlist["coverImgUrl"] as? String ?? "https://music.163.com")!
        let rows = playlist["tracks"] as? [[String: Any]] ?? []
        let songs = rows.compactMap(Self.song(from:))
        return Playlist(id: id, name: name, coverURL: cover, trackCount: songs.count, songs: songs)
    }

    func fetchDailyRecommendations() async throws -> [Song] {
        let json = try await requestJSON(path: "/weapi/v1/discovery/recommend/songs", parameters: [:])
        return ((json["dailySongs"] as? [[String: Any]]) ?? []).compactMap(Self.song(from:))
    }

    func fetchSongURL(id: Int64, quality: Int = 320000) async throws -> URL {
        let level = quality >= 999000 ? "lossless" : (quality >= 320000 ? "exhigh" : "standard")
        let json = try await requestJSON(path: "/weapi/song/enhance/player/url/v1", parameters: ["ids": "[\(id)]", "level": level, "encodeType": "mp3"])
        guard let row = (json["data"] as? [[String: Any]])?.first,
              let urlString = row["url"] as? String, let url = URL(string: urlString) else { throw NeteaseAPIError.playbackUnavailable }
        return url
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
        return (((json["result"] as? [String: Any])?["songs"] as? [[String: Any]]) ?? []).compactMap(Self.song(from:))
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
            throw NeteaseAPIError.server(code: code, message: object["msg"] as? String ?? "未知错误")
        }
        return object
    }

    private static func song(from row: [String: Any]) -> Song? {
        guard let id = int64(row["id"]), let title = row["name"] as? String else { return nil }
        let artists = (row["ar"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " · ")
        let album = (row["al"] as? [String: Any])?["name"] as? String ?? ""
        let coverString = (row["al"] as? [String: Any])?["picUrl"] as? String ?? "https://music.163.com"
        let duration = (row["dt"] as? Double ?? (row["dt"] as? Int).map(Double.init) ?? 180000) / 1000
        return Song(id: id, title: title, artist: artists, album: album, coverURL: URL(string: coverString)!, duration: duration, liked: false, playable: true)
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? Int64 { return number }
        if let number = value as? Int { return Int64(number) }
        if let string = value as? String { return Int64(string) }
        return nil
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
