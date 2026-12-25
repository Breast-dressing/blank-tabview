import FrontAM
import SwiftUI

/// Pushes the original FrontAM library list pages for the category rows shown
/// by LibraryHomeView. Playlist and album taps continue through the shared
/// route handler in MusicLibraryView.
struct FrontAMMusicRouteHostView: View {
    let route: LibraryRoute
    let controller: FrontAMMusicLibraryHomeController

    @ViewBuilder var body: some View {
        switch route {
        case .category(.playlists):
            FrontAMMusicPlaylistsCategoryView(controller: controller)
        case .category(.albums):
            AlbumsGridView(albums: controller.localAlbumItems) { ids, shuffled in
                controller.playAlbums(ids, shuffled: shuffled)
            }
        case .category(.songs):
            SongsListView(songs: controller.songItems) { songs, shuffled in
                controller.playSongs(songs, shuffled: shuffled)
            }
        case .category(.artists):
            ArtistsListView(artists: [])
        case .category(.downloaded), .downloadedCategory(_):
            FrontAMMusicEmptyRouteView(title: "已下载")
        default:
            FrontAMMusicEmptyRouteView(title: "资料库")
        }
    }
}

private struct FrontAMMusicPlaylistsCategoryView: View {
    let controller: FrontAMMusicLibraryHomeController
    @State private var bridge: FrontAMMusicPlaylistBridge

    init(controller: FrontAMMusicLibraryHomeController) {
        self.controller = controller
        _bridge = State(initialValue: FrontAMMusicPlaylistBridge(playlist: controller.library.favoritePlaylist))
    }

    var body: some View {
        PlaylistsListView(library: bridge)
            .environment(\.songMenuActions, bridge.songMenuActions)
            .environment(\.collectionMenuActions, bridge.collectionMenuActions)
            .environment(\.songRowPlayback, bridge.playback)
            .environment(\.artworkLoadAction, ArtworkLoadAction(artworkProvider: bridge.artworkLoader))
    }
}

private struct FrontAMMusicEmptyRouteView: View {
    let title: String

    var body: some View {
        ContentUnavailableView {
            Label("暂无\(title)", systemImage: "music.note.list")
        }
        .navigationTitle(title)
    }
}
