import Combine
import FrontAM
import Foundation
import Observation
import SwiftUI
import UIKit

/// Supplies FrontAM's original artwork views with the app's existing cover
/// loader. Remote library covers are represented by URL-backed deferred
/// artworks; images already in memory use the direct image case.
@MainActor
final class FrontAMMusicArtworkLoader: FrontAMArtworkProvider {
    private var resolved: [String: URL] = [:]

    func artwork(for source: MediaImageSource?) -> Artwork {
        guard let source else { return .missing }
        if let image = MediaImageStore.cachedImage(for: source) {
            return .image(Image(uiImage: image))
        }
        switch source {
        case .asset(let name):
            if let image = UIImage(named: name) { return .image(Image(uiImage: image)) }
        case .local(let path):
            if let image = UIImage(contentsOfFile: path) { return .image(Image(uiImage: image)) }
        case .remote(let urlString, _):
            if let url = URL(string: urlString) {
                resolved[url.absoluteString] = url
                return .deferred(id: url.absoluteString, placeholder: .missing)
            }
        }
        return .missing
    }

    func cached(_ url: URL, pixels: Int) -> UIImage? {
        guard let source = Self.source(for: url) else { return nil }
        return MediaImageStore.cachedImage(for: source)
    }

    func load(_ url: URL, pixels: Int) async -> UIImage? {
        guard let source = Self.source(for: url) else { return nil }
        return await MediaImageStore.image(for: source)
    }

    func resolvedURL(for id: String) -> URL? {
        resolved[id] ?? URL(string: id)
    }

    func registerResolvedArtwork(_ id: String, url: URL) {
        resolved[id] = url
    }

    func cachedBackdrop(for artwork: Artwork) -> AlbumArtworkBackdrop? { nil }

    func loadBackdrop(for url: URL) async -> AlbumArtworkBackdrop? { nil }

    private static func source(for url: URL) -> MediaImageSource? {
        if url.isFileURL { return .local(url.path) }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        return .remote(url.absoluteString, connectionId: nil)
    }
}

/// Adapts the music library to FrontAM's FrontAMPlaylistSource contract so the
/// original FrontAMPages playlist detail page can browse, play and edit the
/// app's playlists while the four-tab shell remains unchanged.
@MainActor
@Observable
final class FrontAMMusicPlaylistBridge: FrontAMPlaylistSource {
    @ObservationIgnored let artworkLoader = FrontAMMusicArtworkLoader()
    @ObservationIgnored let playback = FrontAMMusicPlayback()
    @ObservationIgnored private let library = MusicLibraryStore.shared
    @ObservationIgnored private let player = MusicPlayerStore.shared
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var musicByID: [String: MusicTrack] = [:]
    @ObservationIgnored private var favoritePlaylistIDs: Set<String> = []
    @ObservationIgnored private var pinnedPlaylistIDs: Set<String> = []
    @ObservationIgnored private var extraPlaylists: [MusicPlaylist] = []
    @ObservationIgnored private var storedFolders: [PlaylistFolder] = []
    @ObservationIgnored private var storedPlacement: [String: String] = [:]
    @ObservationIgnored private var storedRecentMove: FrontAMRecentPlaylistMove?

    private(set) var loadedPlaylist: MusicPlaylist
    private(set) var revision = 0
    private(set) var isLoadingOnline = false
    private(set) var onlineErrorText: String?

    var pendingDeletion: LibraryPlaylistItem?
    var pendingMove: LibraryPlaylistItem?
    var pendingEdit: LibraryPlaylistItem?
    var pendingAddition: FrontAMPendingPlaylistAddition?

