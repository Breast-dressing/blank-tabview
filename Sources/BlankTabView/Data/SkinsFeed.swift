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
/// 数据只有三步：
/// 1. 初始化时用本地缓存直接上屏（编号、日期、人数、系列、原图文件都在本地）；
/// 2. 进页面时先显示本地存的数据，再按序号扫描刷新：已存的皮肤全部重新取一遍覆盖，
///    然后从最后一个序号往后找新增，边解析边回调，列表逐批变长；
/// 3. 只有展示成员（本人）的数据落盘：皮肤元数据 + 这枚勋章有皮肤的序号。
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
    /// 正在扫描（首屏用本地数据，扫描结果逐批覆盖）。
    @Published private(set) var isRefreshing = false
    @Published private(set) var errorText: String?

    private let isDemo: Bool
    /// 非展示成员不落盘，本次会话取到过就不再重复整段拉取。
    private var didLoad = false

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

    /// 页面出现时调用：先把本地数据摆上去，再刷新（已存的皮肤全部更新，之后继续找新增），
    /// 扫到的新数据逐批覆盖，所以退回来不会变空。
    func load() async {
        guard !isDemo, !isRefreshing else { return }
        if !isOwner, didLoad { return }
        isRefreshing = true
        errorText = nil

        if let list = try? await services.medals.skinTotal(medalId: medalId, encUin: memberId),
           list.total > 0 {
            total = list.total
        }

        let owner = isOwner
        await services.medals.scanSkins(
            medalId: medalId,
            uin: memberId,
            isActive: { true },
            onBatch: { [weak self] list, _ in
                Task { @MainActor in
                    guard let self, !list.isEmpty else { return }
                    self.skins = list
                    if owner {
                        self.services.medals.persistSkins(
                            list,
                            medalId: self.medalId,
                            memberId: self.memberId
                        )
                    }
                }
            }
        )

        isRefreshing = false
        didLoad = true
        await prefetchSeriesHeads()
        await loadArtistName()
    }

    /// 预加载：每个系列卡片上展示的 3 张皮肤图先落盘，点进系列时这三张直接是完整的。
    private func prefetchSeriesHeads() async {
        guard isOwner else { return }
        let remotes = groups
            .flatMap { $0.skins.prefix(3) }
            .map(\.pic)
            .filter { !$0.isEmpty }
        guard !remotes.isEmpty else { return }
        _ = await ImageFileStore.localize(remotes)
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
