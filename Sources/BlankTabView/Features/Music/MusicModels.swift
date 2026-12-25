import Foundation

/// 一首音乐：既可以是「时光媒体库」扫描到的本地 / WebDAV 曲目，也可以是网易云在线歌曲。
struct MusicTrack: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artworkURL: String?
    var onlineID: Int64?
    var fee: Int?
    var localItem: MediaItem?
    var qualityLabel: String?

    var isLocal: Bool { localItem != nil }
    var isOnline: Bool { localItem == nil && onlineID != nil }

    var artworkSource: MediaImageSource? {
        if let item = localItem, let source = item.primaryImageSource {
            return source
        }
        if let artworkURL, !artworkURL.isEmpty {
            return .remote(artworkURL, connectionId: nil)
        }
        return nil
    }

    var accessLabel: String {
        if isLocal { return "本地" }
        if let fee, fee == 0 { return "在线" }
        if fee == 1 || fee == 4 { return "VIP" }
        return "在线"
    }

    static func local(_ item: MediaItem) -> MusicTrack {
        let ext = URL(fileURLWithPath: item.path).pathExtension.lowercased()
        let lossless = ["flac", "wav", "aiff", "aif", "alac", "ape"].contains(ext)
        return MusicTrack(
            id: "local:" + item.id,
            title: item.displayTitle,
            artist: item.displayArtist,
            album: item.album?.isEmpty == false ? item.album! : "未知专辑",
            duration: item.duration ?? 0,
            artworkURL: nil,
            onlineID: nil,
            fee: nil,
            localItem: item,
            qualityLabel: lossless ? "无损" : "高品质"
        )
    }

    static func online(
        id: Int64,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        artworkURL: String?,
        fee: Int?
    ) -> MusicTrack {
        MusicTrack(
            id: "online:\(id)",
            title: title,
            artist: artist.isEmpty ? "未知艺术家" : artist,
            album: album.isEmpty ? "未知专辑" : album,
            duration: duration,
            artworkURL: artworkURL,
            onlineID: id,
            fee: fee,
            localItem: nil,
            qualityLabel: fee == 0 ? "标准" : nil
        )
    }
}

/// 歌单（包括在线歌单、用户歌单、喜爱歌曲、本地专辑）。
struct MusicPlaylist: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var creator: String
    var detail: String?
    var artworkURL: String?
    var trackCount: Int
    var tracks: [MusicTrack]
    var onlineID: Int64?
    var isUserCreated: Bool
    var isFavorites: Bool
    var isAlbum: Bool
    var createdAt: Date?

    var isOnline: Bool { onlineID != nil && !isUserCreated && !isAlbum }
    var needsLoading: Bool { isOnline && tracks.isEmpty && trackCount > 0 }

    var artworkSource: MediaImageSource? {
        if let artworkURL, !artworkURL.isEmpty {
            return .remote(artworkURL, connectionId: nil)
        }
        return tracks.first?.artworkSource
    }

    var displaySubtitle: String {
        if let detail, !detail.isEmpty { return detail }
        return creator
    }

    static let favoritesID = "favorites"

    static func favorites(_ tracks: [MusicTrack]) -> MusicPlaylist {
        MusicPlaylist(
            id: favoritesID,
            title: "喜爱歌曲",
            creator: "我的资料库",
            detail: "在播放器或歌曲菜单中点亮的红心",
            artworkURL: nil,
            trackCount: tracks.count,
            tracks: tracks,
            onlineID: nil,
            isUserCreated: false,
            isFavorites: true,
            isAlbum: false,
            createdAt: nil
        )
    }

    static func localAlbum(title: String, artist: String, tracks: [MusicTrack]) -> MusicPlaylist {
        MusicPlaylist(
            id: "album:" + title,
            title: title,
            creator: artist,
            detail: nil,
            artworkURL: nil,
            trackCount: tracks.count,
            tracks: tracks,
            onlineID: nil,
            isUserCreated: false,
            isFavorites: false,
            isAlbum: true,
            createdAt: nil
        )
    }

    static func user(name: String) -> MusicPlaylist {
        MusicPlaylist(
            id: "user:" + UUID().uuidString,
            title: name,
            creator: "我的歌单",
            detail: nil,
            artworkURL: nil,
            trackCount: 0,
            tracks: [],
            onlineID: nil,
            isUserCreated: true,
            isFavorites: false,
            isAlbum: false,
            createdAt: Date()
        )
    }

    static func online(
        id: Int64,
        title: String,
        creator: String,
        detail: String? = nil,
        artworkURL: String?,
        trackCount: Int,
        tracks: [MusicTrack] = []
    ) -> MusicPlaylist {
        MusicPlaylist(
            id: "online:\(id)",
            title: title,
            creator: creator.isEmpty ? "网易云音乐" : creator,
            detail: detail,
            artworkURL: artworkURL,
            trackCount: trackCount,
            tracks: tracks,
            onlineID: id,
            isUserCreated: false,
            isFavorites: false,
            isAlbum: false,
            createdAt: nil
        )
    }
}

enum MusicPlaybackError: LocalizedError {
    case noSource
    case streamUnavailable
    case network(String)

    var errorDescription: String? {
        switch self {
        case .noSource:
            return "这首歌暂时没有可用的音源。"
        case .streamUnavailable:
            return "网易云暂未返回可播放地址；VIP 或版权受限歌曲需要登录后播放。"
        case .network(let detail):
            return "在线播放失败：\(detail)"
        }
    }
}
