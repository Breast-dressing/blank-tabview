import Foundation

extension MedalRepository {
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
    /// - 本地没有这枚勋章的皮肤数据（例如看的是别的成员），先按勋章存的序号表把这些皮肤全取回来；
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

        // 本地没有皮肤数据、但勋章上存了「有皮肤的序号」：先把这些序号全部取回来，
        // 不能只扫尾部 40 个，否则前面几段皮肤会缺。
        var filledFromTable = false
        if map.isEmpty, !dataSeqs.isEmpty {
            filledFromTable = true
            let all = dataSeqs.sorted()
            var index = 0
            while index < all.count, isActive() {
                let chunk = Array(all[index..<min(index + batchSize, all.count)])
                index += batchSize
                let fetched = await api.fetchSkinSeqs(uin: uin, seqs: chunk, medalId: medalId)
                for skin in fetched where !skin.pic.isEmpty {
                    map[skin.seq] = skin
                }
                if !map.isEmpty {
                    onBatch(map.values.sorted { $0.seq < $1.seq }, dataSeqs.sorted())
                }
            }
        }

        // 序号 ≤ 上限却不在表里 = 已知没有皮肤，直接跳过。
        let ceiling = dataSeqs.max() ?? 0

        // 按表补齐过的（刚取的就是最新数据）从最后一个序号往后继续找新的；
        // 本人有缓存的按规则把最后 40 个序号重扫一遍做校验。
        var current: Int
        if let last = dataSeqs.max() {
            current = filledFromTable ? last + 1 : Swift.max(1, last - 40)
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
