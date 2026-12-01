import SwiftUI
import UIKit

/// QQ 图床要 Referer / UA，系统 `AsyncImage` 不带，头像因此会阴默失败。
/// 这里统一走一个带请求头 + 内存缓存的图片加载入口，全 App 只此一套。
/// 落盘缓存的图片在 `pic` / `picUrl` 里存的是本地绝对路径，也从这里读。
enum RemoteImageLoader {
    private static let cache = NSCache<NSString, UIImage>()
    private static let dataCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()
    private static let lock = NSLock()
    private static var tasks: [String: Task<UIImage?, Never>] = [:]

    /// http → https、补全协议头。
    static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        if text.hasPrefix("//") { text = "https:" + text }
        if text.hasPrefix("http://") {
            text = "https://" + String(text.dropFirst("http://".count))
        }
        return text
    }

    /// 本地绝对路径（原图已落盘）与远程地址走同一个入口。
    static func isLocalPath(_ raw: String) -> Bool { raw.hasPrefix("/") }

    static func cached(_ raw: String) -> UIImage? {
        let key = normalize(raw)
        guard !key.isEmpty else { return nil }
        return cache.object(forKey: key as NSString)
    }

    static func image(for raw: String) async -> UIImage? {
        let key = normalize(raw)
        guard !key.isEmpty else { return nil }
        if let hit = cache.object(forKey: key as NSString) { return hit }

        if isLocalPath(key) {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: key)),
                  let image = UIImage(data: data) else { return nil }
            cache.setObject(image, forKey: key as NSString)
            return image
        }

        guard let url = URL(string: key) else { return nil }

        lock.lock()
        if let running = tasks[key] {
            lock.unlock()
            return await running.value
        }
        let task = Task<UIImage?, Never> { () -> UIImage? in
            var request = URLRequest(url: url, timeoutInterval: 20)
            for (field, value) in QqHttp.browserHeaders {
                request.setValue(value, forHTTPHeaderField: field)
            }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                  let image = UIImage(data: data) else { return nil }
            cache.setObject(image, forKey: key as NSString)
            dataCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
            return image
        }
        tasks[key] = task
        lock.unlock()

        let result = await task.value
        lock.lock()
        tasks[key] = nil
        lock.unlock()
        return result
    }

    /// 原图字节（带请求头）：优先内存里已下载的那份，避免同一张图重复请求。
    /// `forceRefresh` 时不读缓存，直接从网络重下一份（用于刷新本地存下的原图）。
    static func data(for raw: String, forceRefresh: Bool = false) async -> Data? {
        let key = normalize(raw)
        guard !key.isEmpty else { return nil }
        if isLocalPath(key) {
            return try? Data(contentsOf: URL(fileURLWithPath: key))
        }
        if !forceRefresh, let hit = dataCache.object(forKey: key as NSString) { return hit as Data }
        guard let url = URL(string: key) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        for (field, value) in QqHttp.browserHeaders {
            request.setValue(value, forHTTPHeaderField: field)
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400,
              let image = UIImage(data: data) else {
            return forceRefresh ? dataCache.object(forKey: key as NSString) as Data? : nil
        }
        cache.setObject(image, forKey: key as NSString)
        dataCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        return data
    }
}
