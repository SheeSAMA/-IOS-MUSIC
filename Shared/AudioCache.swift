import Foundation

actor AudioCache {
    static let shared = AudioCache()
    private let fileManager = FileManager.default
    private let maximumBytes: Int64 = 500 * 1024 * 1024
    private var root: URL {
        let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fileManager.temporaryDirectory
        return base.appendingPathComponent("LyricsIsland/Audio", isDirectory: true)
    }
    private var lyricRoot: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fileManager.temporaryDirectory
        return base.appendingPathComponent("LyricsIsland/Lyrics", isDirectory: true)
    }

    func audioURL(for songID: Int64, quality: AudioQuality) -> URL? {
        guard let files = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return nil }
        return files.first { $0.lastPathComponent.hasPrefix("\(songID)-\(quality.level)-") }
    }

    func lyricLines(for songID: Int64) -> [LyricLine]? {
        let url = lyricRoot.appendingPathComponent("\(songID).json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([LyricLine].self, from: data)
    }

    func saveLyrics(_ lines: [LyricLine], for songID: Int64) {
        guard !lines.isEmpty, let data = try? JSONEncoder().encode(lines) else { return }
        do {
            try fileManager.createDirectory(at: lyricRoot, withIntermediateDirectories: true)
            try data.write(to: lyricRoot.appendingPathComponent("\(songID).json"), options: .atomic)
        } catch { }
    }

    func cacheAudio(from remoteURL: URL, for songID: Int64, quality: AudioQuality) async {
        do {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            let (temporaryURL, response) = try await URLSession.shared.download(from: remoteURL)
            if let response = response as? HTTPURLResponse, !(200...299).contains(response.statusCode) { return }
            let ext = remoteURL.pathExtension.isEmpty ? "audio" : remoteURL.pathExtension
            let destination = root.appendingPathComponent("\(songID)-\(quality.level)-\(Int(Date().timeIntervalSince1970)).\(ext)")
            if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
            try fileManager.moveItem(at: temporaryURL, to: destination)
            try trimCache()
        } catch { }
    }

    func summary() -> (count: Int, bytes: Int64) {
        guard let files = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return (0, 0) }
        let sizes = files.compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.map(Int64.init)
        return (files.count, sizes.reduce(0, +))
    }

    func clear() {
        try? fileManager.removeItem(at: root)
    }

    private func trimCache() throws {
        let files = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
            .map { url -> (URL, Int64, Date) in
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                return (url, Int64(values?.fileSize ?? 0), values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.2 < $1.2 }
        var total = files.reduce(Int64(0)) { $0 + $1.1 }
        for (url, size, _) in files where total > maximumBytes {
            try? fileManager.removeItem(at: url)
            total -= size
        }
    }
}
