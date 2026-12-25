import Foundation

/// Local audio albums collected from the existing media hub. Shared by the
/// NeoMusic Home quick actions, the original library home and playlist routing.
@MainActor
enum MusicLocalCatalog {
    static func tracks(from hub: MediaHub) -> [MusicTrack] {
        hub.audios.map(MusicTrack.local)
    }

    static func albums(from hub: MediaHub) -> [MusicPlaylist] {
        var order: [String] = []
        var buckets: [String: [MusicTrack]] = [:]
        var latest: [String: Date] = [:]
        for item in hub.audios {
            let key = item.album?.isEmpty == false ? item.album! : "未分类专辑"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(MusicTrack.local(item))
            latest[key] = max(latest[key] ?? .distantPast, item.modifiedAt ?? item.addedAt)
        }
        return order
            .sorted { (latest[$0] ?? .distantPast) > (latest[$1] ?? .distantPast) }
            .map { key in
                let tracks = buckets[key] ?? []
                return MusicPlaylist.localAlbum(
                    title: key,
                    artist: tracks.first?.artist ?? "未知艺术家",
                    tracks: tracks
                )
            }
    }
}
