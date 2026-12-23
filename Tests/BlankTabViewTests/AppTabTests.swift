import XCTest
@testable import BlankTabView

final class AppTabTests: XCTestCase {
    func testSixTabsInOrder() {
        XCTAssertEqual(AppTab.allCases, [.home, .profile, .video, .music, .photos, .search])
    }

    func testTitles() {
        XCTAssertEqual(AppTab.allCases.map(\.title), ["首页", "我的", "视频", "音乐", "图片", "搜索"])
    }

    func testSystemImagesAreDistinct() {
        let images = AppTab.allCases.map(\.systemImage)
        XCTAssertEqual(Set(images).count, images.count)
    }

    func testRawValuesAreStable() {
        XCTAssertEqual(AppTab.allCases.map(\.rawValue), ["home", "profile", "video", "music", "photos", "search"])
    }
}