    init(playlist: MusicPlaylist, extras: [MusicPlaylist] = []) {
        loadedPlaylist = playlist
        extraPlaylists = extras
        library.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bumpRevision()
                }
            }
            .store(in: &cancellables)
    }

    func updateExtras(_ playlists: [MusicPlaylist]) {
        guard extraPlaylists != playlists else { return }
        extraPlaylists = playlists
        bumpRevision()
    }

    // MARK: - Source Protocol

    var playlists: [LibraryPlaylistItem] {
        _ = revision
        return sourcePlaylists.map(makePlaylistItem)
    }

    var folders: [PlaylistFolder] {
        _ = revision
        return storedFolders
    }

    var placement: [String: String] {
        _ = revision
        return storedPlacement
    }

    var recentMove: FrontAMRecentPlaylistMove? {
        _ = revision
        return storedRecentMove
    }

    var onlineHasMore: Set<String> { [] }
    var onlineTrackCounts: [String: Int] { [loadedPlaylist.id: loadedPlaylist.tracks.count] }
    var onlineErrors: [String: String] {
        guard let onlineErrorText, loadedPlaylist.isOnline else { return [:] }
        return [loadedPlaylist.id: onlineErrorText]
    }
    var onlineStatus: String? { isLoadingOnline ? "正在加载在线歌单" : nil }
    var isRefreshingOnline: Bool { isLoadingOnline }

    var loadOnlinePlaylist: (@MainActor (String) async -> Void)? {
        { [weak self] id in
            await self?.loadOnlineDetail(id: id)
        }
    }

    var loadMoreOnlinePlaylist: (@MainActor (String) async -> Void)? { nil }

    var retryOnline: (@MainActor () async -> Void)? {
        { [weak self] in
            guard let self else { return }
            await self.loadOnlineDetail(id: self.loadedPlaylist.id)
        }
    }

    func isAwaitingInitialOnlineDetail(for item: LibraryPlaylistItem) -> Bool { false }

    func prepareCompleteCollection(_ id: String) async -> Bool {
        await loadOnlineDetail(id: id)
        return !songs(in: id).isEmpty
    }

    func playlist(_ id: String) -> LibraryPlaylistItem? {
        _ = revision
        guard let playlist = sourcePlaylists.first(where: { $0.id == id }) else { return nil }
        return makePlaylistItem(playlist)
    }

    func musicPlaylist(withID id: String) -> MusicPlaylist? {
        _ = revision
        return sourcePlaylists.first(where: { $0.id == id })
    }

    func songItem(forID id: String) -> LibrarySongItem? {
        guard let track = findTrack(id) else { return nil }
        return makeSongItem(track, index: 0)
    }

    func songs(in id: String) -> [LibrarySongItem] {
        _ = revision
        guard let playlist = sourcePlaylists.first(where: { $0.id == id }) else { return [] }
        let tracks = playlist.isFavorites ? library.favoriteTracks : playlist.tracks
        return tracks.enumerated().map { index, track in
            makeSongItem(track, index: index)
        }
    }

    func availableSongs() -> [LibrarySongItem] {
        _ = revision
        var seen = Set<String>()
        var result: [LibrarySongItem] = []

        func append(_ tracks: [MusicTrack]) {
            for track in tracks where seen.insert(track.id).inserted {
                result.append(makeSongItem(track, index: result.count))
            }
        }

        append(library.favoriteTracks)
        for playlist in sourcePlaylists {
            append(playlist.tracks)
        }
        return result
    }

    @discardableResult
    func addSongs(_ songs: [LibrarySongItem], to id: String) -> Int {
        guard let playlist = library.playlist(withID: id), playlist.isUserCreated else { return 0 }
        var count = 0
        for song in songs {
            guard let track = musicByID[song.id] ?? findTrack(song.id) else { continue }
            if library.add(track, toPlaylist: id) { count += 1 }
        }
        if count > 0 { bumpRevision() }
        return count
    }

    func displayArtwork(of playlist: LibraryPlaylistItem) -> Artwork {
        if case .missing = playlist.artwork, let source = self.playlist(playlist.id) {
            return source.artwork
        }
        return playlist.artwork
    }

    func removeSong(_ songID: String, from id: String) {
        guard let playlist = library.playlist(withID: id), playlist.isUserCreated,
              let track = findTrack(songID) else { return }
        library.remove(track, fromPlaylist: id)
        bumpRevision()
    }

    func savePlaylist(
        _ id: String,
        title: String,
        description: String,
        showsOnProfile: Bool,
        artwork: Artwork,
        songs: [LibrarySongItem]
    ) {
        let tracks = songs.compactMap { musicByID[$0.id] ?? findTrack($0.id) }
        guard library.updatePlaylist(id: id, title: title, detail: description, tracks: tracks) else {
            return
        }
        bumpRevision()
    }

    func toggleFavorite(_ id: String) {
        if favoritePlaylistIDs.contains(id) {
            favoritePlaylistIDs.remove(id)
        } else {
            favoritePlaylistIDs.insert(id)
        }
        bumpRevision()
    }

    func togglePin(_ id: String) {
        if pinnedPlaylistIDs.contains(id) {
            pinnedPlaylistIDs.remove(id)
        } else {
            pinnedPlaylistIDs.insert(id)
        }
        bumpRevision()
    }

    func folder(_ id: String) -> PlaylistFolder? {
        _ = revision
        return storedFolders.first { $0.id == id }
    }

    func folders(in parentID: String?) -> [PlaylistFolder] {
        _ = revision
        return storedFolders.filter { $0.parentID == parentID }
    }

    func playlists(in folderID: String?) -> [LibraryPlaylistItem] {
        _ = revision
        return sourcePlaylists
            .filter { storedPlacement[$0.id] == folderID }
            .map(makePlaylistItem)
    }

    func folderID(of playlistID: String) -> String? {
        _ = revision
        return storedPlacement[playlistID]
    }

    func createPlaylist(named name: String, artwork: Artwork, in folderID: String?) -> LibraryPlaylistItem? {
        guard let playlist = library.createPlaylist(named: name) else { return nil }
        storedPlacement[playlist.id] = folderID
        bumpRevision()
        return makePlaylistItem(playlist)
    }

    @discardableResult
    func createFolder(named name: String, in parentID: String?) -> PlaylistFolder {
        let folder = PlaylistFolder(
            id: UUID().uuidString,
            name: name,
            parentID: parentID,
            addedOrder: storedFolders.count
        )
        storedFolders.append(folder)
        bumpRevision()
        return folder
    }

    func move(playlistID: String, to folderID: String?) {
        storedPlacement[playlistID] = folderID
        storedRecentMove = folderID.map(FrontAMRecentPlaylistMove.init)
        bumpRevision()
    }

    func move(folderID: String, to parentID: String?) {
        guard let index = storedFolders.firstIndex(where: { $0.id == folderID }),
              parentID != folderID,
              parentID.map({ !isDescendant($0, of: folderID) }) ?? true else { return }
        storedFolders[index].parentID = parentID
        bumpRevision()
    }

    func consumeRecentMove(_ move: FrontAMRecentPlaylistMove) -> PlaylistFolder? {
        guard storedRecentMove == move else { return nil }
        storedRecentMove = nil
        return storedFolders.first { $0.id == move.folderID }
    }

    func canDelete(_ playlistID: String) -> Bool {
        library.playlist(withID: playlistID)?.isUserCreated == true
    }

    func canCollectPreview(_ item: LibraryPlaylistItem) -> Bool { false }
    func canUnsubscribe(_ playlistID: String) -> Bool { false }

    func deletePlaylist(_ id: String) {
        library.deletePlaylist(id: id)
        favoritePlaylistIDs.remove(id)
        pinnedPlaylistIDs.remove(id)
        storedPlacement[id] = nil
        bumpRevision()
    }

    func deleteFolder(_ id: String) {
        guard let folder = storedFolders.first(where: { $0.id == id }) else { return }
        for playlistID in storedPlacement.filter({ $0.value == id }).map({ $0.key }) {
            storedPlacement[playlistID] = folder.parentID
        }
        for index in storedFolders.indices where storedFolders[index].parentID == id {
            storedFolders[index].parentID = folder.parentID
        }
        storedFolders.removeAll { $0.id == id }
        bumpRevision()
    }

    func renameFolder(_ id: String, to name: String) {
        guard let index = storedFolders.firstIndex(where: { $0.id == id }) else { return }
        storedFolders[index].name = name
        bumpRevision()
    }

    func isDescendant(_ id: String, of ancestorID: String) -> Bool {
        var parent = storedFolders.first(where: { $0.id == id })?.parentID
        while let current = parent {
            if current == ancestorID { return true }
            parent = storedFolders.first(where: { $0.id == current })?.parentID
        }
        return false
    }

    // MARK: - FrontAM Menus

    var songMenuActions: SongMenuActions {
        SongMenuActions(
            play: { [weak self] songs, startAt, _ in
                self?.play(songs: songs, at: startAt, shuffled: false)
            },
            playNext: { [weak self] song in self?.playNext(song) },
            toggleFavorite: { [weak self] song in self?.toggleFavorite(song) },
            removeFromFavorites: { [weak self] song in self?.removeFromFavorites(song) },
            togglePin: { _ in },
            addToPlaylist: { _ in },
            playLater: { [weak self] song in self?.playLater(song) },
            delete: { _ in },
            playbackSource: { [weak self] in self?.loadedPlaylist.title },
            notify: { _ in },
            isAsynchronousFavorite: { _ in false }
        )
    }

    var collectionMenuActions: CollectionMenuActions {
        CollectionMenuActions(
            play: { [weak self] route, shuffled in self?.play(route: route, shuffled: shuffled) },
            playNext: { [weak self] route in self?.playNext(route: route) },
            playLater: { [weak self] route in self?.playLater(route: route) },
            toggleFavorite: { [weak self] route in self?.toggleFavorite(route: route) },
            togglePin: { [weak self] route in self?.togglePin(route: route) },
            playbackSource: { [weak self] in self?.loadedPlaylist.title },
            showsPlaylistEditingActions: { [weak self] id in self?.canDelete(id) ?? false },
            canDelete: { [weak self] route in self?.canDelete(route: route) ?? false },
            edit: { [weak self] route in self?.requestEdit(route: route) },
            requestDelete: { [weak self] route in self?.requestDelete(route: route) },
            delete: { [weak self] route in self?.delete(route: route) },
            notify: { _ in }
        )
    }

    // MARK: - Playback & Actions

    private func play(songs: [LibrarySongItem], at startAt: Int, shuffled: Bool) {
        let tracks = songs.compactMap { musicByID[$0.id] ?? findTrack($0.id) }
        guard !tracks.isEmpty else { return }
        player.play(tracks: tracks, shuffled: shuffled, at: min(max(startAt, 0), tracks.count - 1))
    }

    private func play(route: LibraryRoute, shuffled: Bool) {
        guard case .playlist(let id) = route else { return }
        let items = songs(in: id)
        play(songs: items, at: 0, shuffled: shuffled)
    }

    private func playNext(route: LibraryRoute) {
        guard case .playlist(let id) = route,
              let first = songs(in: id).first,
              let track = musicByID[first.id] ?? findTrack(first.id) else { return }
        player.playNext(track)
    }

    private func playLater(route: LibraryRoute) {
        guard case .playlist(let id) = route else { return }
        for item in songs(in: id) {
            if let track = musicByID[item.id] ?? findTrack(item.id) {
                player.appendToQueue(track)
            }
        }
    }

    private func playNext(_ song: LibrarySongItem) {
        guard let track = musicByID[song.id] ?? findTrack(song.id) else { return }
        player.playNext(track)
    }

    private func playLater(_ song: LibrarySongItem) {
        guard let track = musicByID[song.id] ?? findTrack(song.id) else { return }
        player.appendToQueue(track)
    }

    private func toggleFavorite(_ song: LibrarySongItem) {
        guard let track = musicByID[song.id] ?? findTrack(song.id) else { return }
        library.toggleFavorite(track)
        bumpRevision()
    }

    private func removeFromFavorites(_ song: LibrarySongItem) {
        guard let track = musicByID[song.id] ?? findTrack(song.id),
              library.isFavorite(track) else { return }
        library.toggleFavorite(track)
        bumpRevision()
    }

    private func toggleFavorite(route: LibraryRoute) {
        if case .playlist(let id) = route { toggleFavorite(id) }
    }

    private func togglePin(route: LibraryRoute) {
        if case .playlist(let id) = route { togglePin(id) }
    }

    private func requestEdit(route: LibraryRoute) {
        if case .playlist(let id) = route { pendingEdit = playlist(id) }
    }

    private func requestDelete(route: LibraryRoute) {
        if case .playlist(let id) = route { pendingDeletion = playlist(id) }
    }

    private func delete(route: LibraryRoute) {
        if case .playlist(let id) = route { deletePlaylist(id) }
    }

    private func canDelete(route: LibraryRoute) -> Bool {
        guard case .playlist(let id) = route else { return false }
        return canDelete(id)
    }

    // MARK: - Playlist Conversion

    private var sourcePlaylists: [MusicPlaylist] {
        let selected: MusicPlaylist
        if loadedPlaylist.isFavorites {
            selected = library.favoritePlaylist
        } else if loadedPlaylist.isUserCreated, let latest = library.playlist(withID: loadedPlaylist.id) {
            selected = latest
        } else {
            selected = loadedPlaylist
        }
        var result = [selected]
        for playlist in library.libraryPlaylists where playlist.id != selected.id {
            result.append(playlist)
        }
        for playlist in extraPlaylists where !result.contains(where: { $0.id == playlist.id }) {
            result.append(playlist)
        }
        return result
    }

    private func makePlaylistItem(_ playlist: MusicPlaylist) -> LibraryPlaylistItem {
        var artwork = artworkLoader.artwork(for: playlist.artworkSource)
        if case .missing = artwork, playlist.isFavorites { artwork = .favorites }
        return LibraryPlaylistItem(
            id: playlist.id,
            title: playlist.title,
            artwork: artwork,
            description: playlist.detail ?? "",
            isFavorite: favoritePlaylistIDs.contains(playlist.id),
            isPinned: pinnedPlaylistIDs.contains(playlist.id),
            isSystem: playlist.isFavorites || playlist.isAlbum,
            addedOrder: Int(playlist.createdAt?.timeIntervalSince1970 ?? 0),
            subtitle: playlist.creator,
            isReadOnlyContent: !playlist.isUserCreated
        )
    }

    private func makeSongItem(_ track: MusicTrack, index: Int) -> LibrarySongItem {
        musicByID[track.id] = track
        return LibrarySongItem(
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

    private func findTrack(_ id: String) -> MusicTrack? {
        if let track = library.favoriteTracks.first(where: { $0.id == id }) { return track }
        for playlist in library.playlists {
            if let track = playlist.tracks.first(where: { $0.id == id }) { return track }
        }
        if let track = loadedPlaylist.tracks.first(where: { $0.id == id }) { return track }
        return musicByID[id]
    }

    private func bumpRevision() {
        revision &+= 1
    }

    // MARK: - Online Detail

    private func loadOnlineDetail(id: String?) async {
        guard let id else { return }
        _ = revision
        guard !MusicDemoData.isEnabled else { return }
        guard let playlist = sourcePlaylists.first(where: { $0.id == id }),
              playlist.isOnline,
              let onlineID = playlist.onlineID else { return }

        isLoadingOnline = true
        onlineErrorText = nil
        defer { isLoadingOnline = false }

        do {
            let detail = try await NeteaseMusicAPI.playlistDetail(id: onlineID)
            guard detail.id == loadedPlaylist.id || id == loadedPlaylist.id else { return }
            loadedPlaylist = detail
            bumpRevision()
        } catch is CancellationError {
            return
        } catch {
            onlineErrorText = error.localizedDescription
            bumpRevision()
        }
    }
}

/// Hosts the original FrontAMPages playlist detail page inside the existing
/// music navigation stack, without bringing in FrontAM's full app shell.
struct FrontAMMusicPlaylistHostView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var bridge: FrontAMMusicPlaylistBridge
    let playlistID: String

    init(playlist: MusicPlaylist) {
        _bridge = State(initialValue: FrontAMMusicPlaylistBridge(playlist: playlist))
        playlistID = playlist.id
    }

    var body: some View {
        PlaylistDetailView(
            playlistID: playlistID,
            library: bridge,
            songs: bridge.songs(in: playlistID),
            availableSongs: { bridge.availableSongs() }
        )
        .environment(\.songMenuActions, bridge.songMenuActions)
        .environment(\.collectionMenuActions, bridge.collectionMenuActions)
        .environment(\.songRowPlayback, bridge.playback)
        .environment(\.artworkLoadAction, ArtworkLoadAction(artworkProvider: bridge.artworkLoader))
        .environment(\.openLibraryRoute, OpenLibraryRouteAction(handler: { _ in }))
        .environment(\.closeLibraryDetail, CloseLibraryDetailAction(handler: { dismiss() }))
    }
}
