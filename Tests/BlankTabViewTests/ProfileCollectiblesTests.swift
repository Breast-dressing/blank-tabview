import Foundation
import XCTest
@testable import BlankTabView

final class ProfileCollectiblesTests: XCTestCase {
    private func image(
        _ id: String,
        _ path: String,
        name: String? = nil
    ) -> MediaItem {
        MediaItem(
            id: id,
            connectionId: nil,
            path: path,
            name: name ?? (path as NSString).lastPathComponent,
            kind: .image
        )
    }

    func testFiltersByHomeTicketAndCardFolder() {
        let images = [
            image("ticket", "/心迹/首页/票夹/ticket.jpg", name: "票根-02.jpg"),
            image("nested", "/心迹/首页/票夹/2026/票根.jpg", name: "票根-01.jpg"),
            image("card", "/心迹/首页/卡册/card.jpg"),
            image("other-tab", "/心迹/图片/票夹/photo.jpg"),
            image("similar-folder", "/心迹/首页/票夹备份/ticket.jpg"),
            MediaItem(
                id: "video",
                connectionId: nil,
                path: "/心迹/首页/票夹/video.mp4",
                name: "video.mp4",
                kind: .video
            )
        ]

        XCTAssertEqual(
            ProfileCollectibleCatalog.images(for: .tickets, from: images).map(\.id),
            ["nested", "ticket"]
        )
        XCTAssertEqual(
            ProfileCollectibleCatalog.images(for: .cards, from: images).map(\.id),
            ["card"]
        )
    }

    func testRequiresHomeBeforeCollectionFolder() {
        let images = [
            image("reversed", "/心迹/票夹/首页/ticket.jpg"),
            image("no-tab", "/心迹/票夹/ticket.jpg"),
            image("valid", "/心迹/首页/票夹/ticket.jpg")
        ]

        XCTAssertEqual(
            ProfileCollectibleCatalog.images(for: .tickets, from: images).map(\.id),
            ["valid"]
        )
    }

    func testDecodesPercentEncodedFolderNames() {
        let images = [
            image("encoded", "/data/%E9%A6%96%E9%A1%B5/%E7%A5%A8%E5%A4%B9/ticket.jpg")
        ]

        XCTAssertEqual(
            ProfileCollectibleCatalog.images(for: .tickets, from: images).map(\.id),
            ["encoded"]
        )
    }

    func testSortsCollectionByName() {
        let images = [
            image("ten", "/首页/票夹/10.jpg", name: "票根-10.jpg"),
            image("two", "/首页/票夹/2.jpg", name: "票根-2.jpg"),
            image("one", "/首页/票夹/1.jpg", name: "票根-1.jpg")
        ]

        XCTAssertEqual(
            ProfileCollectibleCatalog.images(for: .tickets, from: images).map(\.id),
            ["one", "two", "ten"]
        )
    }

    func testAspectRatiosFollowTicketAndPhotocard() {
        XCTAssertEqual(ProfileCollectibleKind.tickets.aspectRatio, 2, accuracy: 0.0001)
        XCTAssertEqual(ProfileCollectibleKind.cards.aspectRatio, 11.0 / 17.0, accuracy: 0.0001)
        XCTAssertEqual(
            ProfileCollectibleKind.tickets.cardSize.width / ProfileCollectibleKind.tickets.cardSize.height,
            2,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ProfileCollectibleKind.cards.cardSize.width / ProfileCollectibleKind.cards.cardSize.height,
            11.0 / 17.0,
            accuracy: 0.0001
        )
    }
}
