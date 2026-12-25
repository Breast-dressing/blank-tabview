import Foundation
import FrontAM
import Observation

/// Feeds FrontAMPages' original HomeFeedView from the app's guest online data.
/// The original Home UI (quick actions, hero cards, content shelves, pull to
/// refresh) stays intact; this controller only builds its content model.
@MainActor
@Observable
final class FrontAMMusicHomeController {
    let model = HomeContentModel()
    let discovery = MusicDiscoveryModel()
    @ObservationIgnored let artworkLoader = FrontAMMusicArtworkLoader()
    @ObservationIgnored private let library = MusicLibraryStore.shared
    @ObservationIgnored private let hub = MediaHub.shared
    @ObservationIgnored private let player = MusicPlayerStore.shared
    @ObservationIgnored private var dailyPlaylist: MusicPlaylist?
    @ObservationIgnored private var hotPlaylist: MusicPlaylist?
    @ObservationIgnored private var queuesBySection: [String: [MusicTrack]] = [:]
    @ObservationIgnored private var didStart = false

    init() {
        configureModel()
    }

    func start() async {
        guard !didStart else { return }
        didStart = true
        await load(force: false)
    }

    func load(force: Bool) async {
        model.isLoading = true
        await discovery.load(force: force)
        rebuild()
        model.isLoading = false
    }

    func playlist(withID id: String) -> MusicPlaylist? {
        if dailyPlaylist?.id == id { return dailyPlaylist }
        if hotPlaylist?.id == id { return hotPlaylist }
        return discovery.playlists.first(where: { $0.id == id })
    }

    // MARK: - Model

    private func configureModel() {
        model.isGuest = false
        model.login = {}
        model.prepareNavigation = { _ in }
        model.play = { [weak self] sectionID, itemID in
            self?.play(sectionID: sectionID, itemID: itemID)
        }
        model.refresh = { [weak self] in
            await self?.load(force: true)
        }
        model.retryIssue = { [weak self] _ in
            await self?.load(force: true)
        }
        model.performQuickAction = { [weak self] action in
            self?.perform(action)
        }
    }

    private func rebuild() {
        let playlists = discovery.playlists
        let songs = discovery.newSongs
        let firstPlaylist = playlists.first

        if !songs.isEmpty {
            dailyPlaylist = MusicPlaylist(
                id: "frontam:daily",
                title: "每日推荐",
                creator: "NeoMusic 每日精选",
                detail: "根据近期聆听整理的公开新歌。",
                artworkURL: songs.first?.artworkURL ?? firstPlaylist?.artworkURL,
                trackCount: songs.count,
                tracks: songs,
                onlineID: nil,
                isUserCreated: false,
                isFavorites: false,
                isAlbum: false,
                createdAt: nil
            )
        } else {
            dailyPlaylist = firstPlaylist
        }
        hotPlaylist = playlists.dropFirst().first ?? firstPlaylist

        let dailyArtwork = optionalArtwork(for: dailyPlaylist?.artworkSource)
        let hotArtwork = optionalArtwork(for: hotPlaylist?.artworkSource)
        model.quickActions = [
            HomeQuickActionItem(
                action: .dailySongs,
                artwork: dailyArtwork,
                subtitle: dailyPlaylist?.creator ?? ""
            ),
            HomeQuickActionItem(action: .heartMode, artwork: nil, subtitle: "播放心动推荐"),
            HomeQuickActionItem(
                action: .hotSongs,
                artwork: hotArtwork,
                subtitle: hotPlaylist?.creator ?? ""
            ),
            HomeQuickActionItem(action: .privateRoaming, artwork: nil, subtitle: "开始漫游播放"),
        ]

        var sections: [HomeContentSection] = []
        let playlistItems = playlists.prefix(12).map { playlist in
            HomeContentItem(
                id: playlist.id,
                title: playlist.title,
                subtitle: playlist.creator,
                artwork: artworkLoader.artwork(for: playlist.artworkSource),
                action: .navigate(.playlist(playlist.id))
            )
        }
        if !playlistItems.isEmpty {
            sections.append(
                HomeContentSection(
                    id: "frontam-recommended-playlists",
                    title: "推荐歌单",
                    kind: .covers,
                    items: Array(playlistItems)
                )
            )
        }

        let songItems = songs.prefix(12).enumerated().map { index, track in
            HomeContentItem(
                id: track.id,
                title: track.title,
                subtitle: track.artist,
                artwork: artworkLoader.artwork(for: track.artworkSource),
                groupID: track.album.isEmpty ? "track-\(index)" : track.album,
                playbackSongID: track.id,
                action: .playSong
            )
        }
        if !songItems.isEmpty {
            sections.append(
                HomeContentSection(
                    id: "frontam-new-songs",
                    title: "新歌速递",
                    kind: .songs,
                    items: Array(songItems)
                )
            )
            queuesBySection["frontam-new-songs"] = Array(songs.prefix(12))
        }
        model.sections = sections

        if let message = discovery.errorMessage {
            model.feedIssues = [
                HomeFeedIssue(id: "frontam-home-online", title: "在线推荐加载失败", message: message)
            ]
        } else {
            model.feedIssues = []
        }
    }

    // MARK: - Actions

    private func perform(_ action: HomeQuickAction) {
        switch action {
        case .dailySongs, .styleDailySongs, .hotSongs, .privateRadar:
            let target = action == .hotSongs ? hotPlaylist : dailyPlaylist
            guard let target else { return }
            model.quickActionRoute = .playlist(target.id)
        case .heartMode:
            let tracks = library.favoriteTracks
            if !tracks.isEmpty {
                player.play(tracks: tracks, shuffled: true)
            } else {
                playRoaming()
            }
        case .privateRoaming:
            playRoaming()
        case .similarSongs:
            let tracks = discovery.newSongs + library.favoriteTracks
            if !tracks.isEmpty {
                player.play(tracks: uniq(tracks), shuffled: true)
            }
        }
    }

    private func playRoaming() {
        let local = MusicLocalCatalog.tracks(from: hub)
        let tracks = uniq(library.favoriteTracks + local + discovery.newSongs)
        guard !tracks.isEmpty else { return }
        player.play(tracks: tracks, shuffled: true)
    }

    private func play(sectionID: String, itemID: String) {
        guard let queue = queuesBySection[sectionID],
              let index = queue.firstIndex(where: { $0.id == itemID }) else { return }
        player.play(tracks: queue, shuffled: false, at: index)
    }

    private func uniq(_ tracks: [MusicTrack]) -> [MusicTrack] {
        var seen = Set<String>()
        return tracks.filter { seen.insert($0.id).inserted }
    }

    private func optionalArtwork(for source: MediaImageSource?) -> Artwork? {
        guard let source else { return nil }
        let artwork = artworkLoader.artwork(for: source)
        if case .missing = artwork { return nil }
        return artwork
    }
}
