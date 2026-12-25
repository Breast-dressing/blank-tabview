import Foundation

/// Public guest access through NeoMusic's original Netease transport and
/// clients. The app intentionally supplies no NeteaseCredential: account
/// login, playlists writes and downloads stay outside this integration.
enum NeoMusicOnlineService {
    private static let transport = NeteaseAccountClient()
    private static let musicClient = NeteaseMusicClient(transport: transport)
    private static let searchClient = NeteaseSearchClient(transport: transport)

    static func recommendedPlaylists(limit: Int) async throws -> [MusicPlaylist] {
        let playlists = try await musicClient.homeRecommendations(credential: nil)
        return playlists.prefix(limit).map { playlist($0) }
    }

    static func newSongs(limit: Int) async throws -> [MusicTrack] {
        let songs = try await musicClient.newSongs(credential: nil, limit: limit)
        return songs.prefix(limit).map(track)
    }

    static func searchSongs(query: String, limit: Int) async throws -> [MusicTrack] {
        let page = try await searchClient.search(query, kind: .song, credential: nil)
        let resources = page.groups.first(where: { $0.kind == .song })?.items ?? []
        return resources.compactMap(\.song).prefix(limit).map(track)
    }

    static func searchPlaylists(query: String, limit: Int) async throws -> [MusicPlaylist] {
        let page = try await searchClient.search(query, kind: .playlist, credential: nil)
        let resources = page.groups.first(where: { $0.kind == .playlist })?.items ?? []
        return resources.prefix(limit).map { resource in
            MusicPlaylist.online(
                id: resource.resourceID,
                title: resource.title,
                creator: resource.subtitle,
                artworkURL: resource.artworkURL?.absoluteString,
                trackCount: resource.playlistTrackCount ?? 0
            )
        }
    }

    static func playlistDetail(id: Int64) async throws -> MusicPlaylist {
        let detail = try await musicClient.detail(id: id, credential: nil, trackLimit: 1000)
        return playlist(detail.playlist, tracks: detail.songs.map(track))
    }

    static func lyrics(songID: Int64) async throws -> MusicLyrics {
        let lyrics = try await musicClient.lyrics(id: songID, credential: nil)
        guard !lyrics.original.isEmpty else { return .empty }
        return MusicLyricsParser.parse(
            original: lyrics.original,
            translation: lyrics.translation,
            source: "网易云音乐"
        )
    }

    static func streamURL(songID: Int64) async throws -> URL {
        let stream = try await musicClient.stream(id: songID, quality: .high, credential: nil)
        return stream.url
    }

    // MARK: - Mapping to the app's music models

    private static func playlist(
        _ playlist: NeteaseMusicPlaylist,
        tracks: [MusicTrack] = []
    ) -> MusicPlaylist {
        MusicPlaylist.online(
            id: playlist.id,
            title: playlist.title,
            creator: playlist.creator,
            detail: playlist.description,
            artworkURL: playlist.artworkURL?.absoluteString,
            trackCount: playlist.trackCount,
            tracks: tracks
        )
    }

    private static func track(_ song: NeteaseMusicSong) -> MusicTrack {
        MusicTrack.online(
            id: song.id,
            title: song.title,
            artist: song.artist,
            album: song.album,
            duration: song.duration,
            artworkURL: song.artworkURL?.absoluteString,
            fee: nil
        )
    }
}
