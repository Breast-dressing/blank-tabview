import Foundation

/// TabView 的页面：首页、我的、视频、音乐、图片、搜索。
enum AppTab: String, CaseIterable, Identifiable {
    case home
    case profile
    case video
    case music
    case photos
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "首页"
        case .profile: "我的"
        case .video: "视频"
        case .music: "音乐"
        case .photos: "图片"
        case .search: "搜索"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .profile: "person"
        case .video: "play.rectangle"
        case .music: "music.note"
        case .photos: "photo.on.rectangle"
        case .search: "magnifyingglass"
        }
    }

    /// 截图 / 自动化用：启动参数 `-startTab profile` 指定首个页面。
    static var launchTab: AppTab {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-startTab"), index + 1 < args.count,
           let tab = AppTab(rawValue: args[index + 1]) {
            return tab
        }
        // 首页为空白占位，默认进入有内容的「我的」页。
        return .profile
    }
}
