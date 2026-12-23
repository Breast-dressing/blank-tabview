import Foundation

struct MediaScanResult: Sendable {
    var items: [MediaItem]
    /// 无法读取的目录数量。
    var skippedDirectories: Int = 0
}

/// 系统文件夹（iCloud Drive、文件 App 中的 SMB / 网盘位置）的安全作用域访问。
@MainActor
final class MediaFolderAccess {
    static let shared = MediaFolderAccess()

    private var active: [UUID: URL] = [:]

    private init() {}

    /// 解析书签并保持访问权限到 App 退出（或连接被删除）。
    @discardableResult
    func activate(_ connection: MediaConnection) throws -> URL {
        if let url = active[connection.id] { return url }
        guard let bookmark = connection.bookmark else {
            throw MediaSourceError("这个文件夹没有保存访问书签，请删除后重新添加")
        }
        var stale = false
        let url = try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope, .withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        _ = url.startAccessingSecurityScopedResource()
        active[connection.id] = url
        return url
    }

    func deactivate(_ id: UUID) {
        guard let url = active.removeValue(forKey: id) else { return }
        url.stopAccessingSecurityScopedResource()
    }

    /// 从文件选择器拿到的 URL 创建可持久化的书签。
    static func bookmark(for url: URL) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        return try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }
}

/// 递归扫描：WebDAV 走 PROPFIND，系统文件夹走 FileManager。
enum MediaScanner {
    static let maxItems = 20_000
    private static let maxDirectories = 4_000
    private static let maxDepth = 12

    private static let ignoredDirectoryNames: Set<String> = [
        "@eadir", "@recycle", "#recycle", "@recently-snapshot", "#snapshot",
        "lost+found", "system volume information", "$recycle.bin", ".trash",
        ".trash-1000", "@tmp", ".snapshots"
    ]

    static func scan(connection: MediaConnection) async throws -> MediaScanResult {
        switch connection.kind {
        case .webdav:
            return try await scanWebDAV(connection)
        case .folder:
            let root = try await MediaFolderAccess.shared.activate(connection)
            return await scanFolder(root: root, connection: connection)
        }
    }

    // MARK: - WebDAV

    private static func scanWebDAV(_ connection: MediaConnection) async throws -> MediaScanResult {
        let client = try WebDAVClient(connection: connection)
        let root = client.baseURL
        var pending: [(url: URL, depth: Int)] = [(root, 0)]
        var visited = Set<String>()
        var items: [MediaItem] = []
        var skipped = 0
        var processedDirectories = 0

        while !pending.isEmpty, items.count < maxItems, processedDirectories < maxDirectories {
            let next = pending.removeFirst()
            let key = next.url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if visited.contains(key) { continue }
            visited.insert(key)
            processedDirectories += 1

            let entries: [WebDAVEntry]
            do {
                entries = try await client.list(next.url)
            } catch {
                if next.depth == 0 {
                    throw error
                }
                skipped += 1
                continue
            }

            for entry in entries {
                guard !shouldSkip(entry.name) else { continue }
                if entry.isDirectory {
                    if next.depth < maxDepth {
                        pending.append((entry.url, next.depth + 1))
                    }
                    continue
                }
                guard let kind = MediaKind.detect(extension: entry.url.pathExtension) else { continue }
                let path = entry.url.path
                var item = MediaItem(
                    id: connection.id.uuidString + "|" + path,
                    connectionId: connection.id,
                    path: path,
                    name: entry.name,
                    kind: kind,
                    size: entry.size,
                    modifiedAt: entry.modifiedAt,
                    remoteURL: entry.url.absoluteString
                )
                item.addedAt = Date()
                items.append(item)
                if items.count >= maxItems { break }
            }
        }

        return MediaScanResult(items: items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, skippedDirectories: skipped)
    }

    // MARK: - 系统文件夹

    private static func scanFolder(root: URL, connection: MediaConnection) async -> MediaScanResult {
        await Task.detached(priority: .utility) {
            var items: [MediaItem] = []
            var skipped = 0
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey]
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in
                    skipped += 1
                    return true
                }
            ) else {
                return MediaScanResult(items: [], skippedDirectories: 1)
            }

            for case let fileURL as URL in enumerator {
                if items.count >= maxItems { break }
                let name = fileURL.lastPathComponent
                if shouldSkip(name) { continue }
                if enumerator.level > maxDepth { continue }
                let values = try? fileURL.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true else { continue }
                guard let kind = MediaKind.detect(extension: fileURL.pathExtension) else { continue }
                let path = fileURL.path
                let size = values?.fileSize.map { Int64($0) }
                let item = MediaItem(
                    id: connection.id.uuidString + "|" + path,
                    connectionId: connection.id,
                    path: path,
                    name: name,
                    kind: kind,
                    size: size,
                    modifiedAt: values?.contentModificationDate,
                    localPath: path
                )
                items.append(item)
            }

            let sorted = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return MediaScanResult(items: sorted, skippedDirectories: skipped)
        }.value
    }

    private static func shouldSkip(_ name: String) -> Bool {
        guard !name.isEmpty else { return true }
        if name.hasPrefix(".") { return true }
        return ignoredDirectoryNames.contains(name.lowercased())
    }
}
