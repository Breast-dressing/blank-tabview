import Foundation
import UIKit

/// 媒体库持久化：连接列表与扫描索引存到 Application Support，图片与凭据分别走磁盘缓存 / Keychain。
enum MediaLibraryStore {
    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MediaLibrary", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static var fileURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private static var watchProgressURL: URL {
        directory.appendingPathComponent("watch-progress.json")
    }

    static func load() -> MediaLibraryData {
        guard let data = try? Data(contentsOf: fileURL) else { return MediaLibraryData() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(MediaLibraryData.self, from: data)) ?? MediaLibraryData()
    }

    static func save(_ library: MediaLibraryData) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(library) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func loadWatchProgress() -> [String: MediaWatchProgress] {
        guard let data = try? Data(contentsOf: watchProgressURL) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: MediaWatchProgress].self, from: data)) ?? [:]
    }

    static func saveWatchProgress(_ progress: [String: MediaWatchProgress]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(progress) else { return }
        try? data.write(to: watchProgressURL, options: .atomic)
    }
}

/// 媒体图片缓存：远程图片按 URL 哈希落盘，内存里再放一份缩略图。
enum MediaImageStore {
    private static let cache = NSCache<NSString, UIImage>()
    private static let lock = NSLock()

    private static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MediaImages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func fileName(for key: String) -> String {
        var hash: UInt64 = 5381
        for byte in key.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return "\(String(hash, radix: 16))-\(String(key.utf8.count, radix: 16)).img"
    }

    private static func diskURL(for key: String) -> URL {
        directory.appendingPathComponent(fileName(for: key))
    }

    static func cachedImage(for source: MediaImageSource) -> UIImage? {
        if let hit = cache.object(forKey: source.cacheKey as NSString) { return hit }
        if let local = localImage(for: source) {
            cache.setObject(local, forKey: source.cacheKey as NSString)
            return local
        }
        return nil
    }

    static func image(for source: MediaImageSource) async -> UIImage? {
        if let hit = cachedImage(for: source) { return hit }
        switch source {
        case .asset, .local:
            return nil
        case .remote(let urlString, connectionId: let connectionId):
            let key = MediaImageSource.remote(urlString, connectionId: connectionId).cacheKey
            let disk = diskURL(for: key)
            if let data = try? Data(contentsOf: disk), let image = UIImage(data: data) {
                let thumb = image.preparingThumbnail(of: CGSize(width: 1000, height: 1000)) ?? image
                cache.setObject(thumb, forKey: key as NSString)
                return thumb
            }
            guard let url = URL(string: urlString) else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("BlankTabView/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            for (field, value) in MediaCredentialStore.authorizationHeaders(for: connectionId) {
                request.setValue(value, forHTTPHeaderField: field)
            }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                  let image = UIImage(data: data) else { return nil }
            try? data.write(to: disk, options: .atomic)
            let thumb = image.preparingThumbnail(of: CGSize(width: 1000, height: 1000)) ?? image
            cache.setObject(thumb, forKey: key as NSString)
            return thumb
        }
    }

    /// 本地音频封面等非 URL 图片保存。
    static func saveArtwork(_ data: Data, id: String) -> String? {
        let key = "artwork::" + id
        let url = diskURL(for: key)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        if let image = UIImage(data: data) {
            let thumb = image.preparingThumbnail(of: CGSize(width: 1000, height: 1000)) ?? image
            cache.setObject(thumb, forKey: key as NSString)
        }
        return url.path
    }

    private static func localImage(for source: MediaImageSource) -> UIImage? {
        switch source {
        case .asset(let name):
            return UIImage(named: name)
        case .local(let path):
            return UIImage(contentsOfFile: path)
        case .remote:
            return nil
        }
    }
}
