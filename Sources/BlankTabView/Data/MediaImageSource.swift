import Foundation

/// 媒体图片的来源：内置演示资源、本地文件、带鉴权的远程地址。
enum MediaImageSource: Hashable, Sendable {
    case asset(String)
    case local(String)
    case remote(String, connectionId: UUID?)

    var cacheKey: String {
        switch self {
        case .asset(let name):
            return "asset::" + name
        case .local(let path):
            return "local::" + path
        case .remote(let url, connectionId: let connectionId):
            return "remote::" + url + "::" + (connectionId?.uuidString ?? "")
        }
    }
}

extension MediaItem {
    /// 海报 / 专辑封面 / 图片本身。
    var primaryImageSource: MediaImageSource? {
        switch kind {
        case .video, .audio:
            if let posterAssetName { return .asset(posterAssetName) }
            if let posterLocalPath { return .local(posterLocalPath) }
            if let posterRemoteURL { return .remote(posterRemoteURL, connectionId: nil) }
            return nil
        case .image:
            if let posterAssetName { return .asset(posterAssetName) }
            if let localPath { return .local(localPath) }
            if let remoteURL { return .remote(remoteURL, connectionId: connectionId) }
            return nil
        }
    }

    var backdropImageSource: MediaImageSource? {
        if let backdropAssetName { return .asset(backdropAssetName) }
        if let backdropLocalPath { return .local(backdropLocalPath) }
        if let backdropRemoteURL { return .remote(backdropRemoteURL, connectionId: nil) }
        return primaryImageSource
    }
}
