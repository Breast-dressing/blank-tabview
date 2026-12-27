import Combine
import FrontAM
import Foundation
import Observation
import SwiftUI
import UIKit

/// The original NeoMusic music surfaces are built from FrontAM. The app keeps
/// its own four-tab shell, but the full-player, lyrics and queue pages below
/// are FrontAM's own implementation rather than a second custom player.
enum MusicNowPlayingPage: Hashable {
    case artwork
    case lyrics

    var frontAMPage: NowPlayingPage {
        switch self {
        case .artwork: .artwork
        case .lyrics: .lyrics
        }
    }
}

/// FrontAM's artwork provider loads images by URL. Local library items and
/// demo assets do not have a remote URL, so we register a stable synthetic URL
/// for each track and resolve it back to the app's existing MediaImageSource.
final class FrontAMMusicArtworkRegistry: @unchecked Sendable {
    static let shared = FrontAMMusicArtworkRegistry()

    private let lock = NSLock()
    private var sources: [URL: MediaImageSource] = [:]
    private var urls: [String: URL] = [:]
    private var cacheKeys: [String: String] = [:]

    private init() {}

    func url(for track: MusicTrack) -> URL? {
        guard let source = track.artworkSource else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let existing = urls[track.id], cacheKeys[track.id] == source.cacheKey {
            return existing
        }
        let url = URL(string: "blankmusic-artwork://track/\(UUID().uuidString.lowercased())")!
        sources[url] = source
        urls[track.id] = url
        cacheKeys[track.id] = source.cacheKey
        return url
    }

    func source(for url: URL?) -> MediaImageSource? {
        guard let url else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return sources[url]
    }
}

extension MusicRepeatMode {
    var frontAMMode: PlayerRepeatMode {
        switch self {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }
}

/// Bridges the existing AVPlayer-backed MusicPlayerStore to FrontAM's
/// PlayerPlaybackSource contract. FrontAM owns the full-screen player UI;
/// this object only adapts queue, transport and observable playback state.
@MainActor
@Observable
final class FrontAMMusicPlayback: PlayerPlaybackSource, FrontAMTrackPlayback {
    @ObservationIgnored private let store: MusicPlayerStore
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var isSyncingFromStore = false
    @ObservationIgnored private var lastTrackID: String?
    @ObservationIgnored private var queueEntryIDs: [UUID] = []
    @ObservationIgnored private var lastQueueIDs: [String] = []
    @ObservationIgnored private var lastQueueStructure = ""
    @ObservationIgnored private var knownTracks: [String: MusicTrack] = [:]

    private(set) var tracks: [PlayerTrack] = []
    private(set) var currentTrack: PlayerTrack?
    private(set) var currentQueueIndex = 0
    private(set) var playbackGeneration: UInt64 = 0
    private(set) var isLoading = false
    private(set) var issue: String?
    private(set) var duration: Double = 0
    private(set) var progress: Double = 0
    private(set) var timelineAnchor: PlayerTimelineAnchor = .zero
    private(set) var isShuffled = false
    private(set) var repeatMode: PlayerRepeatMode = .off
    private(set) var isCrossfadeEnabled = false
    private(set) var upcomingQueueVersion = PlayerQueueVersion(revision: 0, index: 0, repeatMode: .off)

    var isPlaying: Bool = false {
        didSet {
            guard !isSyncingFromStore, isPlaying != store.isPlaying else { return }
            store.togglePlayback()
        }
    }

    var currentSongID: String? { currentTrack?.id }
    var playbackSourceTitle: String? { "音乐" }
    var playbackSpectrum: (any FrontAMSpectrumSource)? { nil }

