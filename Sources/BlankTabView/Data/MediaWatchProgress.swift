import Combine
import Foundation

/// 单部影视的观看进度，供「继续观看」和断点续播使用。
struct MediaWatchProgress: Codable, Hashable, Sendable {
    var position: Double
    var duration: Double
    var updatedAt: Date

    var fraction: Double {
        guard duration > 0, position.isFinite else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    var isFinished: Bool {
        guard duration > 0 else { return false }
        return fraction >= 0.95
    }
}

struct ContinueWatchingEntry: Identifiable, Hashable {
    let item: MediaItem
    let progress: MediaWatchProgress

    var id: String { item.id }
}

/// 观看进度存储：影视页展示「继续观看」，播放页定期写回，退出 App 后仍可恢复。
@MainActor
final class MediaWatchProgressStore: ObservableObject {
    static let shared = MediaWatchProgressStore()

    @Published private(set) var entries: [String: MediaWatchProgress]

    private init() {
        if MediaDemo.isEnabled {
            entries = MediaDemo.watchProgress
        } else {
            entries = MediaLibraryStore.loadWatchProgress()
        }
    }

    func entry(for itemID: String) -> MediaWatchProgress? {
        entries[itemID]
    }

    func position(for itemID: String) -> Double {
        entries[itemID]?.position ?? 0
    }

    func record(itemID: String, position: Double, duration: Double) {
        var resolvedDuration = duration
        if resolvedDuration <= 0 {
            resolvedDuration = entries[itemID]?.duration ?? 0
        }
        let progress = MediaWatchProgress(
            position: max(position, 0),
            duration: max(resolvedDuration, 0),
            updatedAt: Date()
        )
        if progress.isFinished {
            entries.removeValue(forKey: itemID)
        } else {
            entries[itemID] = progress
        }
        if !MediaDemo.isEnabled {
            MediaLibraryStore.saveWatchProgress(entries)
        }
    }

    /// 「继续观看」按最近播放排序，过滤已看完的条目。
    func continueEntries(from videos: [MediaItem]) -> [ContinueWatchingEntry] {
        videos.compactMap { item in
            guard let progress = entries[item.id], !progress.isFinished else { return nil }
            return ContinueWatchingEntry(item: item, progress: progress)
        }
        .sorted { $0.progress.updatedAt > $1.progress.updatedAt }
    }
}
