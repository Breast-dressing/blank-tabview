import Foundation

/// 勋章馆 / 排行榜 / 勋章详情 / 皮肤序列的内存缓存层：5 分钟 TTL + in-flight 去重。
/// 解析全部交给 `QqApi`，这里只做缓存、并发编排与落盘。
final class MedalRepository: @unchecked Sendable {
    private let store: AppStore
    private let api: QqApi

    private var pageCache: [String: (expire: Date, page: MedalHallPage)] = [:]
    private var pageInflight: [String: Task<MedalHallPage, Error>] = [:]
    private var rankCache: [String: (expire: Date, page: RankPageData)] = [:]
    private var rankInflight: [String: Task<RankPageData, Error>] = [:]
    private var detailCache: [String: MedalDetail] = [:]

    init(store: AppStore, api: QqApi) {
        self.store = store
        self.api = api
    }

    func invalidate() {
        pageCache.removeAll()
        rankCache.removeAll()
        detailCache.removeAll()
    }

    // MARK: - 已获得奖章快照

    /// 上次落盘的「已获得奖章」（图片按接口地址读本机落盘的原图）。
    func cachedHall(_ memberId: String) -> MedalHallSnapshot? {
        MedalLocalStore.hallSnapshot(memberId)
    }

    private func persistSnapshot(_ page: MedalHallPage) {
        MedalLocalStore.saveHallSnapshot(
            page.encUin,
            MedalHallSnapshot(
                encUin: page.encUin,
                desc: page.desc,
                tabs: page.tabs,
                results: page.results,
                currentTabId: page.currentTabId
            )
        )
    }

    // MARK: - 勋章馆首页

    func hallPage(_ url: String, force: Bool = false, onlyInitial: Bool = false) async throws -> MedalHallPage {
        if !force {
            if let cached = pageCache[url], cached.expire > Date() { return cached.page }
            if let task = pageInflight[url] { return try await task.value }
        }

        let apiRef = api
        let task = Task { try await apiRef.parseMedalHall(url, onlyInitial: onlyInitial) }
        pageInflight[url] = task

        do {
            let page = try await task.value
            pageInflight[url] = nil
            // 奖章图片不再整页预下载：进系列前只加载展示的三张，其余等真正出现在屏幕上再取。
            persistSnapshot(page)
            pageCache[url] = (Date().addingTimeInterval(300), page)
            return page
        } catch {
            pageInflight[url] = nil
            throw error
        }
    }

    /// 并行补齐所有未加载 Tab，每完成一个就回调，页面边拉边渲染。
    func ensureHallTabs(_ page: MedalHallPage, onUpdate: @escaping (MedalHallPage) -> Void) async {
        let pending = page.results.indices.filter { page.results[$0].loading && !page.results[$0].success }
        guard !pending.isEmpty else { return }
        let apiRef = api
        let uin = page.encUin

        await withTaskGroup(of: (Int, ModuleTabResult).self) { group in
            for index in pending {
                let tab = page.results[index].tab
                group.addTask {
                    let fresh = await apiRef.fetchHallTab(encUin: uin, tab: tab)
                    return (index, fresh)
                }
            }
            for await (index, fresh) in group {
                guard page.results.indices.contains(index) else { continue }
                page.results[index] = fresh
                persistSnapshot(page)
                onUpdate(page)
            }
        }
    }

    /// 拉取单个 Tab 并写回页面缓存。
    func hallTab(_ page: MedalHallPage, index: Int) async -> ModuleTabResult {
        guard page.results.indices.contains(index) else {
            return ModuleTabResult(tab: MedalTab(name: "", type: 0, id: 0))
        }
        let fresh = await api.fetchHallTab(encUin: page.encUin, tab: page.results[index].tab)
        page.results[index] = fresh
        persistSnapshot(page)
        return fresh
    }

    // MARK: - 模块分页

    func modulePage(
        url: String,
        moduleId: String,
        moduleName: String,
        lastPos: String = "",
        pageSize: Int = 21
    ) async throws -> HallModulePage {
        let page = try await api.fetchModule(
            url: url,
            moduleId: moduleId,
            lastPos: lastPos,
            pageSize: pageSize
        )
        var module = page.module
        module.moduleName = moduleName.isEmpty ? "模块 \(moduleId)" : moduleName
        return HallModulePage(module: module, hasNext: page.hasNext, lastPos: page.lastPos)
    }

    // MARK: - 排行榜

    func rankPage(_ url: String, force: Bool = false) async throws -> RankPageData {
        if !force {
            if let cached = rankCache[url], cached.expire > Date() { return cached.page }
            if let task = rankInflight[url] { return try await task.value }
        }

        let apiRef = api
        let task = Task { try await apiRef.parseRankPage(url) }
        rankInflight[url] = task

        do {
            let page = try await task.value
            rankInflight[url] = nil
            rankCache[url] = (Date().addingTimeInterval(300), page)
            return page
        } catch {
            rankInflight[url] = nil
            throw error
        }
    }

