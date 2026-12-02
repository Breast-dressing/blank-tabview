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
    /// - 没存过序号：从 1 开始逐个解析，连续 50 个序号都没有皮肤就停；
    /// - 存过序号：先把表里已存的皮肤全部刷新一遍，再从最后一个序号往后继续扫（同样连续 50 个空就停）；
    /// - 有皮肤的序号按勋章存，只由展示成员写入；
    /// - 每解析完一批就回调一次，调用方边收边显示、边存，不阻塞首屏。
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

        // 已经存过的皮肤（按勋章存的序号表）：再次浏览时先把这些皮肤全部重新取一遍，
        // 编号 / 日期 / 人数 / 解锁状态都用最新数据覆盖；本地数据已经在页面上先显示了。
        if !dataSeqs.isEmpty {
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

        // 存过的皮肤刷新完，从最后一个序号往后继续找新增的；表是空的就从 1 开始。
        var current: Int = (dataSeqs.max() ?? 0) + 1
        if dataSeqs.isEmpty { current = 1 }

        var emptyStreak = 0
        while isActive(), current <= maxSeq, emptyStreak < 50 {
            var seqs: [Int] = []
            while seqs.count < batchSize, current <= maxSeq, emptyStreak < 50 {
                let seq = current
                current += 1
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
