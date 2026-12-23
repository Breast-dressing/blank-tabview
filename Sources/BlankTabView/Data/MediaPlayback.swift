import AVFoundation
import Foundation
import SwiftUI

/// 生成可播放资源：本地文件直接播；WebDAV 远程文件带上 Basic Auth 头流式播放。
enum MediaPlayback {
    static func url(for item: MediaItem) -> URL? {
        if let localPath = item.localPath, !localPath.isEmpty {
            return URL(fileURLWithPath: localPath)
        }
        if let remoteURL = item.remoteURL, let url = URL(string: remoteURL) {
            return url
        }
        return nil
    }

    static func asset(for item: MediaItem) -> AVURLAsset? {
        guard let url = url(for: item) else { return nil }
        if item.localPath != nil {
            return AVURLAsset(url: url)
        }
        let headers = MediaCredentialStore.authorizationHeaders(for: item.connectionId)
        guard !headers.isEmpty else { return AVURLAsset(url: url) }
        return AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    }
}

/// 音乐播放控制（迷你播放器与正在播放页共用一个实例）。
@MainActor
final class MediaPlaybackController: ObservableObject {
    static let shared = MediaPlaybackController()

    @Published private(set) var currentItem: MediaItem?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    private init() {}

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    /// 只选中曲目、不开始播放（演示截图与切歌前使用）。
    func select(_ item: MediaItem) {
        cleanup()
        currentItem = item
        currentTime = 0
        duration = item.duration ?? 0
        isPlaying = false
    }

    func play(_ item: MediaItem) {
        if currentItem?.id == item.id {
            toggle()
            return
        }
        cleanup()
        currentItem = item
        currentTime = 0
        duration = item.duration ?? 0
        setupPlayer(for: item)
        if player == nil {
            // 演示数据没有真实文件时只切换选中态，避免点击无反馈。
            isPlaying = false
            return
        }
        player?.play()
        isPlaying = true
    }

    func toggle() {
        guard let item = currentItem else { return }
        if player == nil {
            setupPlayer(for: item)
        }
        guard let player else {
            isPlaying.toggle()
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func stop() {
        cleanup()
        currentItem = nil
        isPlaying = false
        currentTime = 0
        duration = 0
    }

    /// 拖动进度条：0...1。
    func seek(to fraction: Double) {
        guard let player, duration > 0 else { return }
        let seconds = min(max(fraction, 0), 1) * duration
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentTime = seconds
    }

    /// 快进 / 快退若干秒（正在播放页的 15 秒按钮）。
    func skip(by seconds: Double) {
        guard let player, duration > 0 else { return }
        let target = min(max(currentTime + seconds, 0), duration)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        currentTime = target
    }

    private func setupPlayer(for item: MediaItem) {
        guard let asset = MediaPlayback.asset(for: item) else { return }
        let playerItem = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: playerItem)
        self.player = player
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor in
                guard let self, seconds.isFinite else { return }
                self.currentTime = seconds
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                self?.currentTime = 0
                self?.player?.seek(to: .zero)
            }
        }
    }

    private func cleanup() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        player?.pause()
        player = nil
        timeObserver = nil
        endObserver = nil
    }
}
