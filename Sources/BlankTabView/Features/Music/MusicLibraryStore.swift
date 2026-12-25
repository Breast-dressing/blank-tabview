import Combine
import Foundation

/// 音乐资料库：喜爱歌曲、用户歌单与持久化。演示模式使用内存数据，避免污染真实资料库。
@MainActor
final class MusicLibraryStore: ObservableObject {
    static let shared = MusicLibraryStore()

    @Published private(set) var favoriteTracks: [MusicTrack]
    @Published private(set) var playlists: [MusicPlaylist]

    let isDemo: Bool

    private let favoritesURL: URL
    private let playlistsURL: URL
    private let persistenceEnabled: Bool

    init(isDemo: Bool = MediaDemo.isEnabled, persistenceEnabled: Bool = true) {
        self.isDemo = isDemo
        self.persistenceEnabled = persistenceEnabled && !isDemo
        let directory = Self.applicationSupportDirectory()
        favoritesURL = directory.appendingPathComponent("music-favorites.json")
        playlistsURL = directory.appendingPathComponent("music-playlists.json")

        if isDemo {
            favoriteTracks = MusicDemoData.favorites
            playlists = MusicDemoData.libraryPlaylists
        } else {
            favoriteTracks = Self.load([MusicTrack].self, from: favoritesURL) ?? []
            playlists = Self.load([MusicPlaylist].self, from: playlistsURL) ?? []
        }
    }

    // MARK: - 喜爱

    func isFavorite(_ track: MusicTrack) -> Bool {
        favoriteTracks.contains { $0.id == track.id }
    }

    func toggleFavorite(_ track: MusicTrack) {
        if let index = favoriteTracks.firstIndex(where: { $0.id == track.id }) {
            favoriteTracks.remove(at: index)
        } else {
            favoriteTracks.insert(track, at: 0)
        }
        saveFavorites()
    }

    var favoritePlaylist: MusicPlaylist {
        MusicPlaylist.favorites(favoriteTracks)
    }

    // MARK: - 歌单

    @discardableResult
    func createPlaylist(named rawName: String) -> MusicPlaylist? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let playlist = MusicPlaylist.user(name: name)
        playlists.insert(playlist, at: 0)
        savePlaylists()
        return playlist
    }

    func playlist(withID id: String) -> MusicPlaylist? {
        if id == MusicPlaylist.favoritesID { return favoritePlaylist }
        return playlists.first { $0.id == id }
    }

    @discardableResult
    func add(_ track: MusicTrack, toPlaylist id: String) -> Bool {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return false }
        guard !playlists[index].tracks.contains(where: { $0.id == track.id }) else { return false }
        playlists[index].tracks.append(track)
        playlists[index].trackCount = playlists[index].tracks.count
        savePlaylists()
        return true
    }

    func remove(_ track: MusicTrack, fromPlaylist id: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].tracks.removeAll { $0.id == track.id }
        playlists[index].trackCount = playlists[index].tracks.count
        savePlaylists()
    }

    func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        savePlaylists()
    }

    @discardableResult
    func updatePlaylist(id: String, title: String, detail: String, tracks: [MusicTrack]) -> Bool {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return false }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return false }
        playlists[index].title = cleanTitle
        playlists[index].detail = detail.isEmpty ? nil : detail
        playlists[index].tracks = tracks
        playlists[index].trackCount = tracks.count
        savePlaylists()
        return true
    }

    /// 列表页展示的完整本地歌单集合：喜爱歌曲 + 用户歌单。
    var libraryPlaylists: [MusicPlaylist] {
        [favoritePlaylist] + playlists
    }

    // MARK: - 持久化

    private func saveFavorites() {
        guard persistenceEnabled else { return }
        Self.save(favoriteTracks, to: favoritesURL)
    }

    private func savePlaylists() {
        guard persistenceEnabled else { return }
        Self.save(playlists, to: playlistsURL)
    }

    private static func applicationSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func save<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
