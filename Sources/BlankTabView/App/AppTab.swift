import Foundation

/// TabView 的页面：首页、影视、音乐、图片。
enum AppTab: String, CaseIterable, Identifiable {
    case profile
    case video
    case music
    case photos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .profile: "首页"
        case .video: "影视"
        case .music: "音乐"
        case .photos: "图片"
        }
    }

    var systemImage: String {
        switch self {
        case .profile: "house"
        case .video: "play.rectangle"
        case .music: "music.note"
        case .photos: "photo.on.rectangle"
        }
    }

    /// 截图 / 自动化用：启动参数 `-startTab profile` 指定首个页面。
    static var launchTab: AppTab {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-startTab"), index + 1 < args.count,
           let tab = AppTab(rawValue: args[index + 1]) {
            return tab
        }
        // 默认进入「首页」页。
        return .profile
    }
}
