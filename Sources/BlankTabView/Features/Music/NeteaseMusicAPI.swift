import Foundation

enum MusicOnlineError: LocalizedError {
    case invalidResponse
    case http(Int)
    case noData

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "在线音乐返回了无法解析的数据。"
        case .http(let code):
            return "在线音乐请求失败（HTTP \(code)）。"
        case .noData:
            return "没有找到相关在线内容。"
        }
    }
}

/// 网易云音乐公开接口（免登录）。只读取公开歌单、歌曲、歌词与可播放的免费音源；
/// 账号、付费曲目与歌单写入不在此客户端范围内。
enum NeteaseMusicAPI {
    private static let base = "https://music.163.com"
    private static let headers = [
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148",
        "Referer": "https://music.163.com/"
    ]

    // MARK: - 对外方法

    static func recommendedPlaylists(limit: Int = 12) async throws -> [MusicPlaylist] {
        let data = try await request(path: "/api/personalized/playlist", query: [
            "limit": String(limit)
        ])
        return try decodeRecommendedPlaylists(data)
    }

    static func newSongs(limit: Int = 8) async throws -> [MusicTrack] {
        let data = try await request(path: "/api/personalized/newsong", query: [
            "limit": String(limit)
        ])
        return try decodeNewSongs(data)
    }

