import SwiftUI

/// 进入一个系列详情页需要的全部信息（数据本身来自 `SkinsFeed`，这里不塞皮肤数组）。
struct SkinSeriesRoute: Hashable {
    let member: Member
    let artistName: String
    let uin: String
    let medalId: String
    let medalName: String
    /// 系列分组键（皮肤接口的 `CategID`）。
    let seriesKey: String
    /// 系列显示名（本地改过名就是改后的名字）。
    let seriesName: String
}

/// 我的页可跳转的详情页。
enum ProfileDestination: Hashable {
    case rank(
        memberId: String,
        scheme: String,
        title: String,
        tabName: String,
        weekTabName: String,
        monthTabName: String
    )
    case medalHall(memberId: String)
    case medalModule(memberId: String, moduleId: String, moduleName: String, tabName: String)
    case skins(memberId: String, medalId: String, medalName: String, scheme: String)
    /// 「已获得奖章 → 乐迷」里那枚乐迷勋章自己的详情页（歌手头像 + 成员四项）。
    case fanMedal(memberId: String, medalId: String, medalName: String, scheme: String)
    case skinSeries(SkinSeriesRoute)
    case family(Family)
    case member(String)
    case memberList(Family)
}

extension MedalItem {
    /// 乐迷 tab 里的勋章 → 它自己的详情页。
    func fanMedalRoute(memberId: String) -> ProfileDestination {
        .fanMedal(memberId: memberId, medalId: medalId, medalName: name, scheme: scheme)
    }
}
