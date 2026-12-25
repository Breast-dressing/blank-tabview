// Adapted from NeoMusic's original NeteaseSearchClient (GPL-3.0).
// Public song/playlist/album/artist search retained; account stores omitted.
import Foundation

enum NeteaseSearchKind: Int, Codable, CaseIterable, Sendable {
    case combined = 1018
    case song = 1
    case artist = 100
    case album = 10
    case playlist = 1000
}

struct NeteaseSearchResource: Codable, Sendable, Identifiable {
    let kind: NeteaseSearchKind
    let resourceID: Int64
    let title: String
    let subtitle: String
    let artworkURL: URL?
    var song: NeteaseMusicSong?
    var playlistTrackCount: Int?

    var id: String { "\(kind.rawValue):\(resourceID)" }

    init(
        kind: NeteaseSearchKind,
        resourceID: Int64,
        title: String,
        subtitle: String,
        artworkURL: URL?,
        song: NeteaseMusicSong? = nil,
        playlistTrackCount: Int? = nil
    ) {
        self.kind = kind
        self.resourceID = resourceID
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.song = song
        self.playlistTrackCount = playlistTrackCount
    }
}

struct NeteaseSearchGroup: Codable, Sendable {
    let kind: NeteaseSearchKind
    var items: [NeteaseSearchResource]
    var hasMore: Bool
}

struct NeteaseSearchPage: Codable, Sendable {
    var groups: [NeteaseSearchGroup]
    let nextOffset: Int
    var hasMore: Bool
}

final class NeteaseSearchClient: Sendable {
    let transport: NeteaseAccountClient

    init(transport: NeteaseAccountClient = .init()) {
        self.transport = transport
    }

