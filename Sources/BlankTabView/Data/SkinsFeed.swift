import Foundation

// MARK: - 分组

/// 一个系列：按皮肤接口返回的 `CategID` 分组。
struct SkinSeriesGroup: Identifiable {
    /// 默认名，例如「系列 1」；本地改过名时由页面替换显示。
    let name: String
    let skins: [SkinItem]
    let categKey: String

    var id: String { categKey }
    var unlockedCount: Int { skins.filter { $0.isUnlocked }.count }
}

// MARK: - 数据源

/// 「一个勋章 + 一个成员」的乐迷皮肤数据源，全 App 共用同一份实例。
///
/// 数据只有三步，不再按序号逐个去猜：
/// 1. 初始化时用本地缓存直接上屏（编号、日期、人数、分享链接、原图文件都在本地）；
/// 2. 页面出现时用 `GetSkinShowList` 分页把这一枚勋章的全部皮肤拉齐，边拉边合并刷新；
/// 3. 只有展示成员（本人）的数据落盘。图片由格子出现时按需下载并落成本地原图，不预下载。
@MainActor
final class SkinsFeed: ObservableObject {
    /// 按「勋章 + 成员」复用实例：列表页和系列页拿到的是同一份数据，不会各自拉一半。
    private static var registry: [String: SkinsFeed] = [:]

    static func feed(
        memberId: String,
        medalId: String,
        medalName: String,
        scheme: String = "",
        seedMember: Member? = nil
    ) -> SkinsFeed {
        let key = "\(medalId)::\(MemberId.canonical(memberId))"
        if let existing = registry[key] { return existing }
        let created = SkinsFeed(
            memberId: memberId,
            medalId: medalId,
            medalName: medalName,
            scheme: scheme,
            seedMember: seedMember
        )
        registry[key] = created
        return created
    }

    private let services = AppServices.shared

    let memberId: String
    let medalId: String
    let medalName: String
    let scheme: String
    /// 是否是展示成员（本人）：只有本人的皮肤数据才写本地。
    let isOwner: Bool

    @Published private(set) var member: Member
    @Published private(set) var artistName = ""
    @Published private(set) var skins: [SkinItem] = []
    @Published private(set) var total = 0
    /// 正在按页刷新（首屏用本地数据，刷新结果逐页覆盖）。
    @Published private(set) var isRefreshing = false
    @Published private(set) var errorText: String?

    private let isDemo: Bool
    private var isLoaded = false

    private init(memberId: String, medalId: String, medalName: String, scheme: String, seedMember: Member?) {
        self.memberId = memberId
        self.medalId = medalId
        self.medalName = medalName
        self.scheme = scheme

        let canonical = MemberId.canonical(memberId)
        self.isOwner = !canonical.isEmpty && canonical == AppServices.shared.store.selectedMemberId
        // 非家族成员（榜单进入）本地没有成员记录，用上游带过来的成员信息兜住头像与名字。
        self.member = seedMember ?? AppServices.shared.member(memberId)

        let demo = ProcessInfo.processInfo.arguments.contains("-demoSkins")
            || ProcessInfo.processInfo.arguments.contains("-demoSeries")
        self.isDemo = demo

        if demo {
            self.skins = Self.demoSkins
            self.total = skins.count
            self.isLoaded = true
        } else {
            // 本地缓存先上屏：只有展示成员有缓存，其他成员每次现拉。
            self.skins = services.medals.cachedSkins(medalId, memberId: memberId)
            self.total = skins.count
        }
    }

    // MARK: 展示用

    var displayTotal: Int { total > 0 ? total : skins.count }

    var headerSubtitle: String {
        let artist = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty { return "\(artist)的乐迷皮肤" }
        let fallback = member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fallback.isEmpty { return "\(fallback)的乐迷皮肤" }
        return "乐迷皮肤"
    }

