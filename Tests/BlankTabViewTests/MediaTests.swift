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
        XCTAssertEqual(MediaImageSource.asset("fixture-poster-1").cacheKey, "asset::fixture-poster-1")
    }

    func testWebDAVMultistatusParser() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:multistatus xmlns:d="DAV:">
          <d:response>
            <d:href>/dav/</d:href>
            <d:propstat><d:prop>
              <d:resourcetype><d:collection/></d:resourcetype>
            </d:prop></d:propstat>
          </d:response>
          <d:response>
            <d:href>/dav/Movie.2023.mkv</d:href>
            <d:propstat><d:prop>
              <d:getcontentlength>123456</d:getcontentlength>
              <d:getlastmodified>2026-12-23T10:00:00Z</d:getlastmodified>
              <d:resourcetype/>
            </d:prop></d:propstat>
          </d:response>
          <d:response>
            <d:href>/dav/Media/</d:href>
            <d:propstat><d:prop>
              <d:displayname>Media</d:displayname>
              <d:resourcetype><d:collection/></d:resourcetype>
            </d:prop></d:propstat>
          </d:response>
        </d:multistatus>
        """
        let entries = WebDAVMultistatusParser(data: Data(xml.utf8)).parse()
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[0].href, "/dav/")
        XCTAssertTrue(entries[0].isDirectory)
        XCTAssertEqual(entries[1].size, 123456)
        XCTAssertFalse(entries[1].isDirectory)
        XCTAssertNotNil(entries[1].modifiedAt)
        XCTAssertEqual(entries[2].name, "Media")
        XCTAssertTrue(entries[2].isDirectory)
    }

    func testWatchProgressFractionsAndRelativeTime() {
        let now = Date(timeIntervalSince1970: 10_000)
        let progress = MediaWatchProgress(position: 300, duration: 1200, updatedAt: now)
        XCTAssertEqual(progress.fraction, 0.25, accuracy: 0.0001)
        XCTAssertFalse(progress.isFinished)
        XCTAssertTrue(
            MediaWatchProgress(position: 1140, duration: 1200, updatedAt: now).isFinished
        )
        XCTAssertEqual(
            MediaFormat.relativeTime(since: now.addingTimeInterval(-125), now: now),
            "2分钟前"
        )
        XCTAssertEqual(
            MediaFormat.relativeTime(since: now.addingTimeInterval(-45), now: now),
            "刚刚"
        )
        XCTAssertEqual(
            MediaFormat.relativeTime(since: now.addingTimeInterval(-3700), now: now),
            "1小时前"
        )
    }
}
