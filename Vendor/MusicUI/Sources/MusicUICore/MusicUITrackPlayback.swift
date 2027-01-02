import SwiftUI

public protocol MusicUISpectrumSource: AnyObject {
    func subscribeSpectrum() -> AnyObject
}

@MainActor public protocol MusicUITrackPlayback: AnyObject {
    var currentSongID: String? { get }
    var isPlaying: Bool { get }
    var isLoading: Bool { get }
    var playbackSourceTitle: String? { get }
    var playbackSpectrum: (any MusicUISpectrumSource)? { get }
    func spectrumLevels() -> [Float]
}

extension EnvironmentValues {
    @Entry public var songRowPlayback: (any MusicUITrackPlayback)?
    @Entry public var songPlaybackIndicatorsActive = true
}
