import MusicUI
import SwiftUI

/// Pushes the original MusicUI library list pages for the category rows shown
/// by LibraryHomeView. Playlist and album taps continue through the shared
/// route handler in MusicLibraryView.
struct MusicRouteHostView: View {
    let route: LibraryRoute
    let controller: MusicLibraryHomeController

    @ViewBuilder var body: some View {
        switch route {
        case .category(.playlists):
            MusicPlaylistsCategoryView(controller: controller)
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
            MusicEmptyRouteView(title: "已下载")
        default:
            MusicEmptyRouteView(title: "资料库")
        }
    }
}

private struct MusicPlaylistsCategoryView: View {
    let controller: MusicLibraryHomeController
    @State private var bridge: MusicPlaylistBridge

    init(controller: MusicLibraryHomeController) {
        self.controller = controller
        _bridge = State(initialValue: MusicPlaylistBridge(playlist: controller.library.favoritePlaylist))
    }

    var body: some View {
        PlaylistsListView(library: bridge)
            .environment(\.songMenuActions, bridge.songMenuActions)
            .environment(\.collectionMenuActions, bridge.collectionMenuActions)
            .environment(\.songRowPlayback, bridge.playback)
            .environment(\.artworkLoadAction, ArtworkLoadAction(artworkProvider: bridge.artworkLoader))
    }
}

private struct MusicEmptyRouteView: View {
    let title: String

    var body: some View {
        ContentUnavailableView {
            Label("暂无\(title)", systemImage: "music.note.list")
        }
        .navigationTitle(title)
    }
}
