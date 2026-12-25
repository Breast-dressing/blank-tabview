import Combine
import Foundation
import FrontAM
import Observation

/// Supplies FrontAMPages' original LibraryHomeView with the app's favorites,
/// user playlists and local albums, plus in-session pin ordering. The original
/// library header, pinned shelf, category rows and "recently added" grid remain
/// untouched; this only adapts the data and keeps the original shelf actions.
@MainActor
@Observable
final class FrontAMMusicLibraryHomeController {
    @ObservationIgnored let library = MusicLibraryStore.shared
    @ObservationIgnored let hub = MediaHub.shared
    @ObservationIgnored let bridge: FrontAMMusicPlaylistBridge
    @ObservationIgnored let artworkLoader = FrontAMMusicArtworkLoader()
    @ObservationIgnored private let player = MusicPlayerStore.shared
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var localAlbums: [MusicPlaylist] = []
    @ObservationIgnored private var pinnedRoutes: [LibraryRoute] = []
    @ObservationIgnored private var didSeedPinned = false

    private(set) var revision = 0

    init() {
        let library = MusicLibraryStore.shared
        let hub = MediaHub.shared
        let albums = MusicLocalCatalog.albums(from: hub)
        bridge = FrontAMMusicPlaylistBridge(playlist: library.favoritePlaylist, extras: albums)
        localAlbums = albums
        seedPinnedIfNeeded()
        library.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshFromStores() }
            }
            .store(in: &cancellables)
        hub.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshFromStores() }
            }
            .store(in: &cancellables)
    }

    var pinnedItems: [LibraryShelfItem] {
        _ = revision
        let byID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        return pinnedRoutes.compactMap { route in
            guard case .playlist(let id) = route, let playlist = byID[id] else { return nil }
            return shelfItem(for: playlist)
        }
    }

    var recentlyAddedItems: [LibraryShelfItem] {
        _ = revision
        let userPlaylists = library.playlists.sorted {
            ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast)
        }
        let recent = userPlaylists + localAlbums + [library.favoritePlaylist]
        var seen = Set<String>()
        return recent.filter { seen.insert($0.id).inserted }.map { shelfItem(for: $0) }
    }

    var allPlaylistItems: [LibraryShelfItem] {
        _ = revision
        return candidates.map { shelfItem(for: $0) }
    }

    var localAlbumItems: [LibraryShelfItem] {
        _ = revision
        return localAlbums.map { shelfItem(for: $0) }
    }

    var favoriteItems: [LibraryShelfItem] {
        let favorites = library.favoriteTracks.map { track in
            LibraryShelfItem(
                id: track.id,
                title: track.title,
                subtitle: track.artist,
                artwork: artworkLoader.artwork(for: track.artworkSource),
                songID: track.id
            )
        }
        return favorites
    }

    var songItems: [LibrarySongItem] {
        let tracks = allTracks()
        return tracks.enumerated().map { index, track in
            LibrarySongItem(
                id: track.id,
                title: track.title,
                artist: track.artist,
                album: track.album,
                albumArtist: track.artist,
                trackNumber: index + 1,
                artwork: artworkLoader.artwork(for: track.artworkSource),
                artworkURL: track.artworkURL.flatMap { URL(string: $0) },
                duration: Int(track.duration.rounded()),
                addedOrder: index,
                isFavorite: library.isFavorite(track),
                displaySource: LibrarySongDisplaySource(isOnline: track.isOnline)
            )
        }
    }

    var collectionMenuActions: CollectionMenuActions {
        var actions = bridge.collectionMenuActions
        actions.togglePin = { [weak self] route in self?.togglePin(route) }
        // The home page has no playlist detail editor; keep its cards focused
        // on the original play/pin actions while playlist pages own editing.
        actions.showsPlaylistEditingActions = { _ in false }
        actions.canDelete = { _ in false }
        return actions
    }

    // MARK: - Actions

    func togglePin(_ route: LibraryRoute) {
        guard case .playlist = route else { return }
        if let index = pinnedRoutes.firstIndex(of: route) {
            pinnedRoutes.remove(at: index)
        } else {
            pinnedRoutes.append(route)
        }
        bumpRevision()
    }

    func reorderPinned(_ routes: [LibraryRoute]) -> Bool {
        guard Set(routes) == Set(pinnedRoutes) else { return false }
        pinnedRoutes = routes
        bumpRevision()
        return true
    }

    func playSong(_ id: String) {
        let tracks = allTracks()
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        player.play(tracks: tracks, shuffled: false, at: index)
    }

    func songForMenu(_ id: String) -> LibrarySongItem? {
        songItems.first(where: { $0.id == id })
    }

    func playAllPlaylists(shuffled: Bool) {
        _ = revision
        let tracks = uniq(
            library.favoriteTracks
                + library.playlists.flatMap(\.tracks)
                + localAlbums.flatMap(\.tracks)
        )
        guard !tracks.isEmpty else { return }
        player.play(tracks: tracks, shuffled: shuffled)
    }

    func playAlbums(_ ids: [String], shuffled: Bool) {
        _ = revision
        let wanted = Set(ids)
        let selected = localAlbums.filter { wanted.contains($0.id) || wanted.contains($0.title) }
        let tracks = uniq(selected.flatMap(\.tracks))
        guard !tracks.isEmpty else { return }
        player.play(tracks: tracks, shuffled: shuffled)
    }

    func playSongs(_ songs: [LibrarySongItem], shuffled: Bool) {
        let byID = Dictionary(uniqueKeysWithValues: allTracks().map { ($0.id, $0) })
        let tracks = songs.compactMap { byID[$0.id] }
        guard !tracks.isEmpty else { return }
        player.play(tracks: tracks, shuffled: shuffled)
    }

    func playLocalAlbum(_ playlist: MusicPlaylist, shuffled: Bool) {
        let tracks = playlist.tracks
        guard !tracks.isEmpty else { return }
        player.play(tracks: tracks, shuffled: shuffled)
    }

    // MARK: - Data

    private var candidates: [MusicPlaylist] {
        [library.favoritePlaylist] + library.playlists + localAlbums
    }

    private func allTracks() -> [MusicTrack] {
        _ = revision
        return uniq(
            library.favoriteTracks
                + library.playlists.flatMap(\.tracks)
                + localAlbums.flatMap(\.tracks)
        )
    }

    private func shelfItem(for playlist: MusicPlaylist) -> LibraryShelfItem {
        var artwork = artworkLoader.artwork(for: playlist.artworkSource)
        if case .missing = artwork {
            artwork = playlist.isFavorites ? .favorites : .playlist
        }
        let route = LibraryRoute.playlist(playlist.id)
        return LibraryShelfItem(
            id: playlist.id,
            title: playlist.title,
            subtitle: playlist.creator,
            artwork: artwork,
            route: route,
            isFavorite: playlist.isFavorites,
            isPinned: pinnedRoutes.contains(route),
            addedOrder: Int(playlist.createdAt?.timeIntervalSince1970 ?? 0)
        )
    }

    private func seedPinnedIfNeeded() {
        guard !didSeedPinned else { return }
        didSeedPinned = true
        pinnedRoutes = ([library.favoritePlaylist] + Array(library.playlists.prefix(2)))
            .map { .playlist($0.id) }
    }

    private func refreshFromStores() {
        let albums = MusicLocalCatalog.albums(from: hub)
        localAlbums = albums
        bridge.updateExtras(albums)
        seedPinnedIfNeeded()
        let available = Set(candidates.map(\.id))
        pinnedRoutes.removeAll { route in
            guard case .playlist(let id) = route else { return true }
            return !available.contains(id)
        }
        bumpRevision()
    }

    private func bumpRevision() {
        revision &+= 1
    }

    private func uniq(_ tracks: [MusicTrack]) -> [MusicTrack] {
        var seen = Set<String>()
        return tracks.filter { seen.insert($0.id).inserted }
    }
}
