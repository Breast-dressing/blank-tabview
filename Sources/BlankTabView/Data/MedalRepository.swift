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

    func fan(url: String, medalId: String, encUin: String) async throws -> FanMedal? {
        let detail = try await self.detail(url, medalId: medalId, encUin: encUin)
        return detail.fan
    }

    func cachedSkins(_ medalId: String, memberId: String) -> [SkinItem] {
        store.skinCache(medalId, memberId: memberId)
    }

    /// 渐进扫描：从 1 开始逐个序号解析，连续 50 个序号没有皮肤就停止，最多扫到 2000。
    ///
    /// - 展示成员（拥有该勋章）：空序号按勋章名字记录，供同名字的勋章复用；再次进入时从最后一个
    ///   有皮肤的序号往前数（含自身）第 40 个序号起重扫一遍做校验，再继续往后扫。
    /// - 其他成员：跳过同名字勋章已记录的空序号，不写记录，下次仍从 1 开始。
    func scanSkins(
        medalId: String,
        medalName: String,
        uin: String,
        isOwner: Bool,
        batchSize: Int = 20,
        isActive: @escaping () -> Bool,
        onUpdate: @escaping ([SkinItem]) -> Void
    ) async {
        var map: [Int: SkinItem] = [:]
        for skin in store.skinCache(medalId, memberId: uin) {
            map[skin.seq] = skin
        }
        // 只给展示成员同步列表缩略图；其他成员不落盘、不刷新。
        var thumbDone: Set<Int> = []
        if !map.isEmpty {
            let shown = sortedSkins(map)
            // 先把本地存下的原图放出来，再在后台把这些图的本地副本重新拉一遍。
            onUpdate(shown)
            if isOwner {
                Task { await refreshStoredSkinImages(shown, medalId: medalId, uin: uin, isActive: isActive) }
            }
        }

        // 展示成员写记录、其他成员只读记录。
        var emptySeqs = isOwner ? Set(store.skinEmptySeqs(medalName)) : []
        let skipSeqs: Set<Int> = isOwner ? [] : Set(store.skinEmptySeqs(medalName))

        var currentSeq = 1
        // 校验窗口的左边界：本人已有缓存时，这段序号会重新解析一遍做校验。
        var verifyFrom = Int.max
        if isOwner, let last = map.keys.max() {
            currentSeq = Swift.max(1, last - 39)
            verifyFrom = currentSeq
        }

        // 终止只看「连续 50 个序号没有皮肤」，不能用皮肤总数提前收工（总数可能不准）。
        var emptyStreak = 0
        var confirms = 0

        while isActive() {
            if currentSeq > 2000 { break }
            if emptyStreak >= 50 {
                // 连续 50 个空：再复核一遍这 50 个序号（失败与真没皮肤在底层都返回空）。
                confirms += 1
                let tail = Array(Swift.max(1, currentSeq - 50)..<currentSeq)
                let probe = await api.fetchSkinSeqs(uin: uin, seqs: tail, medalId: medalId)
                var recovered: [Int: SkinItem] = [:]
                for skin in probe where !skin.pic.isEmpty {
                    recovered[skin.seq] = skin
                }
                if recovered.isEmpty || confirms > 3 { break }
                for (seq, skin) in recovered {
                    map[seq] = skin
                    emptySeqs.remove(seq)
                }
                emptyStreak = 0
                var skins = sortedSkins(map)
                skins = await localizeListThumbnails(skins, done: &thumbDone)
                for skin in skins { map[skin.seq] = skin }
                onUpdate(skins)
                persistSkins(skins, medalId: medalId, uin: uin, isOwner: isOwner)
                if isOwner { store.saveSkinEmptySeqs(medalName, seqs: emptySeqs.sorted()) }
                continue
            }

            // 组装本批待解析序号：跳过已知空序号；已落盘的在窗口外不重复请求，窗口内重扫。
            var seqs: [Int] = []
            while seqs.count < batchSize && currentSeq <= 2000 {
                let seq = currentSeq
                currentSeq += 1
                if skipSeqs.contains(seq) { continue }
                if map[seq] != nil && seq < verifyFrom { continue }
                seqs.append(seq)
            }
            guard !seqs.isEmpty else { break }

            let fetched = await api.fetchSkinSeqs(uin: uin, seqs: seqs, medalId: medalId)
            for skin in fetched where !skin.pic.isEmpty {
                map[skin.seq] = skin
            }
            for seq in seqs {
                if map[seq] != nil {
                    emptyStreak = 0
                } else {
                    emptyStreak += 1
                    if isOwner { emptySeqs.insert(seq) }
                }
            }

            // 列表页只展示每个系列最前面 3 张：只有这几张的原图先落盘，
            // 其余等进系列、格子真正出现在屏幕上时再按需下载，不预加载。
            var skins = sortedSkins(map)
            skins = await localizeListThumbnails(skins, done: &thumbDone)
            for skin in skins { map[skin.seq] = skin }
            if !skins.isEmpty { onUpdate(skins) }
            persistSkins(skins, medalId: medalId, uin: uin, isOwner: isOwner)
            if isOwner { store.saveSkinEmptySeqs(medalName, seqs: emptySeqs.sorted()) }
        }

        let skins = sortedSkins(map)
        persistSkins(skins, medalId: medalId, uin: uin, isOwner: isOwner)
        if isOwner { store.saveSkinEmptySeqs(medalName, seqs: emptySeqs.sorted()) }
        if !skins.isEmpty { onUpdate(skins) }
    }

    /// 已显示的皮肤先用本地原图顶着，随后按序号把图片重拉一遍，覆盖本地文件并更新缓存。
    private func refreshStoredSkinImages(
        _ skins: [SkinItem],
        medalId: String,
        uin: String,
        isActive: @escaping () -> Bool
    ) async {
        let seqs = skins.map(\.seq).sorted()
        var start = 0
        while start < seqs.count && isActive() {
            let chunk = Array(seqs[start..<min(start + 20, seqs.count)])
            start += 20
            let fresh = await api.fetchSkinSeqs(uin: uin, seqs: chunk, medalId: medalId)
            let remotes = fresh.map(\.pic).filter {
                !$0.isEmpty && !RemoteImageLoader.isLocalPath($0)
            }
            guard !remotes.isEmpty else { continue }
            let localized = await ImageFileStore.localize(remotes, refresh: true)
            guard !localized.isEmpty else { continue }
            var cached = store.skinCache(medalId, memberId: uin)
            var changed = false
            for skin in fresh {
                guard let path = localized[skin.pic],
                      let index = cached.firstIndex(where: { $0.seq == skin.seq }) else { continue }
                if cached[index].pic != path {
                    cached[index].pic = path
                    changed = true
                }
            }
            if changed { store.saveSkinCache(medalId, memberId: uin, skins: cached) }
        }
    }

    /// 皮肤数据只存展示成员（本人）：其他成员每次现拉，不落盘。
    /// 缓存里只放已经落成本地原图的皮肤：图片直链会过期，不写进磁盘。
    private func persistSkins(_ skins: [SkinItem], medalId: String, uin: String, isOwner: Bool) {
        guard isOwner else { return }
        store.saveSkinCache(
            medalId,
            memberId: uin,
            skins: skins.filter { RemoteImageLoader.isLocalPath($0.pic) }
        )
    }

    /// 列表页每个系列只展示最前面 3 张：只把这 3 张的原图落盘。
    /// `done` 跨批次记录已经下过的序号，避免重复下载；其余皮肤等进系列后按需下载。
    private func localizeListThumbnails(
        _ skins: [SkinItem],
        done: inout Set<Int>,
        limit: Int = 3
    ) async -> [SkinItem] {
        var buckets: [String: [SkinItem]] = [:]
        for skin in skins where !skin.pic.isEmpty {
            buckets[seriesKey(of: skin), default: []].append(skin)
        }
        var targets: [SkinItem] = []
        for list in buckets.values {
            for skin in list.sorted(by: { $0.seq < $1.seq }).prefix(limit) {
                guard !RemoteImageLoader.isLocalPath(skin.pic), !done.contains(skin.seq) else { continue }
                done.insert(skin.seq)
                targets.append(skin)
            }
        }
        guard !targets.isEmpty else { return skins }
        let localized = await ImageFileStore.localize(targets.map(\.pic))
        guard !localized.isEmpty else { return skins }
        return skins.map { skin in
            var copy = skin
            if let path = localized[skin.pic] { copy.pic = path }
            return copy
        }
    }

    /// 系列分组键，与列表页的分组口径保持一致。
    private func seriesKey(of skin: SkinItem) -> String {
        let raw = skin.categId.trimmingCharacters(in: .whitespaces)
        return (raw.isEmpty || raw == "0" || raw.lowercased() == "other") ? "other" : raw
    }

    private func sortedSkins(_ map: [Int: SkinItem]) -> [SkinItem] {
        map.values
            .filter { !$0.pic.isEmpty }
            .sorted { $0.seq < $1.seq }
    }
}
