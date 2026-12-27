import FrontAM
import SwiftUI

enum MusicLibrarySegment: String, CaseIterable, Identifiable {
    case home
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "主页"
        case .library: "资料库"
        }
    }
}

enum MusicDestination: Hashable {
    case playlist(MusicPlaylist)
    case route(LibraryRoute)
}

@MainActor
final class MusicDiscoveryModel: ObservableObject {
    @Published var playlists: [MusicPlaylist] = []
    @Published var newSongs: [MusicTrack] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var hasLoaded = false

    func load(force: Bool = false) async {
        guard !isLoading else { return }
        if hasLoaded && !force { return }
        isLoading = true
        errorMessage = nil

        if MusicDemoData.isEnabled {
            playlists = MusicDemoData.recommendedPlaylists
            newSongs = MusicDemoData.newSongs
            hasLoaded = true
            isLoading = false
            return
        }

        async let playlistRequest = NeteaseMusicAPI.recommendedPlaylists(limit: 12)
        async let songRequest = NeteaseMusicAPI.newSongs(limit: 8)
        var errors: [String] = []
        do {
            playlists = try await playlistRequest
        } catch is CancellationError {
            isLoading = false
            return
        } catch let error as URLError where error.code == .cancelled {
            isLoading = false
            return
        } catch {
            if Task.isCancelled {
                isLoading = false
                return
            }
            errors.append(error.localizedDescription)
        }
        do {
            newSongs = try await songRequest
        } catch is CancellationError {
            isLoading = false
            return
        } catch let error as URLError where error.code == .cancelled {
            isLoading = false
            return
        } catch {
            if Task.isCancelled {
                isLoading = false
                return
            }
            errors.append(error.localizedDescription)
        }
        if Task.isCancelled {
            isLoading = false
            return
        }
        if playlists.isEmpty && newSongs.isEmpty {
            errorMessage = errors.first ?? "在线内容暂时不可用。"
        }
        hasLoaded = true
        isLoading = false
    }
}

