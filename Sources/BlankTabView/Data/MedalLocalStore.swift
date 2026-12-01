import Foundation

// MARK: - 已获得奖章的落盘结构

/// `Codable` 的手写实现放在这里（结构体本身在 `Models.swift`，跨文件无法自动合成）。
extension MedalTab: Codable {
    enum CodingKeys: String, CodingKey {
        case name, type, id, firstShow, groupName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
        id = try c.decodeIfPresent(Int.self, forKey: .id) ?? 0
        firstShow = try c.decodeIfPresent(Bool.self, forKey: .firstShow) ?? false
        groupName = try c.decodeIfPresent(String.self, forKey: .groupName) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encode(id, forKey: .id)
        try c.encode(firstShow, forKey: .firstShow)
        try c.encode(groupName, forKey: .groupName)
    }
}

extension MedalItem: Codable {
    enum CodingKeys: String, CodingKey {
        case medalId, name, picUrl, scheme, level, state, numberText, createTime, cornerTitle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        medalId = try c.decodeIfPresent(String.self, forKey: .medalId) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        picUrl = try c.decodeIfPresent(String.self, forKey: .picUrl) ?? ""
        scheme = try c.decodeIfPresent(String.self, forKey: .scheme) ?? ""
        level = try c.decodeIfPresent(Int.self, forKey: .level) ?? 0
        state = try c.decodeIfPresent(Int.self, forKey: .state) ?? 0
        numberText = try c.decodeIfPresent(String.self, forKey: .numberText) ?? ""
        createTime = try c.decodeIfPresent(String.self, forKey: .createTime) ?? ""
        cornerTitle = try c.decodeIfPresent(String.self, forKey: .cornerTitle) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(medalId, forKey: .medalId)
        try c.encode(name, forKey: .name)
        try c.encode(picUrl, forKey: .picUrl)
        try c.encode(scheme, forKey: .scheme)
        try c.encode(level, forKey: .level)
        try c.encode(state, forKey: .state)
        try c.encode(numberText, forKey: .numberText)
        try c.encode(createTime, forKey: .createTime)
        try c.encode(cornerTitle, forKey: .cornerTitle)
    }
}

extension MedalModule: Codable {
    enum CodingKeys: String, CodingKey {
        case moduleId, moduleName, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        moduleId = try c.decodeIfPresent(String.self, forKey: .moduleId) ?? ""
        moduleName = try c.decodeIfPresent(String.self, forKey: .moduleName) ?? ""
        items = try c.decodeIfPresent([MedalItem].self, forKey: .items) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(moduleId, forKey: .moduleId)
        try c.encode(moduleName, forKey: .moduleName)
        try c.encode(items, forKey: .items)
    }
}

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

/// 按成员落盘的「已获得奖章」快照：图片字段保留接口地址，展示时按地址读本机落盘的原图。
struct MedalHallSnapshot: Codable {
    var encUin: String = ""
    var desc: String = ""
    var tabs: [MedalTab] = []
    var results: [ModuleTabResult] = []
    var currentTabId: Int = 0
}

// MARK: - 系列隐藏 / 系列改名 / 奖章快照落盘

/// 跟着勋章与成员走的本地数据：隐藏系列、系列改名按勋章共享，奖章快照按成员存。
/// 键名沿用 `AppStore` 的命名风格，直接写 `UserDefaults`。
enum MedalLocalStore {
    private static let hiddenPrefix = "hidden_series_v1_"
    private static let namesPrefix = "series_names_v1_"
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

    // MARK: 系列改名

    /// 系列改名与「隐藏」同一套作用域：按勋章存，对所有展示该勋章的成员一致生效。
    static func seriesNames(_ medalId: String) -> [String: String] {
        guard !medalId.isEmpty else { return [:] }
        guard let data = defaults.data(forKey: namesPrefix + medalId),
              let names = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return names
    }

    static func saveSeriesNames(_ medalId: String, _ names: [String: String]) {
        guard !medalId.isEmpty, let data = try? JSONEncoder().encode(names) else { return }
        defaults.set(data, forKey: namesPrefix + medalId)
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