    func search(
        _ query: String,
        kind: NeteaseSearchKind,
        offset: Int = 0,
        credential: NeteaseCredential?
    ) async throws -> NeteaseSearchPage {
        let data = try await transport.request(
            path: "/api/search/get",
            fields: ["s": query, "type": kind.rawValue, "limit": 30, "offset": offset],
            credential: credential,
            profile: .search,
            retryTLS: true
        )
        var page = try Self.parse(data, kind: kind, offset: offset)
        let songs = page.groups.flatMap(\.items).compactMap(\.song)
        let missing = songs.filter { $0.artworkURL == nil || $0.duration <= 0 }.map(\.id)
        if !missing.isEmpty {
            do {
                let details = try await NeteaseMusicClient(transport: transport).songs(
                    ids: Array(Set(missing)).sorted(),
                    credential: credential
                )
                let lookup = Dictionary(details.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for group in page.groups.indices {
                    for index in page.groups[group].items.indices {
                        let old = page.groups[group].items[index]
                        if old.kind == .song, let song = lookup[old.resourceID] {
                            page.groups[group].items[index] = Self.resource(song)
                        }
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
            }
        }
        return page
    }

    static func parse(_ data: Data, kind: NeteaseSearchKind, offset: Int) throws -> NeteaseSearchPage {
        struct Response: Decodable { let code: Int; let result: Result? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == 200 else { throw NeteaseAccountError.server(response.code) }
        guard let result = response.result else {
            return .init(groups: [], nextOffset: offset, hasMore: false)
        }
        if kind == .combined {
            var seen = Set<NeteaseSearchKind>()
            let groups = (result.order ?? []).compactMap { key -> NeteaseSearchGroup? in
                let group: NeteaseSearchGroup?
                switch key {
                case "song":
                    group = result.song.map {
                        .init(kind: .song, items: unique(($0.songs ?? []).map(\.resource)), hasMore: $0.more == true)
                    }
                case "artist":
                    group = result.artist.map {
                        .init(kind: .artist, items: unique(($0.artists ?? []).map(\.resource)), hasMore: $0.more == true)
                    }
                case "album":
                    group = result.album.map {
                        .init(kind: .album, items: unique(($0.albums ?? []).map(\.resource)), hasMore: $0.more == true)
                    }
                case "playList":
                    group = result.playList.map {
                        .init(kind: .playlist, items: unique(($0.playLists ?? []).map(\.resource)), hasMore: $0.more == true)
                    }
                default:
                    group = nil
                }
                guard let group, !group.items.isEmpty, seen.insert(group.kind).inserted else { return nil }
                return group
            }
            return .init(groups: groups, nextOffset: 0, hasMore: false)
        }
        let raw: [NeteaseSearchResource]
        let count: Int?
        switch kind {
        case .song:
            raw = (result.songs ?? []).map(\.resource)
            count = result.songCount
        case .artist:
            raw = (result.artists ?? []).map(\.resource)
            count = result.artistCount
        case .album:
            raw = (result.albums ?? []).map(\.resource)
            count = result.albumCount
        case .playlist:
            raw = (result.playlists ?? []).map(\.resource)
            count = result.playlistCount
        case .combined:
            raw = []
            count = nil
        }
        let next = offset + raw.count
        let more = !raw.isEmpty && (result.hasMore ?? count.map { next < $0 } ?? (raw.count == 30))
        return .init(
            groups: [.init(kind: kind, items: unique(raw), hasMore: more)],
            nextOffset: next,
            hasMore: more
        )
    }

    static func resource(_ song: NeteaseMusicSong) -> NeteaseSearchResource {
        .init(
            kind: .song,
            resourceID: song.id,
            title: song.title,
            subtitle: song.artist,
            artworkURL: song.artworkURL,
            song: song
        )
    }

    private static func unique(_ values: [NeteaseSearchResource]) -> [NeteaseSearchResource] {
        var seen = Set<String>()
        return values.filter { $0.resourceID > 0 && seen.insert($0.id).inserted }
    }

    private struct Result: Decodable {
        struct Group: Decodable {
            let songs: [Song]?
            let artists: [Artist]?
            let albums: [Album]?
            let playLists: [Playlist]?
            let more: Bool?
        }
        let order: [String]?
        let song: Group?
        let artist: Group?
        let album: Group?
        let playList: Group?
        let songs: [Song]?
        let artists: [Artist]?
        let albums: [Album]?
        let playlists: [Playlist]?
        let songCount: Int?
        let artistCount: Int?
        let albumCount: Int?
        let playlistCount: Int?
        let hasMore: Bool?
    }

    private typealias Artist = NeteaseSongPayload.Search.Artist
    private typealias Album = NeteaseSongPayload.Search.Album
    private typealias Song = NeteaseSongPayload.Search

    private struct Playlist: Decodable {
        struct Creator: Decodable { let nickname: String }
        let id: Int64
        let name: String
        let coverImgUrl: String?
        let creator: Creator?
        let trackCount: Int?

        var resource: NeteaseSearchResource {
            .init(
                kind: .playlist,
                resourceID: id,
                title: name,
                subtitle: creator?.nickname ?? "",
                artworkURL: NeteaseMusicClient.url(coverImgUrl),
                playlistTrackCount: trackCount
            )
        }
    }
}

private extension NeteaseSongPayload.Search {
    var resource: NeteaseSearchResource { NeteaseSearchClient.resource(model) }
}

private extension NeteaseSongPayload.Search.Artist {
    var resource: NeteaseSearchResource {
        .init(
            kind: .artist,
            resourceID: id,
            title: name,
            subtitle: "艺人",
            artworkURL: reference.artworkURL
        )
    }
}

private extension NeteaseSongPayload.Search.Album {
    var resource: NeteaseSearchResource {
        .init(
            kind: .album,
            resourceID: id,
            title: name,
            subtitle: artists?.map(\.name).joined(separator: " / ") ?? artist?.name ?? "",
            artworkURL: NeteaseMusicClient.url(picUrl)
        )
    }
}
