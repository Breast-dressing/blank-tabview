import Foundation

/// 音乐页的确定性演示内容：不依赖网络，供 CI 截图与离线预览使用。
enum MusicDemoData {
    static var isEnabled: Bool { MediaDemo.isEnabled }

    static let tracks: [MusicTrack] = MediaDemo.items
        .filter { $0.kind == .audio }
        .map(MusicTrack.local)

    static var newSongs: [MusicTrack] {
        tracks
    }

    static var recommendedPlaylists: [MusicPlaylist] {
        [
            makePlaylist(
                id: "demo-daily",
                title: "每日推荐",
                creator: "NeoMusic 每日精选",
                detail: "根据你的口味，从夜晚电台到霓虹城市。",
                indices: [0, 1, 2, 3, 4]
            ),
            makePlaylist(
                id: "demo-similar",
                title: "相似歌曲",
                creator: "根据近期聆听",
                detail: "和你喜欢的歌一起，慢慢飘进夜色。",
                indices: [0, 4, 1, 3]
            ),
            makePlaylist(
                id: "demo-night",
                title: "夜航电台",
                creator: "林间电台",
                detail: "适合夜晚戴上耳机的低频与氛围。",
                indices: [0, 4]
            ),
            makePlaylist(
                id: "demo-neon",
                title: "霓虹城市场景",
                creator: "城市光年",
                detail: "合成器、鼓点与凌晨两点的街道。",
                indices: [2, 1, 3]
            ),
            makePlaylist(
                id: "demo-focus",
                title: "专注写作",
                creator: "资料库精选",
                detail: "不打扰思路的安静旋律。",
                indices: [3, 0]
            )
        ]
    }

    static var libraryPlaylists: [MusicPlaylist] {
        [
            makePlaylist(
                id: "demo-user-night",
                title: "深夜写作",
                creator: "我的歌单",
                detail: nil,
                indices: [0, 3, 4],
                userCreated: true
            ),
            makePlaylist(
                id: "demo-user-commute",
                title: "通勤路上",
                creator: "我的歌单",
                detail: nil,
                indices: [2, 1],
                userCreated: true
            )
        ]
    }

    static var favorites: [MusicTrack] {
        [0, 2].compactMap { index in
            tracks.indices.contains(index) ? tracks[index] : nil
        }
    }

    static func lyrics(for track: MusicTrack) -> MusicLyrics? {
        switch track.title {
        case "夜航":
            return MusicLyricsParser.parse(
                original: nightFlightLRC,
                translation: nightFlightTranslation,
                source: "演示歌词"
            )
        case "星河漫游":
            return MusicLyricsParser.parse(
                original: galaxyLRC,
                translation: "",
                source: "演示歌词"
            )
        default:
            return nil
        }
    }

    private static func makePlaylist(
        id: String,
        title: String,
        creator: String,
        detail: String?,
        indices: [Int],
        userCreated: Bool = false
    ) -> MusicPlaylist {
        let items = indices.compactMap { tracks.indices.contains($0) ? tracks[$0] : nil }
        return MusicPlaylist(
            id: id,
            title: title,
            creator: creator,
            detail: detail,
            artworkURL: nil,
            trackCount: items.count,
            tracks: items,
            onlineID: nil,
            isUserCreated: userCreated,
            isFavorites: false,
            isAlbum: false,
            createdAt: userCreated ? Date() : nil
        )
    }

    private static let nightFlightLRC = """
    [00:00.00]夜航
    [00:04.00]林间电台
    [00:16.00]夜色把城市的灯揉碎
    [00:31.00]风从舷窗外慢慢后退
    [00:47.00]我把没有说出口的话
    [01:03.00]交给云层收好
    [01:19.00]在没有星星的夜里
    [01:36.00]仍然向着你的方向飞行
    [01:55.00]仪表盘的微光
    [02:13.00]替我们记住彼此的频率
    [02:34.00]穿过安静的电流
    [02:53.00]这一程不问归期
    [03:14.00]只把耳朵借给风
    [03:36.00]直到天边泛起蓝色
    [03:57.00]夜航，仍在继续
    """

    private static let nightFlightTranslation = """
    [00:16.00]The city lights are scattered by the night
    [00:31.00]The wind falls back outside the window
    [00:47.00]I give the words I never said
    [01:03.00]to the clouds to keep
    [01:19.00]On a night without stars
    [01:36.00]I'm still flying toward you
    [01:55.00]The faint glow of the panel
    [02:13.00]remembers our frequency
    [02:34.00]Through the quiet current
    [02:53.00]No asking where this journey ends
    [03:14.00]I only lend my ears to the wind
    [03:36.00]Until the horizon turns blue
    [03:57.00]Night flight, still going on
    """

    private static let galaxyLRC = """
    [00:00.00]星河漫游
    [00:08.00]一颗星落在你的窗台
    [00:26.00]我们沿着光的轨迹慢慢走
    [00:45.00]把今天折成一艘小纸船
    [01:05.00]放进漫长而温柔的银河
    [01:25.00]不用急着抵达
    [01:46.00]此刻的风会替我们记得
    """
}