    /// 按系列分组，系列按 `CategID` 数字升序，「其他系列」排最后。
    var groups: [SkinSeriesGroup] {
        var buckets: [String: [SkinItem]] = [:]
        for skin in skins {
            buckets[Self.seriesKey(of: skin), default: []].append(skin)
        }
        let groups = buckets.map { key, list in
            SkinSeriesGroup(
                name: key == "other" ? "其他系列" : "系列 \(key)",
                skins: list.sorted { $0.seq < $1.seq },
                categKey: key
            )
        }
        return groups.sorted { lhs, rhs in
            if lhs.categKey == "other" { return false }
            if rhs.categKey == "other" { return true }
            let left = Int(lhs.categKey) ?? Int.max
            let right = Int(rhs.categKey) ?? Int.max
            if left == right { return lhs.categKey < rhs.categKey }
            return left < right
        }
    }

    /// 系列分组键：与系列页过滤用同一个口径。
    static func seriesKey(of skin: SkinItem) -> String {
        let raw = skin.categId.trimmingCharacters(in: .whitespaces)
        return (raw.isEmpty || raw == "0" || raw.lowercased() == "other") ? "other" : raw
    }

    // MARK: 加载

    /// 页面出现时调用：整份数据只刷一次，返回本页不会重复请求。
    func load() async {
        guard !isLoaded, !isRefreshing else { return }
        isRefreshing = true
        errorText = nil
        do {
            try await refreshAllPages()
            isLoaded = true
        } catch {
            errorText = (error as? ApiError)?.message ?? error.localizedDescription
        }
        isRefreshing = false
        await loadArtistName()
    }

    /// 从第一页拉到没有下一页：每页都合并进当前列表并落盘，所以第 N 页到货时列表已经变长。
    private func refreshAllPages() async throws {
        var merged: [String: SkinItem] = [:]
        for skin in skins { merged[Self.itemKey(of: skin)] = skin }

        var cursor = ""
        var page = 0
        while true {
            let list = try await services.medals.skinPage(medalId: medalId, uin: memberId, cursor: cursor)
            for skin in list.skins where !skin.pic.isEmpty {
                merged[Self.itemKey(of: skin)] = skin
            }
            skins = merged.values.sorted { lhs, rhs in
                lhs.seq == rhs.seq ? lhs.id < rhs.id : lhs.seq < rhs.seq
            }
            if list.total > 0 { total = list.total }
            persist()

            page += 1
            let hasNext = list.hasMore && !list.nextCursor.isEmpty && list.nextCursor != cursor && page < 50
            guard hasNext else { break }
            cursor = list.nextCursor
        }
    }

    private func loadArtistName() async {
        guard artistName.isEmpty, !isDemo, !medalId.isEmpty else { return }
        guard let detail = try? await services.medals.detail(
            services.hallURL(memberId),
            medalId: medalId,
            encUin: memberId
        ) else { return }
        if let fan = detail.fan, !fan.name.isEmpty { artistName = fan.name }
    }

    /// 只存展示成员：元数据（编号/日期/人数/分享链接）进缓存，图片本身就是本地原图文件。
    private func persist() {
        guard isOwner, !medalId.isEmpty else { return }
        services.medals.saveSkins(skins, medalId: medalId, memberId: memberId)
    }

    private static func itemKey(of skin: SkinItem) -> String {
        skin.id.isEmpty ? "seq-\(skin.seq)" : skin.id
    }

    // MARK: 演示数据（仅 -demoSkins / -demoSeries 截图用）

    static let demoSkins: [SkinItem] = {
        var list: [SkinItem] = []
        for series in 1...3 {
            for index in 1...3 {
                var skin = SkinItem()
                skin.id = "demo-\(series)-\(index)"
                skin.seq = index
                skin.name = "\(series * 10)日徽章\(index)"
                skin.categId = "\(series)"
                skin.seqNo = "\(series * 10)日徽章\(index)"
                skin.unlockedDate = "2025-12-0\(index)"
                skin.userCount = 18033
                skin.isUnlocked = index != 3
                list.append(skin)
            }
        }
        return list
    }()
}