    static func searchSongs(query: String, limit: Int = 30) async throws -> [MusicTrack] {
        let data = try await request(path: "/api/search/get/web", query: [
            "s": query, "type": "1", "limit": String(limit), "offset": "0"
        ])
        var tracks = try decodeSearchSongs(data)
        let missing = tracks.filter { $0.artworkURL == nil }.map(\.onlineID).compactMap { $0 }
        if !missing.isEmpty {
            do {
                let enriched = try await songArtwork(ids: missing)
                tracks = tracks.map { track in
                    guard let id = track.onlineID, let artwork = enriched[id] else { return track }
                    var result = track
                    result.artworkURL = artwork
                    return result
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // 封面补全失败不影响搜索与播放。
            }
        }
        return tracks
    }

    static func searchPlaylists(query: String, limit: Int = 20) async throws -> [MusicPlaylist] {
        let data = try await request(path: "/api/search/get/web", query: [
            "s": query, "type": "1000", "limit": String(limit), "offset": "0"
        ])
        return try decodeSearchPlaylists(data)
    }

    static func playlistDetail(id: Int64) async throws -> MusicPlaylist {
        let data = try await request(path: "/api/v6/playlist/detail", query: [
            "id": String(id), "n": "1000", "s": "0"
        ])
        return try decodePlaylistDetail(data)
    }

    static func lyrics(songID: Int64) async throws -> MusicLyrics {
        let data = try await request(path: "/api/song/lyric", query: [
            "id": String(songID), "lv": "1", "kv": "1", "tv": "-1"
        ])
        return try decodeLyrics(data)
    }

    static func streamURL(songID: Int64) async throws -> URL {
        for quality in ["320000", "128000"] {
            let data = try await request(path: "/api/song/enhance/player/url", query: [
                "ids": "[\(songID)]", "br": quality
            ])
            guard let url = try decodeStreamURL(data) else { continue }
            return url
        }
        throw MusicPlaybackError.streamUnavailable
    }

    // MARK: - 网络

    private static func request(path: String, query: [String: String]) async throws -> Data {
        var components = URLComponents(string: base + path)
        components?.queryItems = query
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components?.url else { throw MusicOnlineError.invalidResponse }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "GET"
        headers.forEach { field, value in
            request.setValue(value, forHTTPHeaderField: field)
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw MusicOnlineError.http(http.statusCode)
            }
            return data
        } catch let error as MusicOnlineError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw MusicPlaybackError.network(error.localizedDescription)
        }
    }

    // MARK: - 解码

    static func decodeRecommendedPlaylists(_ data: Data) throws -> [MusicPlaylist] {
        struct Response: Decodable { let result: [Item]? }
        struct Item: Decodable {
            struct Creator: Decodable { let nickname: String? }
            let id: Int64
            let name: String
            let picUrl: String?
            let trackCount: Int?
            let creator: Creator?
        }
        let response = try decode(Response.self, from: data)
        return (response.result ?? []).map { item in
            MusicPlaylist.online(
                id: item.id,
                title: item.name,
                creator: item.creator?.nickname ?? "网易云音乐",
                artworkURL: normalized(item.picUrl),
                trackCount: item.trackCount ?? 0
            )
        }
    }

    static func decodeSearchPlaylists(_ data: Data) throws -> [MusicPlaylist] {
        struct Response: Decodable { let result: Result? }
        struct Result: Decodable { let playlists: [Item]? }
        struct Item: Decodable {
            struct Creator: Decodable { let nickname: String?; let userId: Int64? }
            let id: Int64
            let name: String
            let coverImgUrl: String?
            let trackCount: Int?
            let description: String?
            let creator: Creator?
        }
        let response = try decode(Response.self, from: data)
        return (response.result?.playlists ?? []).map { item in
            MusicPlaylist.online(
                id: item.id,
                title: item.name,
                creator: item.creator?.nickname ?? "网易云音乐",
                detail: cleaned(item.description),
                artworkURL: normalized(item.coverImgUrl),
                trackCount: item.trackCount ?? 0
            )
        }
    }

    static func decodeNewSongs(_ data: Data) throws -> [MusicTrack] {
        struct Response: Decodable { let result: [Item]? }
        struct Item: Decodable { let song: RawSong? }
        let response = try decode(Response.self, from: data)
        return (response.result ?? []).compactMap { $0.song }.compactMap { track(from: $0) }
    }

    static func decodeSearchSongs(_ data: Data) throws -> [MusicTrack] {
        struct Response: Decodable { let result: Result? }
        struct Result: Decodable { let songs: [RawSong]? }
        let response = try decode(Response.self, from: data)
        return (response.result?.songs ?? []).compactMap { track(from: $0) }
    }

    static func decodePlaylistDetail(_ data: Data) throws -> MusicPlaylist {
        struct Response: Decodable { let playlist: RawPlaylist? }
        guard let playlist = try decode(Response.self, from: data).playlist else {
            throw MusicOnlineError.invalidResponse
        }
        let songs = (playlist.tracks ?? []).compactMap { track(from: $0) }
        return MusicPlaylist.online(
            id: playlist.id,
            title: playlist.name,
            creator: playlist.creator?.nickname ?? "网易云音乐",
            detail: cleaned(playlist.description),
            artworkURL: normalized(playlist.coverImgUrl),
            trackCount: playlist.trackCount ?? songs.count,
            tracks: songs
        )
    }

    static func decodeLyrics(_ data: Data) throws -> MusicLyrics {
        struct Response: Decodable {
            struct Body: Decodable { let lyric: String? }
            let lrc: Body?
            let tlyric: Body?
        }
        let response = try decode(Response.self, from: data)
        let original = response.lrc?.lyric ?? ""
        guard !original.isEmpty else { return .empty }
        return MusicLyricsParser.parse(
            original: original,
            translation: response.tlyric?.lyric ?? "",
            source: "网易云音乐"
        )
    }

    static func decodeStreamURL(_ data: Data) throws -> URL? {
        struct Response: Decodable {
            struct Item: Decodable { let url: String?; let br: Int? }
            let data: [Item]?
        }
        let response = try decode(Response.self, from: data)
        guard let raw = response.data?.first?.url, !raw.isEmpty else { return nil }
        return URL(string: normalized(raw) ?? raw)
    }

    private static func songArtwork(ids: [Int64]) async throws -> [Int64: String] {
        let idList = "[" + ids.map(String.init).joined(separator: ",") + "]"
        let data = try await request(path: "/api/song/detail", query: ["ids": idList])
        struct Response: Decodable { let songs: [RawSong]? }
        let response = try decode(Response.self, from: data)
        var result: [Int64: String] = [:]
        for song in response.songs ?? [] {
            if let artwork = normalized(song.album?.picUrl) ?? normalized(song.al?.picUrl) {
                result[song.id] = artwork
            }
        }
        return result
    }

    // MARK: - 原始结构

    private struct RawArtist: Decodable {
        let name: String?
    }

    private struct RawAlbum: Decodable {
        let name: String?
        let picUrl: String?
    }

    private struct RawSong: Decodable {
        let id: Int64
        let name: String?
        let artists: [RawArtist]?
        let ar: [RawArtist]?
        let album: RawAlbum?
        let al: RawAlbum?
        let duration: Double?
        let dt: Double?
        let fee: Int?
        let picUrl: String?
    }

    private struct RawCreator: Decodable {
        let nickname: String?
    }

    private struct RawPlaylist: Decodable {
        let id: Int64
        let name: String
        let coverImgUrl: String?
        let trackCount: Int?
        let description: String?
        let creator: RawCreator?
        let tracks: [RawSong]?
    }

    private static func track(from raw: RawSong) -> MusicTrack? {
        let artists = (raw.artists ?? raw.ar ?? []).compactMap(\.name).filter { !$0.isEmpty }
        let album = raw.album ?? raw.al
        let durationMS = raw.duration ?? raw.dt ?? 0
        let artwork = normalized(album?.picUrl) ?? normalized(raw.picUrl)
        let title = raw.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard raw.id > 0, !title.isEmpty else { return nil }
        return MusicTrack.online(
            id: raw.id,
            title: title,
            artist: artists.joined(separator: " / "),
            album: album?.name ?? "未知专辑",
            duration: max(0, durationMS / 1000),
            artworkURL: artwork,
            fee: raw.fee
        )
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw MusicOnlineError.invalidResponse
        }
    }

    private static func normalized(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.hasPrefix("http://") {
            value = "https://" + String(value.dropFirst("http://".count))
        }
        return value
    }

    private static func cleaned(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
    }
}