    init(store: MusicPlayerStore? = nil) {
        self.store = store ?? .shared
        self.store.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncFromStore()
                }
            }
            .store(in: &cancellables)
        syncFromStore()
    }

    // MARK: - PlayerPlaybackSource

    var previousInOrder: PlayerAdjacentTrack? {
        adjacent(at: currentQueueIndex - 1)
    }

    var nextInOrder: PlayerAdjacentTrack? {
        adjacent(at: currentQueueIndex + 1) ?? (repeatMode == .all ? adjacent(at: 0) : nil)
    }

    var canPlayNext: Bool { nextInOrder != nil }
    var canPlayPrevious: Bool { currentTrack != nil }
    var canAutomaticallyContinue: Bool { false }
    var isAutomaticContinuationEnabled: Bool { false }
    var automaticContinuationDescription: String { "" }

    var upcoming: [PlayerAdjacentTrack] {
        guard tracks.indices.contains(currentQueueIndex + 1) else { return [] }
        return tracks.indices.dropFirst(currentQueueIndex + 1).map {
            PlayerAdjacentTrack(index: $0, track: tracks[$0])
        }
    }

    var upcomingQueueEntries: [PlayerQueueEntry] {
        upcoming.map { entry in
            let id = queueEntryIDs.indices.contains(entry.index) ? queueEntryIDs[entry.index] : UUID()
            return PlayerQueueEntry(id: id, queueIndex: entry.index, song: entry.track)
        }
    }

    func togglePlayback() { store.togglePlayback() }

    func seek(to value: Double) {
        guard store.duration > 0 else { return }
        store.seek(to: value / store.duration)
    }

    func next() { store.next() }
    func previous() { store.previous() }
    func skip(toQueueIndex index: Int) { store.playQueueItem(at: index) }
    func playFromQueue(at index: Int) { store.playQueueItem(at: index) }

    func enqueue(_ track: PlayerTrack, next: Bool) {
        guard let music = knownTracks[track.id] else { return }
        if next {
            store.playNext(music)
        } else {
            store.appendToQueue(music)
        }
    }

    func toggleShuffle() { store.isShuffled.toggle() }
    func cycleRepeatMode() {
        switch store.repeatMode {
        case .off: store.repeatMode = .all
        case .all: store.repeatMode = .one
        case .one: store.repeatMode = .off
        }
    }

    func toggleCrossfade() {}
    func toggleAutomaticContinuation() {}

    func moveUpcomingQueueItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        store.moveQueueItems(fromOffsets: source, toOffset: destination)
    }

    func removeFromQueue(at index: Int) {
        store.removeQueueItem(at: index)
    }

    // MARK: - FrontAMTrackPlayback

    func spectrumLevels() -> [Float] { [] }

    // MARK: - Music Track Access

    func musicTrack(forID id: String) -> MusicTrack? {
        if let track = knownTracks[id] { return track }
        if let track = store.queue.first(where: { $0.id == id }) {
            knownTracks[id] = track
            return track
        }
        if let track = store.currentTrack, track.id == id {
            knownTracks[id] = track
            return track
        }
        return nil
    }

    func audioQuality(forID id: String) -> PlayerAudioQuality? {
        guard let track = musicTrack(forID: id) else { return nil }
        if track.isLocal {
            return PlayerAudioQuality(title: track.qualityLabel ?? "本地文件", kind: .lossless)
        }
        return PlayerAudioQuality(title: track.qualityLabel ?? "标准", kind: .standard)
    }

    func artistNames(forID id: String) -> [String] {
        guard let track = musicTrack(forID: id) else { return [] }
        return track.artist
            .components(separatedBy: CharacterSet(charactersIn: "/&,，、"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    func artistName(forID id: String) -> String {
        musicTrack(forID: id)?.artist ?? ""
    }

    // MARK: - Store Synchronization

    private func syncFromStore() {
        isSyncingFromStore = true
        defer { isSyncingFromStore = false }

        let queue = store.queue
        for track in queue { knownTracks[track.id] = track }
        if let current = store.currentTrack { knownTracks[current.id] = current }

        let mapped = queue.map(Self.playerTrack(for:))
        if mapped != tracks { tracks = mapped }

        let index = store.currentIndex ?? 0
        currentQueueIndex = index
        currentTrack = mapped.indices.contains(index) ? mapped[index] : nil
        isPlaying = store.isPlaying
        isLoading = store.isLoading
        issue = store.errorMessage
        duration = store.duration
        progress = store.currentTime
        isShuffled = store.isShuffled
        repeatMode = store.repeatMode.frontAMMode
        timelineAnchor = PlayerTimelineAnchor(
            baseElapsed: store.currentTime,
            rate: store.isPlaying ? 1 : 0,
            duration: store.duration
        )

        if currentTrack?.id != lastTrackID {
            lastTrackID = currentTrack?.id
            playbackGeneration &+= 1
        }

        let queueIDs = queue.map(\.id)
        if queueIDs != lastQueueIDs {
            lastQueueIDs = queueIDs
            queueEntryIDs = queueIDs.map { _ in UUID() }
        }
        let structure = queueIDs.joined(separator: "\u{1F}") + "#\(index)#\(isShuffled)#\(repeatMode)"
        if structure != lastQueueStructure {
            lastQueueStructure = structure
            upcomingQueueVersion = PlayerQueueVersion(
                revision: upcomingQueueVersion.revision &+ 1,
                index: index,
                repeatMode: repeatMode
            )
        }
    }

    private func adjacent(at index: Int) -> PlayerAdjacentTrack? {
        guard tracks.indices.contains(index) else { return nil }
        return PlayerAdjacentTrack(index: index, track: tracks[index])
    }

    static func playerTrack(for track: MusicTrack) -> PlayerTrack {
        PlayerTrack(
            id: track.id,
            title: track.title,
            artists: track.artist,
            albumTitle: track.album,
            coverURL: FrontAMMusicArtworkRegistry.shared.url(for: track),
            duration: track.duration,
            artworkLoadID: nil
        )
    }
}

/// A separately observable favorite set so FrontAM's PlayerActions lookups
/// invalidate the original favorite buttons just like the reference app.
@MainActor
@Observable
final class FrontAMFavoritesBridge {
    private(set) var favoriteIDs: Set<String> = []
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private let library: MusicLibraryStore
    @ObservationIgnored private let adapter: FrontAMMusicPlayback

    init(adapter: FrontAMMusicPlayback, library: MusicLibraryStore? = nil) {
        self.adapter = adapter
        self.library = library ?? .shared
        refresh()
        self.library.$favoriteTracks
            .sink { [weak self] tracks in
                self?.favoriteIDs = Set(tracks.map(\.id))
            }
            .store(in: &cancellables)
    }

    func isFavorite(_ trackID: String) -> Bool {
        favoriteIDs.contains(trackID)
    }

    func toggle(trackID: String) {
        guard let track = adapter.musicTrack(forID: trackID) else { return }
        library.toggleFavorite(track)
        refresh()
    }

    private func refresh() {
        favoriteIDs = Set(library.favoriteTracks.map(\.id))
    }
}

@MainActor
@Observable
final class FrontAMAddToPlaylistCenter {
    var pendingTrack: MusicTrack?
}

@MainActor
@Observable
final class FrontAMMusicPlayerHostModel {
    let adapter: FrontAMMusicPlayback
    let favorites: FrontAMFavoritesBridge
    let addCenter: FrontAMAddToPlaylistCenter
    let playerState: PlayerState
    let services: PlayerServices

    init() {
        let adapter = FrontAMMusicPlayback()
        let favorites = FrontAMFavoritesBridge(adapter: adapter)
        let addCenter = FrontAMAddToPlaylistCenter()
        self.adapter = adapter
        self.favorites = favorites
        self.addCenter = addCenter
        self.playerState = PlayerState(source: adapter)

        let actions = PlayerActions(
            isFavorite: { favorites.isFavorite($0) },
            toggleFavorite: { favorites.toggle(trackID: $0) },
            addToPlaylist: { id in
                if let track = adapter.musicTrack(forID: id) {
                    addCenter.pendingTrack = track
                }
            },
            openAlbum: { _ in },
            openArtist: { _ in },
            artistNames: { adapter.artistNames(forID: $0) },
            audioQuality: { adapter.audioQuality(forID: $0) }
        )
        let lyrics = PlayerLyricsSource(load: { trackID in
            try await FrontAMMusicPlayerHostModel.loadLyrics(for: trackID, adapter: adapter)
        })
        self.services = PlayerServices(
            actions: actions,
            lyrics: lyrics,
            artwork: Self.makeArtworkProvider()
        )
    }

    private static func makeArtworkProvider() -> PlayerArtworkProvider {
        PlayerArtworkProvider(
            cached: { request in
                guard let source = FrontAMMusicArtworkRegistry.shared.source(for: request.url) else {
                    return nil
                }
                return MediaImageStore.cachedImage(for: source)
            },
            load: { request in
                guard let source = FrontAMMusicArtworkRegistry.shared.source(for: request.url) else {
                    throw CocoaError(.fileReadNoSuchFile)
                }
                guard let image = await MediaImageStore.image(for: source) else {
                    throw CocoaError(.fileReadNoSuchFile)
                }
                return image
            }
        )
    }

    static func loadLyrics(
        for trackID: String,
        adapter: FrontAMMusicPlayback
    ) async throws -> PlayerLyrics {
        guard let track = adapter.musicTrack(forID: trackID) else {
            return PlayerLyrics()
        }
        let loaded = try await MusicLyricsService.load(for: track)
        let lines = loaded.isTimed
            ? loaded.lines.map {
                PlayerLyricLine(
                    id: $0.id,
                    time: $0.time,
                    text: $0.text,
                    translation: $0.translation ?? ""
                )
            }
            : []
        return PlayerLyrics(lines: lines, plainText: loaded.plainText, source: loaded.source)
    }
}

/// Hosts FrontAM's original full-screen player, artwork page, lyrics page and
/// queue page. It is shared by the original mini-player popup so both surfaces
/// use one PlayerState and one PlayerServices instance.
struct FrontAMMusicNowPlayingHostView: View {
    let model: FrontAMMusicPlayerHostModel
    var initialPage: MusicNowPlayingPage = .artwork
    var isActive = true
    var onDismiss: (() -> Void)? = nil
    var pageRequest: NowPlayingPageRequest? = nil

    var body: some View {
        player
            .preferredColorScheme(.dark)
            .background(MusicPlaybackErrorAlert())
    }

    @ViewBuilder private var player: some View {
        let content = FullScreenPlayerView(
            player: model.playerState,
            services: model.services,
            initialPage: initialPage.frontAMPage,
            isActive: isActive,
            onDismiss: onDismiss,
            artworkTransition: FrontAMPopupArtworkTransition()
        )
        if let pageRequest {
            content
                .environment(\.nowPlayingPageRequest, pageRequest)
                .id(pageRequest.id)
        } else {
            content
        }
    }
}

/// Applies FrontAM's original popup mini player (and its expandable original
/// full player) to the music page. The bar, drag interaction and controls are
/// all provided by FrontAMPlayerPopup; this wrapper only connects the app's
/// shared player model and current demo page.
struct FrontAMMusicPlayerPopupModifier: ViewModifier {
    @Binding var isPresented: Bool
    let model: FrontAMMusicPlayerHostModel
    let initialPage: MusicNowPlayingPage
    let pageRequest: NowPlayingPageRequest?
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.modifier(
            FrontAMPlayerPopup(
                isPresented: $isPresented,
                artwork: model.services.artwork,
                barColorScheme: colorScheme,
                missingArtwork: {
                    ArtworkView(artwork: .missing, cornerRadius: 3)
                        .environment(\.nativeArtworkSurfaceEnabled, false)
                },
                expandedContent: { isActive, dismiss in
                    FrontAMMusicNowPlayingHostView(
                        model: model,
                        initialPage: initialPage,
                        isActive: isActive,
                        onDismiss: dismiss,
                        pageRequest: pageRequest
                    )
                }
            )
        )
    }
}

/// Lets the original popup bar and full player share one add-to-playlist sheet
/// at the music-page level, matching NeoMusic's single AppShell-level sheet.
struct FrontAMMusicAddToPlaylistPresenter: View {
    @Bindable var center: FrontAMAddToPlaylistCenter

    var body: some View {
        Color.clear
            .sheet(item: $center.pendingTrack) { track in
                FrontAMAddToPlaylistSheet(track: track)
            }
    }
}

struct FrontAMAddToPlaylistSheet: View {
    let track: MusicTrack
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var library = MusicLibraryStore.shared
    @State private var newPlaylistName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(library.playlists.filter(\.isUserCreated)) { playlist in
                        Button {
                            _ = library.add(track, toPlaylist: playlist.id)
                            dismiss()
                        } label: {
                            Label(playlist.title, systemImage: "music.note.list")
                        }
                    }
                } header: {
                    Text(track.title)
                } footer: {
                    if library.playlists.filter(\.isUserCreated).isEmpty {
                        Text("还没有自建歌单，先新建一个。")
                    }
                }

                Section("新建歌单") {
                    TextField("歌单名称", text: $newPlaylistName)
                    Button("创建并加入") {
                        guard let playlist = library.createPlaylist(named: newPlaylistName) else { return }
                        _ = library.add(track, toPlaylist: playlist.id)
                        newPlaylistName = ""
                        dismiss()
                    }
                    .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("加入歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
