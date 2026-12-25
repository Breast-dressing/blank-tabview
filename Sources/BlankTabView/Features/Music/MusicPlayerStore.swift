import AVFoundation
import Combine
import Foundation

enum MusicRepeatMode: String {
    case off
    case all
    case one

    var symbol: String {
        switch self {
        case .off: "repeat"
        case .all: "repeat"
        case .one: "repeat.1"
        }
    }

    var isActive: Bool { self != .off }
}

/// 本地 / 在线曲目共用的音乐播放器、播放队列与播放状态。
@MainActor
final class MusicPlayerStore: ObservableObject {
    static let shared = MusicPlayerStore()

    @Published private(set) var queue: [MusicTrack] = []
    @Published private(set) var currentTrack: MusicTrack?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isLoading = false
    @Published private(set) var qualityLabel: String?
    @Published var repeatMode: MusicRepeatMode = .all
    @Published var isShuffled = false
    @Published var volume: Double = 0.8 {
        didSet { player.volume = Float(min(max(volume, 0), 1)) }
    }
    @Published var errorMessage: String?

    private let player = AVPlayer()
    private(set) var currentIndex: Int?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var demoTask: Task<Void, Never>?
    private var loadGeneration = 0
    private var isSimulated = false
    private let isDemo = MusicDemoData.isEnabled

