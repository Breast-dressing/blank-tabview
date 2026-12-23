import Foundation
import SwiftUI

/// 媒体库中枢：连接管理、自动扫描、影视信息补齐与播放地址解析。
@MainActor
final class MediaHub: ObservableObject {
    static let shared = MediaHub()

    @Published private(set) var connections: [MediaConnection] = []
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isScanning = false
    @Published private(set) var scanStatus = ""
    @Published private(set) var metadataStatus = ""
    @Published private(set) var lastScanAt: Date?

    let isDemoMode: Bool
    private var started = false

    private init() {
        self.isDemoMode = MediaDemo.isEnabled
    }

    var videos: [MediaItem] { items.filter { $0.kind == .video } }
    var audios: [MediaItem] { items.filter { $0.kind == .audio } }
    var images: [MediaItem] { items.filter { $0.kind == .image } }

    var hasConnections: Bool { !connections.isEmpty }

    // MARK: - 生命周期

    func start() async {
        guard !started else { return }
        started = true

        if isDemoMode {
            connections = MediaDemo.connections
            items = MediaDemo.items
            lastScanAt = MediaDemo.lastScanAt
            return
        }

        let library = MediaLibraryStore.load()
        connections = library.connections
        items = library.items
        for connection in connections where connection.kind == .folder {
            _ = try? MediaFolderAccess.shared.activate(connection)
        }
        Task { await scanAll(force: false) }
    }

    // MARK: - 连接管理

    func add(_ connection: MediaConnection) {
        connections.append(connection)
        if connection.kind == .folder {
            _ = try? MediaFolderAccess.shared.activate(connection)
        }
        persist()
        Task { await scanAll(force: true) }
    }

    func remove(_ connection: MediaConnection) {
        connections.removeAll { $0.id == connection.id }
        items.removeAll { $0.connectionId == connection.id }
        MediaCredentialStore.delete(for: connection.id)
        if connection.kind == .folder {
            MediaFolderAccess.shared.deactivate(connection.id)
        }
        persist()
    }

    func count(for connection: MediaConnection, kind: MediaKind? = nil) -> Int {
        items.filter { item in
            item.connectionId == connection.id && (kind == nil || item.kind == kind)
        }.count
    }

    func connection(for id: UUID?) -> MediaConnection? {
        guard let id else { return nil }
        return connections.first { $0.id == id }
    }

    // MARK: - 扫描

    /// force = false 时只扫描 30 分钟内没扫描过的连接。
    func scanAll(force: Bool) async {
        guard !isScanning, !isDemoMode else { return }

        let now = Date()
        let targets = connections.filter { connection in
            guard connection.autoScan || force else { return false }
            guard !force, let last = connection.lastScanAt else { return true }
            return now.timeIntervalSince(last) > 1800
        }
        guard !targets.isEmpty else { return }

        isScanning = true
        defer {
            isScanning = false
            scanStatus = ""
        }

        for connection in targets {
            scanStatus = "正在扫描 \(connection.name)…"
            do {
                let result = try await MediaScanner.scan(connection: connection)
                items.removeAll { $0.connectionId == connection.id }
                items.append(contentsOf: result.items)
                updateConnection(connection.id) { current in
                    current.lastScanAt = Date()
                    current.lastError = result.skippedDirectories > 0
                        ? "\(result.skippedDirectories) 个目录无法读取"
                        : nil
                }
                lastScanAt = Date()
            } catch {
                updateConnection(connection.id) { current in
                    current.lastScanAt = Date()
                    current.lastError = error.localizedDescription
                }
            }
            persist()
        }

        await enrichVideoMetadata()
        await enrichAudioMetadata()
        persist()
    }

    private func updateConnection(_ id: UUID, _ mutate: (inout MediaConnection) -> Void) {
        guard let index = connections.firstIndex(where: { $0.id == id }) else { return }
        var copy = connections[index]
        mutate(&copy)
        connections[index] = copy
    }

    private func updateItem(id: String, _ mutate: (inout MediaItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var copy = items[index]
        mutate(&copy)
        items[index] = copy
    }

    private func persist() {
        guard !isDemoMode else { return }
        MediaLibraryStore.save(MediaLibraryData(connections: connections, items: items))
    }

    // MARK: - 影视信息自动补齐

    private func enrichVideoMetadata() async {
        let pending = items.filter { $0.kind == .video && !$0.metadataFetched }
        guard !pending.isEmpty else { return }

        let queue = Array(pending.prefix(80))
        metadataStatus = "正在匹配影视信息… 0/\(queue.count)"
        for (offset, item) in queue.enumerated() {
            let metadata = await MediaMetadataService.lookup(for: item)
            updateItem(id: item.id) { current in
                current.metadataFetched = true
                guard let metadata else { return }
                current.title = metadata.title
                current.overview = metadata.overview
                current.rating = metadata.rating
                current.year = metadata.year
                current.genres = metadata.genres
                current.showTitle = metadata.showTitle
                current.season = metadata.season
                current.episode = metadata.episode
                current.posterRemoteURL = metadata.posterURL
                current.backdropRemoteURL = metadata.backdropURL
            }
            metadataStatus = "正在匹配影视信息… \(offset + 1)/\(queue.count)"
            if (offset + 1) % 8 == 0 { persist() }
        }
        metadataStatus = ""
    }

    // MARK: - 音乐信息补齐（本地文件）

    private func enrichAudioMetadata() async {
        let pending = items.filter { $0.kind == .audio && $0.title == nil && $0.localPath != nil }
        guard !pending.isEmpty else { return }

        for item in pending.prefix(80) {
            guard let path = item.localPath else { continue }
            let info = await MediaAudioMetadata.load(url: URL(fileURLWithPath: path))
            guard info.hasContent else { continue }
            var artworkPath: String?
            if let data = info.artworkData {
                artworkPath = MediaImageStore.saveArtwork(data, id: item.id)
            }
            updateItem(id: item.id) { current in
                current.title = info.title
                current.artist = info.artist
                current.album = info.album
                current.duration = info.duration
                if let artworkPath { current.posterLocalPath = artworkPath }
            }
        }
    }
}
