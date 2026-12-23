import AVFoundation
import Foundation

/// 本地音频文件的标签读取：标题、艺人、专辑、时长与内嵌封面。
enum MediaAudioMetadata {
    struct Info: Sendable {
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?
        var artworkData: Data?

        var hasContent: Bool {
            title != nil || artist != nil || album != nil || duration != nil || artworkData != nil
        }
    }

    static func load(url: URL) async -> Info {
        var info = Info()
        let asset = AVURLAsset(url: url)

        if let duration = try? await asset.load(.duration) {
            let seconds = duration.seconds
            if seconds.isFinite, seconds > 0 { info.duration = seconds }
        }

        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        for item in metadata {
            guard let key = item.commonKey else { continue }
            switch key {
            case .commonKeyTitle:
                if info.title == nil { info.title = item.stringValue }
            case .commonKeyArtist:
                if info.artist == nil { info.artist = item.stringValue }
            case .commonKeyAlbumName:
                if info.album == nil { info.album = item.stringValue }
            case .commonKeyArtwork:
                if info.artworkData == nil { info.artworkData = item.dataValue }
            default:
                break
            }
        }
        return info
    }
}
