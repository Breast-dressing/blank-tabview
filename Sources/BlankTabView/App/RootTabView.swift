import MusicUI
import SwiftUI

struct RootTabView: View {
    @State private var selection: AppTab = AppTab.launchTab
    @State private var playerModel = MusicPlayerHostModel()
    @State private var showNowPlaying = false
    @State private var nowPlayingPage: MusicNowPlayingPage = .artwork
    @State private var nowPlayingPageRequest: NowPlayingPageRequest?
    @State private var musicNavigation = MusicLibraryNavigationState()

    /// The four-tab shell. The original MusicUI player popup is attached here,
    /// at the same level as the app tab shell, so the bar sits above the
    /// tab bar and the expanded player covers the shell instead of living in
    /// the music tab's content. MusicUIPlayerPopup itself always presents its
    /// bar (with an empty "not playing" state), so the modifier is only mounted
    /// while MusicUI has a synced presented song; the bar still stays visible
    /// when paused. Using the presented track (instead of the backing store's
    /// track) also avoids mounting the popup before its PlayerState is ready,
    /// which would close the full player when it opens immediately.
    private var tabs: some View {
        Group {
            if playerModel.playerState.presentedTrack != nil {
                tabsContent
                    .modifier(MusicPlayerPopupModifier(
                        isPresented: $showNowPlaying,
                        model: playerModel,
                        initialPage: nowPlayingPage,
                        pageRequest: nowPlayingPageRequest
                    ))
            } else {
                tabsContent
            }
        }
        .environment(playerModel.playerState)
        .environment(playerModel.services.actions)
        .environment(\.songPlaybackIndicatorsActive, !showNowPlaying)
        .environment(musicNavigation)
        .background(MusicAddToPlaylistPresenter(center: playerModel.addCenter))
        .overlay {
            MusicPlaybackErrorAlert(enabled: !showNowPlaying)
        }
        .onChange(of: playerModel.playerState.presentedTrack == nil) { _, isEmpty in
            if isEmpty {
                showNowPlaying = false
            }
        }
    }

    private var tabsContent: some View {
        TabView(selection: $selection) {
            Tab(AppTab.profile.title, systemImage: AppTab.profile.systemImage, value: .profile) {
                ProfilePage()
            }
            Tab(AppTab.video.title, systemImage: AppTab.video.systemImage, value: .video) {
                VideoLibraryView()
            }
            Tab(AppTab.music.title, systemImage: AppTab.music.systemImage, value: .music) {
                MusicLibraryView()
            }
            Tab(AppTab.photos.title, systemImage: AppTab.photos.systemImage, value: .photos) {
                PhotoLibraryView()
            }
        }
    }

    var body: some View {
        tabs
        .task {
            await MediaHub.shared.start()
        }
    }

}
