import Foundation
import SwiftUI

public extension EnvironmentValues {
    /// Host name for animated cover wordmarks and playlist attribution.
    @Entry var musicAppName: String = ProcessInfo.processInfo.processName
}

/// Source-compatible names for the primary MusicUIPages entry points.
public typealias MusicUILibraryHomeView = LibraryHomeView
public typealias MusicUIHomeFeedView = HomeFeedView
public typealias MusicUISearchPageView = SearchPageView
public typealias MusicUISearchCategoryPage = SearchCategoryPage
public typealias MusicUICollectionDetailView = CollectionDetailView
public typealias MusicUIPlaylistDetailView = PlaylistDetailView
public typealias MusicUIArtistDetailView = ArtistDetailView
public typealias MusicUITrackItem = LibrarySongItem
public typealias MusicUIShelfItem = LibraryShelfItem
public typealias MusicUIRoute = LibraryRoute
public typealias MusicUIHomeContentModel = HomeContentModel
public typealias MusicUISearchPageModel = SearchPageModel
