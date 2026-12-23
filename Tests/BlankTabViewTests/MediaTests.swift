import XCTest
@testable import BlankTabView

final class MediaTests: XCTestCase {
    func testMediaKindDetection() {
        XCTAssertEqual(MediaKind.detect(fileExtension: "mp4"), .video)
        XCTAssertEqual(MediaKind.detect(fileExtension: "MOV"), .video)
        XCTAssertEqual(MediaKind.detect(fileExtension: "flac"), .audio)
        XCTAssertEqual(MediaKind.detect(fileExtension: "HEIC"), .image)
        XCTAssertNil(MediaKind.detect(fileExtension: "txt"))
    }

    func testMovieFilenameParsing() {
        let parsed = MediaMetadataService.parse(name: "Oppenheimer.2023.1080p.BluRay.x264.mkv")
        XCTAssertEqual(parsed.title, "Oppenheimer")
        XCTAssertEqual(parsed.year, "2023")
        XCTAssertNil(parsed.season)
        XCTAssertNil(parsed.episode)
    }

    func testSeriesFilenameParsing() {
        let parsed = MediaMetadataService.parse(name: "The.Last.of.Us.S01E05.1080p.WEB-DL.mkv")
        XCTAssertEqual(parsed.title, "The Last of Us")
        XCTAssertEqual(parsed.season, 1)
        XCTAssertEqual(parsed.episode, 5)
    }

    func testChineseFilenameParsing() {
        let parsed = MediaMetadataService.parse(name: "流浪地球2.2023.2160p.WEB-DL.mkv")
        XCTAssertEqual(parsed.title, "流浪地球2")
        XCTAssertEqual(parsed.year, "2023")
    }

    func testImageSourceCacheKeyIsolation() {
        let first = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let second = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let url = "https://example.com/poster.jpg"
        XCTAssertNotEqual(
            MediaImageSource.remote(url, connectionId: first).cacheKey,
            MediaImageSource.remote(url, connectionId: second).cacheKey
        )
        XCTAssertEqual(MediaImageSource.asset("demo-poster-1").cacheKey, "asset::demo-poster-1")
    }
}
