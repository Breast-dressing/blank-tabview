import Foundation

/// 乐迷勋章详情页顶部要用的艺术家信息，全部来自勋章页 SSR（`window.__ssrFirstPageData__`）。
struct FanMedalProfile: Sendable {
    /// 歌手头像：`Basic.BGInfo.ImageURL`。
    var heroImage: String = ""
    /// 艺人名字：`Basic.Name`。
    var artistName: String = ""
    /// 艺人签名图：`Basic.SignPicList` 里的第一条，没有签名就是空。
    var signature: String = ""
    /// 勋章等级 / 称号：`Basic.Level` / `Basic.Section.Alias`。
    var level: Int = 0
    var section: String = ""
    /// 持章成员：`Basic.Nick` / `Basic.HeaderURL`。
    var memberNick: String = ""
    var memberPic: String = ""
}

extension QqApi {
    /// 勋章页（排行 / 勋章馆 detail 页）HTML 里的艺术家信息。
    func fetchFanMedalProfile(_ scheme: String) async throws -> FanMedalProfile {
        guard !scheme.isEmpty, let ssr = try await ssrOf(scheme) else {
            throw ApiError("乐迷勋章页解析失败")
        }
        let basic = Self.map(Self.map(ssr["data"])["Basic"])
        var profile = FanMedalProfile()
        profile.heroImage = Self.str(Self.map(basic["BGInfo"])["ImageURL"])
        profile.artistName = Self.str(basic["Name"])
        profile.signature = Self.list(basic["SignPicList"])
            .map { Self.str($0) }
            .first { !$0.isEmpty } ?? ""
        profile.level = Self.int(basic["Level"])
        profile.section = Self.str(Self.map(basic["Section"])["Alias"])
        profile.memberNick = Self.str(basic["Nick"])
        profile.memberPic = Self.str(basic["HeaderURL"])
        return profile
    }
}