    private init() {
        player.volume = Float(volume)
        player.automaticallyWaitsToMinimizeStalling = true
        configureAudioSession()
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isSimulated, self.isPlaying else { return }
                let seconds = time.seconds
                guard seconds.isFinite else { return }
                self.currentTime = max(0, min(seconds, self.duration > 0 ? self.duration : seconds))
            }
        }
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    var remainingTime: Double {
        max(duration - currentTime, 0)
    }

    // MARK: - 播放控制

    /// 仅选中曲目，不开始播放（演示截图与迷你播放器初始态使用）。
    func select(_ track: MusicTrack, in queue: [MusicTrack]? = nil) {
        let nextQueue = queue?.isEmpty == false ? queue! : [track]
        self.queue = nextQueue
        currentIndex = nextQueue.firstIndex { $0.id == track.id } ?? 0
        currentTrack = track
        duration = max(track.duration, 0)
        currentTime = 0
        isPlaying = false
        isLoading = false
        qualityLabel = track.qualityLabel ?? (track.isLocal ? "本地" : "在线")
        errorMessage = nil
        tearDownPlayback()
    }

    func play(_ track: MusicTrack, in queue: [MusicTrack]? = nil) {
        let nextQueue = queue?.isEmpty == false ? queue! : (self.queue.contains { $0.id == track.id } ? self.queue : [track])
        if currentTrack?.id == track.id,
           self.queue.map(\.id) == nextQueue.map(\.id) {
            if isSimulated {
                togglePlayback()
            } else if currentTime >= max(duration - 0.5, 0) {
                seek(to: 0)
                startCurrent(at: 0)
            } else {
                togglePlayback()
            }
            return
        }
        self.queue = nextQueue
        currentIndex = nextQueue.firstIndex { $0.id == track.id } ?? 0
        begin(track, autoplay: true, seek: 0)
    }

    func play(tracks: [MusicTrack], shuffled: Bool = false, at index: Int = 0) {
        guard !tracks.isEmpty else { return }
        isShuffled = shuffled
        queue = tracks
        let target: Int
        if shuffled, tracks.count > 1 {
            target = Int.random(in: 0..<tracks.count)
        } else {
            target = min(max(index, 0), tracks.count - 1)
        }
        currentIndex = target
        begin(tracks[target], autoplay: true, seek: 0)
    }

    func togglePlayback() {
        guard let track = currentTrack else { return }
        if isSimulated {
            if !isPlaying, currentTime >= max(duration - 0.5, 0) {
                currentTime = 0
            }
            isPlaying.toggle()
            if isPlaying { startDemoTicker() } else { demoTask?.cancel() }
            return
        }
        if player.currentItem != nil {
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                if currentTime >= max(duration - 0.5, 0) {
                    currentTime = 0
                    player.seek(to: .zero)
                }
                activateAudioSession()
                player.play()
                isPlaying = true
            }
            return
        }
        guard !isLoading else { return }
        let start = currentTime >= max(duration - 0.5, 0) ? 0 : currentTime
        begin(track, autoplay: true, seek: start)
    }

    func playNext(_ track: MusicTrack) {
        if queue.isEmpty {
            queue = [track]
            if currentTrack == nil { select(track, in: queue) }
            return
        }
        let insertion = min((currentIndex ?? 0) + 1, queue.count)
        queue.insert(track, at: insertion)
    }

    func appendToQueue(_ track: MusicTrack) {
        queue.append(track)
    }

    func playQueueItem(at index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        begin(queue[index], autoplay: true, seek: 0)
    }

    func removeQueueItem(at index: Int) {
        guard queue.indices.contains(index), index > (currentIndex ?? -1) else { return }
        queue.remove(at: index)
    }

    func moveQueueItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        let start = (currentIndex ?? -1) + 1
        guard queue.indices.contains(start) else { return }
        var tail = Array(queue[start...])
        guard source.allSatisfy(tail.indices.contains), (0...tail.count).contains(destination) else { return }
        tail.move(fromOffsets: source, toOffset: destination)
        queue.replaceSubrange(start..., with: tail)
    }

    func next() {
        advance(automatic: false)
    }

    func previous() {
        guard !queue.isEmpty, let current = currentTrack else { return }
        if currentTime > 5 {
            seek(to: 0)
            return
        }
        let target: Int
        if isShuffled, queue.count > 1 {
            target = randomIndex(excluding: currentIndex)
        } else {
            let index = currentIndex ?? 0
            target = index <= 0 ? queue.count - 1 : index - 1
        }
        currentIndex = target
        begin(queue[target], autoplay: true, seek: 0)
    }

    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        let clamped = min(max(fraction, 0), 1)
        let seconds = clamped * duration
        currentTime = seconds
        if isSimulated { return }
        if player.currentItem != nil {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
    }

    func skip(by seconds: Double) {
        guard duration > 0 else { return }
        let target = min(max(currentTime + seconds, 0), duration)
        currentTime = target
        if isSimulated { return }
        if player.currentItem != nil {
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        }
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func toggleShuffle() {
        isShuffled.toggle()
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - 加载与播放

    private func startCurrent(at seconds: Double) {
        guard let track = currentTrack else { return }
        begin(track, autoplay: true, seek: seconds)
    }

    private func begin(_ track: MusicTrack, autoplay: Bool, seek: Double) {
        tearDownPlayback()
        currentTrack = track
        duration = max(track.duration, 0)
        currentTime = min(max(seek, 0), duration)
        isPlaying = false
        isLoading = track.isOnline
        qualityLabel = track.qualityLabel ?? (track.isLocal ? "本地" : "在线")
        errorMessage = nil
        loadGeneration += 1
        let generation = loadGeneration

        if let item = track.localItem, let asset = MediaPlayback.asset(for: item) {
            startAVPlayer(asset: asset, autoplay: autoplay, seek: currentTime, generation: generation)
        } else if track.isLocal {
            if isDemo {
                startSimulated(track, autoplay: autoplay, seek: currentTime)
            } else {
                isLoading = false
                errorMessage = MusicPlaybackError.noSource.localizedDescription
            }
        } else if track.isOnline {
            Task { [weak self] in
                await self?.loadOnline(track: track, generation: generation, autoplay: autoplay, seek: currentTime)
            }
        } else {
            isLoading = false
            errorMessage = MusicPlaybackError.noSource.localizedDescription
        }
    }

    private func loadOnline(track: MusicTrack, generation: Int, autoplay: Bool, seek: Double) async {
        guard let id = track.onlineID else {
            if generation == loadGeneration {
                isLoading = false
                errorMessage = MusicPlaybackError.noSource.localizedDescription
            }
            return
        }
        do {
            let url = try await NeteaseMusicAPI.streamURL(songID: id)
            guard generation == loadGeneration, currentTrack?.id == track.id else { return }
            isLoading = false
            qualityLabel = "高品质"
            startAVPlayer(
                asset: AVURLAsset(url: url),
                autoplay: autoplay,
                seek: seek,
                generation: generation
            )
        } catch is CancellationError {
        } catch {
            guard generation == loadGeneration else { return }
            isLoading = false
            isPlaying = false
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func startAVPlayer(asset: AVAsset, autoplay: Bool, seek: Double, generation: Int) {
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        isLoading = false
        isSimulated = false
        observe(item: item)
        if autoplay {
            activateAudioSession()
            player.play()
            isPlaying = true
        }
        if seek > 0 {
            player.seek(to: CMTime(seconds: seek, preferredTimescale: 600))
        }
        Task { [weak self] in
            let loaded = try? await asset.load(.duration)
            guard let seconds = loaded?.seconds, seconds.isFinite, seconds > 0 else { return }
            await MainActor.run {
                guard let self, generation == self.loadGeneration,
                      let current = self.currentTrack, !self.isSimulated else { return }
                self.duration = max(self.duration, seconds)
                _ = current
            }
        }
    }

    private func startSimulated(_ track: MusicTrack, autoplay: Bool, seek: Double) {
        isSimulated = true
        isLoading = false
        duration = max(track.duration, 1)
        currentTime = min(max(seek, 0), duration)
        qualityLabel = track.qualityLabel ?? "高品质"
        isPlaying = autoplay
        if autoplay { startDemoTicker() }
    }

    private func observe(item: AVPlayerItem) {
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleTrackEnd() }
        }
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription
            Task { @MainActor in self?.handlePlaybackFailure(message) }
        }
    }

    private func handlePlaybackFailure(_ detail: String?) {
        guard !isSimulated else { return }
        isPlaying = false
        isLoading = false
        errorMessage = detail ?? MusicPlaybackError.noSource.localizedDescription
    }

    private func handleTrackEnd() {
        guard let track = currentTrack else { return }
        if repeatMode == .one {
            if isSimulated {
                currentTime = 0
                isPlaying = true
                startDemoTicker()
            } else {
                player.seek(to: .zero)
                player.play()
                isPlaying = true
                currentTime = 0
            }
            return
        }
        advance(automatic: true)
        _ = track
    }

    private func advance(automatic: Bool) {
        guard !queue.isEmpty, let current = currentTrack else { return }
        if automatic, queue.count == 1, repeatMode == .off {
            stopAtEnd()
            return
        }
        let target: Int
        if isShuffled, queue.count > 1 {
            target = randomIndex(excluding: currentIndex)
        } else {
            let index = currentIndex ?? queue.firstIndex { $0.id == current.id } ?? 0
            let next = index + 1
            if next >= queue.count {
                if automatic, repeatMode == .off {
                    stopAtEnd()
                    return
                }
                target = 0
            } else {
                target = next
            }
        }
        currentIndex = target
        begin(queue[target], autoplay: true, seek: 0)
    }

    private func stopAtEnd() {
        demoTask?.cancel()
        isPlaying = false
        currentTime = duration
        player.pause()
    }

    // MARK: - 演示播放

    private func startDemoTicker() {
        demoTask?.cancel()
        demoTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let self, self.isSimulated, self.isPlaying else { return }
                self.demoTick(by: 0.4)
            }
        }
    }

    private func demoTick(by interval: Double) {
        guard isSimulated, isPlaying else { return }
        let next = currentTime + interval
        if next >= duration {
            handleTrackEnd()
        } else {
            currentTime = next
        }
    }

    // MARK: - 队列与音源

    private func randomIndex(excluding current: Int?) -> Int {
        guard queue.count > 1 else { return 0 }
        var candidate = Int.random(in: 0..<queue.count)
        if candidate == current {
            candidate = (candidate + 1) % queue.count
        }
        return candidate
    }

    private func tearDownPlayback() {
        loadGeneration += 1
        demoTask?.cancel()
        demoTask = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        if isSimulated {
            isSimulated = false
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
    }

    private func activateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}
