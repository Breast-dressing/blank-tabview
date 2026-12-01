import Foundation

/// 原图落盘：皮肤 / 奖章的图片按远程地址下载一次，原样保存成本地文件。
/// 之后缓存里存的是本地路径而不是图片直链（直链会过期），展示也直接读本地原图。
enum ImageFileStore {
    private static let folderName = "MedalImages"

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// 文件名由远程地址算出来，同一个地址永远落在同一个文件上。
    static func fileName(for remote: String) -> String {
        let key = RemoteImageLoader.normalize(remote)
        var hash: UInt64 = 5381
        for byte in key.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return "\(String(hash, radix: 16))-\(String(key.utf8.count, radix: 16)).img"
    }

    static func path(for remote: String) -> String {
        directory.appendingPathComponent(fileName(for: remote)).path
    }

    static func existingPath(for remote: String) -> String? {
        let target = path(for: remote)
        return FileManager.default.fileExists(atPath: target) ? target : nil
    }

    static func save(_ data: Data, for remote: String) -> String? {
        let target = path(for: remote)
        do {
            try data.write(to: URL(fileURLWithPath: target), options: .atomic)
            return target
        } catch {
            return nil
        }
    }

    /// 远程地址 → 本地原图路径：已落盘的直接复用（`refresh` 时重新拉一遍覆盖本地原图）。
    static func localize(_ remote: String, refresh: Bool = false) async -> String? {
        let key = RemoteImageLoader.normalize(remote)
        guard !key.isEmpty else { return nil }
        if RemoteImageLoader.isLocalPath(key) { return key }
        let existing = existingPath(for: key)
        if let existing, !refresh { return existing }
        guard let data = await RemoteImageLoader.data(for: key, forceRefresh: refresh) else {
            return existing
        }
        return save(data, for: key) ?? existing
    }

    /// 批量落盘（一次 6 张），返回「远程地址 → 本地路径」。
    static func localize(_ remotes: [String], refresh: Bool = false, limit: Int = 6) async -> [String: String] {
        var result: [String: String] = [:]
        var start = 0
        while start < remotes.count {
            let chunk = Array(remotes[start..<min(start + limit, remotes.count)])
            start += limit
            await withTaskGroup(of: (String, String?).self) { group in
                for remote in chunk {
                    group.addTask { (remote, await localize(remote, refresh: refresh)) }
                }
                for await (remote, path) in group {
                    if let path { result[remote] = path }
                }
            }
        }
        return result
    }
}
