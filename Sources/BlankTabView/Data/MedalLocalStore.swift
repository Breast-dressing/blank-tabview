import Foundation

// MARK: - 已获得奖章的落盘结构

extension MedalTab: Codable {}
extension MedalItem: Codable {}
extension MedalModule: Codable {}

extension ModuleTabResult: Codable {
    private enum CodingKeys: String, CodingKey {
        case tab, success, error, modules, fromSsr
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tab = try c.decode(MedalTab.self, forKey: .tab)
        success = try c.decodeIfPresent(Bool.self, forKey: .success) ?? false
        error = try c.decodeIfPresent(String.self, forKey: .error) ?? ""
        modules = try c.decodeIfPresent([MedalModule].self, forKey: .modules) ?? []
        fromSsr = try c.decodeIfPresent(Bool.self, forKey: .fromSsr) ?? false
        // 落盘不带加载态，读回来一律按「已结束」处理。
        loading = false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tab, forKey: .tab)
        try c.encode(success, forKey: .success)
        try c.encode(error, forKey: .error)
        try c.encode(modules, forKey: .modules)
        try c.encode(fromSsr, forKey: .fromSsr)
    }
}

/// 按成员落盘的「已获得奖章」快照：图片字段里存的是本地原图路径，不是图片直链。
struct MedalHallSnapshot: Codable {
    var encUin: String = ""
    var desc: String = ""
    var tabs: [MedalTab] = []
    var results: [ModuleTabResult] = []
    var currentTabId: Int = 0
}

// MARK: - 系列隐藏 / 奖章快照落盘

/// 跟着勋章与成员走的两类本地数据：隐藏系列按勋章共享，奖章快照按成员存。
/// 键名沿用 `AppStore` 的命名风格，直接写 `UserDefaults`。
enum MedalLocalStore {
    private static let hiddenPrefix = "hidden_series_v1_"
    private static let snapshotPrefix = "hall_snapshot_v1_"

    private static var defaults: UserDefaults { .standard }

    // MARK: 系列隐藏

    /// 隐藏的系列按勋章存，不按成员存：同一个勋章下隐藏的系列，对展示该勋章的所有成员一起生效。
    static func hiddenSeries(_ medalId: String) -> [String] {
        guard !medalId.isEmpty else { return [] }
        return defaults.stringArray(forKey: hiddenPrefix + medalId) ?? []
    }

    static func saveHiddenSeries(_ medalId: String, _ series: [String]) {
        guard !medalId.isEmpty else { return }
        defaults.set(series.sorted(), forKey: hiddenPrefix + medalId)
    }

    // MARK: 奖章快照

    private static func snapshotKey(_ memberId: String) -> String {
        let canonical = MemberId.canonical(memberId)
        return snapshotPrefix + (canonical.isEmpty ? memberId : canonical)
    }

    static func hallSnapshot(_ memberId: String) -> MedalHallSnapshot? {
        guard !memberId.isEmpty else { return nil }
        guard let data = defaults.data(forKey: snapshotKey(memberId)) else { return nil }
        return try? JSONDecoder().decode(MedalHallSnapshot.self, from: data)
    }

    static func saveHallSnapshot(_ memberId: String, _ snapshot: MedalHallSnapshot) {
        guard !memberId.isEmpty, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey(memberId))
    }
}
