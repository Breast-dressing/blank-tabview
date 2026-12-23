import Foundation

/// 媒体类型：影视、音乐、图片。
enum MediaKind: String, Codable, CaseIterable, Hashable, Sendable {
    case video
    case audio
    case image

    var title: String {
        switch self {
        case .video: "视频"
        case .audio: "音乐"
        case .image: "图片"
        }
    }

    var systemImage: String {
        switch self {
        case .video: "play.rectangle"
        case .audio: "music.note"
        case .image: "photo"
        }
    }

    static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "avi", "webm", "ts", "flv", "wmv", "mpg", "mpeg", "3gp"
    ]
    static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "flac", "wav", "aiff", "ape", "ogg", "opus", "wma", "alac"
    ]
    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tif", "tiff", "dng", "raw"
    ]

    static func detect(fileExtension ext: String) -> MediaKind? {
        let lower = ext.lowercased()
        if videoExtensions.contains(lower) { return .video }
        if audioExtensions.contains(lower) { return .audio }
        if imageExtensions.contains(lower) { return .image }
        return nil
    }
}

/// 媒体源类型：WebDAV（NAS / 网盘）与系统文件（iCloud Drive、SMB、文件 App 内的其他网盘）。
enum MediaConnectionKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case webdav
    case folder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .webdav: "WebDAV"
        case .folder: "系统文件夹"
        }
    }

    var systemImage: String {
        switch self {
        case .webdav: "externaldrive.connected.to.line.below"
        case .folder: "folder"
        }
    }
}

/// 一个已保存的媒体源。密码不在这里，统一放 Keychain。
struct MediaConnection: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var kind: MediaConnectionKind
    /// WebDAV 根地址（集合 URL，建议以 / 结尾）。
    var baseURL: String = ""
    var username: String = ""
    /// 系统文件夹的安全作用域书签。
    var bookmark: Data?
    /// 仅用于展示的本地路径提示。
    var localPathHint: String = ""
    var autoScan: Bool = true
    var createdAt: Date = Date()
    var lastScanAt: Date?
    var lastError: String?

    var displayLocation: String {
        switch kind {
        case .webdav: baseURL
        case .folder: localPathHint.isEmpty ? "系统文件夹" : localPathHint
        }
    }
}

/// 扫描出来的一项媒体。海报 / 封面优先用本地缓存，其次网络地址，演示数据用内置资源。
struct MediaItem: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var connectionId: UUID?
    /// 在媒体源里的路径（WebDAV 为完整路径，文件夹为本地绝对路径）。
    var path: String
    var name: String
    var kind: MediaKind
    var size: Int64?
    var modifiedAt: Date?
    var remoteURL: String?
    var localPath: String?

    // 影视信息（Cinemeta / 本地解析）
    var title: String?
    var overview: String?
    var rating: Double?
    var year: String?
    var genres: [String] = []
    var showTitle: String?
    var season: Int?
    var episode: Int?
    var posterRemoteURL: String?
    var posterLocalPath: String?
    var backdropRemoteURL: String?
    var backdropLocalPath: String?
    /// 演示数据使用的 Asset 名称（海报 / 专辑封面 / 图片）。
    var posterAssetName: String?
    var backdropAssetName: String?
    var metadataFetched: Bool = false

    // 音乐信息（AVFoundation）
    var artist: String?
    var album: String?
    var duration: Double?

    var addedAt: Date = Date()

    var displayTitle: String { title ?? name }
    var displayArtist: String { artist ?? "未知艺术家" }
    var ratingText: String? { rating.map { String(format: "%.1f", $0) } }
    var subtitle: String? {
        if let showTitle, let season, let episode {
            return "\(showTitle) · 第\(season)季 第\(episode)集"
        }
        if let year, !year.isEmpty { return year }
        return nil
    }
}

struct MediaLibraryData: Codable {
    var connections: [MediaConnection] = []
    var items: [MediaItem] = []
}

/// WebDAV 连接预设：常见 NAS / WebDAV 网盘 / AList 聚合网关。
struct MediaSourcePreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let kind: MediaConnectionKind
    let nameHint: String
    let urlHint: String
    let detail: String

    static let all: [MediaSourcePreset] = [
        MediaSourcePreset(
            id: "custom",
            name: "自定义 WebDAV",
            kind: .webdav,
            nameHint: "我的 WebDAV",
            urlHint: "https://example.com/dav/",
            detail: "填入服务商提供的 WebDAV 根地址。"
        ),
        MediaSourcePreset(
            id: "synology",
            name: "群晖 Synology",
            kind: .webdav,
            nameHint: "群晖 NAS",
            urlHint: "https://192.168.1.10:5006/",
            detail: "在「套件中心」安装 WebDAV Server，并启用 HTTPS（默认 5006 端口）。"
        ),
        MediaSourcePreset(
            id: "qnap",
            name: "威联通 QNAP",
            kind: .webdav,
            nameHint: "QNAP NAS",
            urlHint: "https://192.168.1.10:8081/",
            detail: "在 App Center 安装 WebDAV，使用 HTTPS 端口（默认 8081）。"
        ),
        MediaSourcePreset(
            id: "truenas",
            name: "TrueNAS",
            kind: .webdav,
            nameHint: "TrueNAS",
            urlHint: "https://192.168.1.10:8080/",
            detail: "在 TrueNAS 中启用 WebDAV 共享，使用面板里设置的地址和端口。"
        ),
        MediaSourcePreset(
            id: "nextcloud",
            name: "Nextcloud / ownCloud",
            kind: .webdav,
            nameHint: "Nextcloud",
            urlHint: "https://cloud.example.com/remote.php/dav/files/用户名/",
            detail: "地址末尾保留用户名与斜杠，例如 /remote.php/dav/files/alice/。"
        ),
        MediaSourcePreset(
            id: "jianguoyun",
            name: "坚果云",
            kind: .webdav,
            nameHint: "坚果云",
            urlHint: "https://dav.jianguoyun.com/dav/",
            detail: "在坚果云「账户信息 → 安全选项 → 应用密码」生成 WebDAV 专用密码。"
        ),
        MediaSourcePreset(
            id: "alist",
            name: "AList（百度 / 阿里 / 夸克 / 115）",
            kind: .webdav,
            nameHint: "AList 网盘聚合",
            urlHint: "http://192.168.1.10:5244/dav/",
            detail: "在 AList 后台启用 WebDAV 并挂载各家网盘，再把 AList 的 WebDAV 地址填在这里。"
        )
    ]
}