    /// 拉单个榜；`onPartial` 每解析出一段就回调一次，界面边解析边显示。
    func rankTab(
        _ url: String,
        tab: MedalTab,
        onPartial: (@MainActor @Sendable ([RankMember]) -> Void)? = nil
    ) async throws -> RankDetail {
        try await api.fetchRankTab(url: url, tab: tab, onPartial: onPartial)
    }

    // MARK: - 勋章详情

    func detail(_ url: String, medalId: String, force: Bool = false, encUin: String = "") async throws -> MedalDetail {
        // 详情按「链接 + 勋章 + 成员」缓存，否则不同成员的同名勋章会拿到展示成员的缓存。
        let key = "\(url)#\(medalId)#\(encUin)"
        if !force, let cached = detailCache[key] { return cached }

        do {
            let detail = try await api.fetchMedalDetail(url: url, medalId: medalId, encUin: encUin)
            detailCache[key] = detail
            return detail
        } catch {
            if let cached = detailCache[key] { return cached }
            throw error
        }
    }

    // MARK: - 皮肤

    func skinTotal(medalId: String, encUin: String) async throws -> SkinShowList {
        try await api.fetchSkinTotal(medalId: medalId, encUin: encUin)
    }

    func cachedSkins(_ medalId: String, memberId: String) -> [SkinItem] {
        store.skinCache(medalId, memberId: memberId)
    }

    /// 这枚乐迷勋章「有皮肤数据」的序号（按勋章存，与成员无关）。
    func skinDataSeqs(_ medalId: String) -> [Int] {
        store.skinDataSeqs(medalId)
    }

    /// 只给展示成员用：皮肤元数据 + 有皮肤的序号一起写本地（图片本身是本地原图文件）。
    func persistSkins(_ skins: [SkinItem], medalId: String, memberId: String) {
        guard !skins.isEmpty else { return }
        store.saveSkinCache(medalId, memberId: memberId, skins: skins.sorted { $0.seq < $1.seq })
        store.saveSkinDataSeqs(medalId, seqs: skins.map(\.seq))
    }

    /// 序号扫描（乐迷皮肤唯一的数据来源）：
    /// - 第一次从序号 1 开始解析，连续 50 个序号都没有皮肤就停；
    /// - 之后进入，从「最后一个有皮肤的序号往前数 40 个」（含最后一个有皮肤的序号）开始扫；
    /// - 有皮肤的序号按勋章存（只存展示成员持有的勋章），扫描时跳过已知没有皮肤的序号；
    /// - 每解析完一批就回调，调用方边收边显示、边存，不阻塞首屏。
    func scanSkins(
        medalId: String,
        uin: String,
        maxSeq: Int = 2000,
        batchSize: Int = 20,
        isActive: @escaping () -> Bool,
        onBatch: @escaping ([SkinItem], [Int]) -> Void
    ) async {
        var map: [Int: SkinItem] = [:]
        for skin in store.skinCache(medalId, memberId: uin) where !skin.pic.isEmpty {
            map[skin.seq] = skin
        }

        var dataSeqs = Set(store.skinDataSeqs(medalId))
        dataSeqs.formUnion(map.keys)
        // 序号 ≤ 上限却不在表里 = 已知没有皮肤，直接跳过。
        let ceiling = dataSeqs.max() ?? 0

        var current: Int
        if let last = dataSeqs.max() {
            current = Swift.max(1, last - 40)
        } else {
            current = 1
        }

        var emptyStreak = 0
        while isActive(), current <= maxSeq, emptyStreak < 50 {
            var seqs: [Int] = []
            while seqs.count < batchSize, current <= maxSeq, emptyStreak < 50 {
                let seq = current
                current += 1
                if seq <= ceiling, !dataSeqs.contains(seq) { continue }
                seqs.append(seq)
            }
            guard !seqs.isEmpty else { break }

            let fetched = await api.fetchSkinSeqs(uin: uin, seqs: seqs, medalId: medalId)
            for skin in fetched where !skin.pic.isEmpty {
                map[skin.seq] = skin
                dataSeqs.insert(skin.seq)
            }
            for seq in seqs {
                if map[seq] != nil {
                    emptyStreak = 0
                } else {
                    emptyStreak += 1
                }
            }

            let skins = map.values
                .filter { !$0.pic.isEmpty }
                .sorted { $0.seq < $1.seq }
            if !skins.isEmpty { onBatch(skins, dataSeqs.sorted()) }
        }
    }
}
