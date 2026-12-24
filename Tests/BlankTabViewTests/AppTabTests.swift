import XCTest
@testable import BlankTabView

final class AppTabTests: XCTestCase {
    func testFourTabsInOrder() {
        XCTAssertEqual(AppTab.allCases, [.profile, .video, .music, .photos])
    }

    func testTitles() {
        XCTAssertEqual(AppTab.allCases.map(\.title), ["首页", "影视", "音乐", "图片"])
    }

    func testSystemImagesAreDistinct() {
        let images = AppTab.allCases.map(\.systemImage)
        XCTAssertEqual(Set(images).count, images.count)
    }

    func testRawValuesAreStable() {
        XCTAssertEqual(AppTab.allCases.map(\.rawValue), ["profile", "video", "music", "photos"])
    }
}
