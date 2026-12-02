import Foundation
import UIKit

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

    // MARK: - 取图（全 App 唯一入口）

    /// 本地已落盘的原图：`remote` 是图片直链时按地址换算文件名，本身是本地路径时直接读。
    static func localImage(for remote: String) -> UIImage? {
        let key = RemoteImageLoader.normalize(remote)
        guard !key.isEmpty else { return nil }
        if RemoteImageLoader.isLocalPath(key) { return UIImage(contentsOfFile: key) }
        guard let existing = existingPath(for: key) else { return nil }
        return UIImage(contentsOfFile: existing)
    }

    /// 卡片 / 格子 / 详情弹窗共用这一个入口：
    /// 本地已有原图就直接读，同一张图不会再下一份；没有才下载，并把下载到的**原始字节**
    /// 原样落盘（不缩放、不二次压缩），之后弹窗读到的和格子里是同一个文件。
    static func image(for remote: String) async -> UIImage? {
        let key = RemoteImageLoader.normalize(remote)
        guard !key.isEmpty else { return nil }
        if let local = localImage(for: key) { return local }
        if RemoteImageLoader.isLocalPath(key) { return nil }
        guard let data = await RemoteImageLoader.data(for: key, forceRefresh: true) else { return nil }
        _ = save(data, for: key)
        return UIImage(data: data)
    }
}
