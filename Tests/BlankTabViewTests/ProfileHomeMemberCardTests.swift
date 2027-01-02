import XCTest
@testable import BlankTabView

final class ProfileHomeMemberCardTests: XCTestCase {
    private func metrics(
        member: Member,
        fan: FanMedal? = nil
    ) -> MemberMetrics {
        var metrics = MemberMetrics(member: member)
        metrics.fan = fan
        return metrics
    }

    func testUsesArtistMedalImageLevelAndFanBadgeNameplate() {
        let member = Member(
            itemId: "member",
            title: "成员",
            medal: "V87",
            fanBadge: "NO.0128",
            artistName: "虞书欣"
        )
        let fan = FanMedal(
            name: "虞书欣",
            pic: "https://example.com/medal.png",
            levelText: "V88",
            alias: "传奇乐迷"
        )

        let content = ProfileHomeMemberCardContent(
            metrics: metrics(member: member, fan: fan),
            families: []
        )

        XCTAssertEqual(content.artistName, "虞书欣")
        XCTAssertEqual(content.medalImageURL, "https://example.com/medal.png")
        XCTAssertEqual(content.medalLevel, "V88")
        XCTAssertEqual(content.medalNameplate, "NO.0128")
    }

    func testFallsBackToFanArtistAndMemberMedalLevel() {
        let member = Member(
            itemId: "member",
            title: "成员",
            medal: "V87",
            fanBadge: "NO.0128"
        )
        let fan = FanMedal(name: "虞书欣", levelText: "")

        let content = ProfileHomeMemberCardContent(
            metrics: metrics(member: member, fan: fan),
            families: []
        )

        XCTAssertEqual(content.artistName, "虞书欣")
        XCTAssertEqual(content.medalLevel, "V87")
        XCTAssertEqual(content.medalNameplate, "NO.0128")
    }

    func testLimitsFamiliesToFour() {
        let families = (1...5).map { index in
            Family(id: "family-\(index)", name: "家族\(index)")
        }

        let content = ProfileHomeMemberCardContent(
            metrics: MemberMetrics(member: Member()),
            families: families
        )

        XCTAssertEqual(content.families.map(\.id), ["family-1", "family-2", "family-3", "family-4"])
    }

    func testMissingMedalDataUsesDisplayPlaceholders() {
        let content = ProfileHomeMemberCardContent(
            metrics: MemberMetrics(member: Member()),
            families: []
        )

        XCTAssertNil(content.medalImageURL)
        XCTAssertEqual(content.artistName, "--")
        XCTAssertEqual(content.medalLevel, "--")
        XCTAssertEqual(content.medalNameplate, "--")
        XCTAssertTrue(content.families.isEmpty)
    }

    func testLimitsMemberAvatarsToThree() {
        let members = (1...4).map { index in
            Member(itemId: "member-\(index)", title: "成员\(index)")
        }

        let content = ProfileHomeMemberCardContent(
            metrics: MemberMetrics(member: Member()),
            families: [],
            members: members
        )

        XCTAssertEqual(content.members.map(\.id), ["member-1", "member-2", "member-3"])
    }
}