/// 音乐页：直接用 NeoMusic / FrontAM 原版的 HomeFeedView 与 LibraryHomeView，
/// 迷你播放器和可展开的播放页使用 FrontAM 原版 FrontAMPlayerPopup。
struct MusicLibraryView: View {
    @StateObject private var hub = MediaHub.shared
    @State private var home = FrontAMMusicHomeController()
    @State private var libraryHome = FrontAMMusicLibraryHomeController()
    @State private var playerModel = FrontAMMusicPlayerHostModel()
    @State private var segment: MusicLibrarySegment = .home
    @State private var path: [MusicDestination] = []
    @State private var showSearch = false
    @State private var showNowPlaying = false
    @State private var nowPlayingPage: MusicNowPlayingPage = .artwork
    @State private var nowPlayingPageRequest: NowPlayingPageRequest?

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("音乐内容", selection: $segment) {
                    ForEach(MusicLibrarySegment.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 8)

                switch segment {
                case .home:
                    HomeFeedView(model: home.model)
                case .library:
                    LibraryHomeView(
                        pinned: libraryHome.pinnedItems,
                        recentlyAdded: libraryHome.recentlyAddedItems,
                        playlistLibrary: libraryHome.bridge,
                        reorderPinned: { libraryHome.reorderPinned($0) },
                        playSong: { libraryHome.playSong($0) },
                        songForMenu: { libraryHome.songForMenu($0) }
                    )
                }
            }
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .navigationDestination(for: MusicDestination.self) { destination in
                switch destination {
                case .playlist(let playlist):
                    FrontAMMusicPlaylistHostView(playlist: playlist)
                case .route(let route):
                    FrontAMMusicRouteHostView(route: route, controller: libraryHome)
                }
            }
            .sheet(isPresented: $showSearch) {
                MusicSearchView()
            }
            .task {
                prepareDemoLaunchIfNeeded()
                async let hubStart: Void = hub.start()
                async let homeStart: Void = home.start()
                _ = await (hubStart, homeStart)
            }
        }
        .environment(\.openLibraryRoute, OpenLibraryRouteAction(handler: { route in
            openRoute(route)
        }))
        .environment(\.songRowPlayback, libraryHome.bridge.playback)
        .environment(\.songMenuActions, libraryHome.bridge.songMenuActions)
        .environment(\.collectionMenuActions, libraryHome.collectionMenuActions)
        .environment(\.artworkLoadAction, ArtworkLoadAction(artworkProvider: home.artworkLoader))
        .environment(\.frontAMPageToolbarAccessory, FrontAMPageToolbarAccessory {
            Button {
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .accessibilityLabel("搜索在线音乐")
        })
        .environment(\.songPlaybackIndicatorsActive, !showNowPlaying)
        .modifier(FrontAMMusicPlayerPopupModifier(
            isPresented: $showNowPlaying,
            model: playerModel,
            initialPage: nowPlayingPage,
            pageRequest: nowPlayingPageRequest
        ))
        .environment(playerModel.playerState)
        .environment(playerModel.services.actions)
        .background(FrontAMMusicAddToPlaylistPresenter(center: playerModel.addCenter))
        .overlay {
            MusicPlaybackErrorAlert(enabled: !showNowPlaying && !showSearch)
        }
    }

    // MARK: - Routing

    private func openRoute(_ route: LibraryRoute) {
        if let playlist = resolvePlaylist(route) {
            path.append(.playlist(playlist))
        } else {
            path.append(.route(route))
        }
    }

    private func resolvePlaylist(_ route: LibraryRoute) -> MusicPlaylist? {
        switch route {
        case .playlist(let id), .downloadedPlaylist(let id):
            if let playlist = home.playlist(withID: id) { return playlist }
            return libraryHome.bridge.musicPlaylist(withID: id)
        case .album(let id), .downloadedAlbum(let id), .libraryArtistAlbum(_, let id):
            if let playlist = libraryHome.bridge.musicPlaylist(withID: id) { return playlist }
            return libraryHome.bridge.musicPlaylist(withID: "album:" + id)
        default:
            return nil
        }
    }

    // MARK: - 启动与演示

    private func prepareDemoLaunchIfNeeded() {
        guard MediaDemo.isEnabled else { return }
        let arguments = ProcessInfo.processInfo.arguments
        let demoPlayer = MusicPlayerStore.shared
        guard let firstTrack = MusicDemoData.tracks.first else { return }

        if demoPlayer.currentTrack == nil {
            demoPlayer.select(firstTrack, in: MusicDemoData.tracks)
        }

        if arguments.contains("-demoNowPlaying") || arguments.contains("-demoLyrics") || arguments.contains("-demoMusicPlayer") {
            let queue = MusicDemoData.recommendedPlaylists.first?.tracks ?? MusicDemoData.tracks
            let track = queue.first ?? firstTrack
            demoPlayer.select(track, in: queue)
            demoPlayer.play(track, in: queue)
            if arguments.contains("-demoLyrics") {
                let preview = min(64, max(0, demoPlayer.duration * 0.25))
                demoPlayer.seek(to: preview / max(demoPlayer.duration, 1))
                nowPlayingPage = .lyrics
                nowPlayingPageRequest = NowPlayingPageRequest(id: 1, page: .lyrics)
            } else {
                nowPlayingPage = .artwork
                nowPlayingPageRequest = nil
            }
            showNowPlaying = true
        }

        if arguments.contains("-demoMusicLibrary") {
            segment = .library
        }
        if arguments.contains("-demoMusicPlaylist"), let playlist = MusicDemoData.recommendedPlaylists.first {
            path.append(.playlist(playlist))
        }
        if arguments.contains("-demoMusicSearch") {
            showSearch = true
        }
    }
}
