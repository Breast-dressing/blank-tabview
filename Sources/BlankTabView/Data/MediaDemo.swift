import Foundation

/// 仅用于 CI 截图与界面核对的内置演示媒体库（不发起真实网络请求）。
enum MediaDemo {
    static let nasID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    static let alistID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    static let icloudID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!

    static var isEnabled: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        let flags = [
            "-demoVideo", "-demoMusic", "-demoPhotos", "-demoSources",
            "-demoVideoDetail", "-demoNowPlaying", "-demoPhotoViewer", "-demoMedia",
            "-demoAddSource", "-demoMusicLibrary", "-demoLyrics",
            "-demoMusicPlaylist", "-demoMusicSearch", "-demoMusicPlayer",
            "-demoProfile"
        ]
        return flags.contains { arguments.contains($0) }
    }

    static let lastScanAt = Date()

    static let connections: [MediaConnection] = {
        var nas = MediaConnection(
            id: nasID,
            name: "家庭 NAS（群晖）",
            kind: .webdav,
            baseURL: "https://nas.example.com:5006/",
            username: "media"
        )
        nas.lastScanAt = lastScanAt

        var alist = MediaConnection(
            id: alistID,
            name: "AList 网盘聚合",
            kind: .webdav,
            baseURL: "https://alist.example.com/dav/",
            username: "alist"
        )
        alist.lastScanAt = lastScanAt

        var icloud = MediaConnection(
            id: icloudID,
            name: "iCloud Drive",
            kind: .folder,
            localPathHint: "iCloud Drive/媒体"
        )
        icloud.lastScanAt = lastScanAt
        return [nas, alist, icloud]
    }()

    static let items: [MediaItem] = {
        videos + audios + images
    }()

    /// 演示截图用的「继续观看」进度，按最近播放时间排序。
    static let watchProgress: [String: MediaWatchProgress] = {
        let now = Date()
        return [
            "demo-video-5": MediaWatchProgress(
                position: 1080,
                duration: 3300,
                updatedAt: now.addingTimeInterval(-70)
            ),
            "demo-video-1": MediaWatchProgress(
                position: 4830,
                duration: 10140,
                updatedAt: now.addingTimeInterval(-190)
            ),
            "demo-video-3": MediaWatchProgress(
                position: 1338,
                duration: 9960,
                updatedAt: now.addingTimeInterval(-3700)
            )
        ]
    }()

    private static func day(_ daysAgo: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
    }

    private static let videos: [MediaItem] = {
        var list: [MediaItem] = []
        let specs: [(String, String, String, Double, String, String, String?, [String], String, String?)] = [
            ("星际穿越", "星际穿越.2014.2160p.BluRay.x265.mkv", "2014", 9.4,
             "一支探险队穿越虫洞，为人类寻找新的家园。时间与亲情的引力，在宇宙尺度上被无限放大。",
             "demo-poster-1", "demo-backdrop-1", ["科幻", "冒险", "剧情"], "169.0", nil),
            ("奥本海默", "奥本海默.2023.2160p.WEB-DL.H265.mkv", "2023", 8.8,
             "“原子弹之父”罗伯特·奥本海默在二战期间领导曼哈顿计划，改变了世界，也改变了自己的一生。",
             "demo-poster-2", "demo-backdrop-2", ["传记", "历史", "剧情"], "180.0", nil),
            ("沙丘2", "沙丘2.2024.1080p.WEB-DL.x264.mkv", "2024", 8.4,
             "保罗·厄崔迪与契妮携手踏上复仇之路，在预言、爱情与命运之间做出抉择。",
             "demo-poster-3", "demo-backdrop-3", ["科幻", "冒险", "剧情"], "166.0", nil),
            ("流浪地球2", "流浪地球2.2023.2160p.BluRay.x265.mkv", "2023", 8.3,
             "人类启动流浪地球计划，在太阳危机全面爆发前建造万座行星发动机，带着地球驶向新的恒星。",
             "demo-poster-4", nil, ["科幻", "灾难", "冒险"], "173.0", nil),
            ("最后生还者", "最后生还者.S01E05.1080p.WEB-DL.x264.mkv", "2023", 9.0,
             "文明崩塌二十年后，乔尔护送艾莉横跨美国，在废墟之上建立一段超越血缘的羁绊。",
             "demo-poster-5", "demo-backdrop-4", ["末日", "剧情", "冒险"], "55.0", "最后生还者"),
            ("怪奇物语", "怪奇物语.S04E09.2160p.NF.WEB-DL.mkv", "2022", 8.7,
             "霍金斯小镇的孩子们再次集结，面对来自颠倒世界的新威胁。",
             "demo-poster-6", nil, ["科幻", "悬疑", "惊悚"], "48.0", "怪奇物语")
        ]

        for (index, spec) in specs.enumerated() {
            var item = MediaItem(
                id: "demo-video-\(index + 1)",
                connectionId: nasID,
                path: "/影视/\(spec.1)",
                name: spec.1,
                kind: .video
            )
            item.title = spec.0
            item.year = spec.2
            item.rating = spec.3
            item.overview = spec.4
            item.posterAssetName = spec.5
            item.backdropAssetName = spec.6
            item.genres = spec.7
            // 演示数据里写的是分钟，MediaItem.duration 统一按秒保存。
            item.duration = (Double(spec.8) ?? 0) * 60
            item.showTitle = spec.9
            if spec.9 != nil {
                item.season = 1
                item.episode = index == 4 ? 5 : 9
            }
            item.modifiedAt = day(index * 2 + 1)
            item.metadataFetched = true
            list.append(item)
        }
        return list
    }()

    private static let audios: [MediaItem] = {
        let specs: [(String, String, String, String, Double, String)] = [
            ("夜航", "林间电台", "NIGHT FLIGHT", "Night Flight - 夜航.m4a", 248, "demo-album-1"),
            ("蓝色时刻", "Luna", "BLUE HOUR", "Blue Hour - 蓝色时刻.mp3", 214, "demo-album-2"),
            ("霓虹梦境", "城市光年", "NEON DREAMS", "Neon Dreams - 霓虹梦境.flac", 301, "demo-album-3"),
            ("晨雾", "Echo", "MORNING MIST", "Morning Mist - 晨雾.mp3", 196, "demo-album-4"),
            ("星河漫游", "林间电台", "NIGHT FLIGHT", "Night Flight - 星河漫游.m4a", 272, "demo-album-1")
        ]

        var list: [MediaItem] = []
        for (index, spec) in specs.enumerated() {
            var item = MediaItem(
                id: "demo-audio-\(index + 1)",
                connectionId: alistID,
                path: "/音乐/\(spec.3)",
                name: spec.3,
                kind: .audio
            )
            item.title = spec.0
            item.artist = spec.1
            item.album = spec.2
            item.duration = spec.4
            item.posterAssetName = spec.5
            item.modifiedAt = day(index + 4)
            list.append(item)
        }
        return list
    }()

    private static let images: [MediaItem] = {
        let offsets = [0, 1, 2, 3, 9, 10, 11, 12, 35, 36, 37, 38]
        var list = offsets.enumerated().map { index, offset in
            var item = MediaItem(
                id: "demo-image-\(index + 1)",
                connectionId: icloudID,
                path: "/照片/IMG_\(2041 + index).HEIC",
                name: "IMG_\(2041 + index).HEIC",
                kind: .image
            )
            item.posterAssetName = "demo-photo-\(index + 1)"
            item.modifiedAt = day(offset)
            item.size = Int64(2_400_000 + index * 133_000)
            return item
        }

        let ticketAssets = [
            "demo-backdrop-1", "demo-backdrop-2", "demo-backdrop-3", "demo-backdrop-4"
        ]
        for (index, asset) in ticketAssets.enumerated() {
            var item = MediaItem(
                id: "demo-ticket-\(index + 1)",
                connectionId: nasID,
                path: "/首页/票夹/票根-\(index + 1).jpg",
                name: "票根-\(index + 1).jpg",
                kind: .image
            )
            item.posterAssetName = asset
            item.modifiedAt = day(index)
            item.size = Int64(1_800_000 + index * 90_000)
            list.append(item)
        }

        let cardAssets = [
            "demo-poster-1", "demo-poster-2", "demo-poster-3", "demo-poster-4", "demo-poster-5"
        ]
        for (index, asset) in cardAssets.enumerated() {
            var item = MediaItem(
                id: "demo-card-\(index + 1)",
                connectionId: nasID,
                path: "/首页/卡册/小卡-\(index + 1).jpg",
                name: "小卡-\(index + 1).jpg",
                kind: .image
            )
            item.posterAssetName = asset
            item.modifiedAt = day(index + 2)
            item.size = Int64(1_200_000 + index * 70_000)
            list.append(item)
        }

        return list
    }()
}
