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

    /// 皮肤列表的一页：`GetSkinShowList` 本身带编号/日期/人数/图片地址，不需要再逐个解析详情页。
    func skinPage(medalId: String, uin: String, cursor: String) async throws -> SkinShowList {
        try await api.fetchSkinShowList(medalId: medalId, encUin: uin, cursor: cursor, pageSize: 50)
    }

    func cachedSkins(_ medalId: String, memberId: String) -> [SkinItem] {
        store.skinCache(medalId, memberId: memberId)
    }

    func fan(url: String, medalId: String, encUin: String) async throws -> FanMedal? {
        let detail = try await self.detail(url, medalId: medalId, encUin: encUin)
        return detail.fan
    }

    /// 只给展示成员用：把拉到的元数据整体写回本地（图片本身是独立的本地原图文件）。
    func saveSkins(_ skins: [SkinItem], medalId: String, memberId: String) {
        store.saveSkinCache(medalId, memberId: memberId, skins: skins.sorted { $0.seq < $1.seq })
    }
}
