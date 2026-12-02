import SwiftUI
import UIKit

/// 皮肤扫描的“页面还在”标志。
final class ScanFlag: @unchecked Sendable {
    var on = true
}

struct SkinSeriesGroup: Identifiable {
    let name: String
    let skins: [SkinItem]
    let categKey: String

    var id: String { name }
    var unlockedCount: Int { skins.filter { $0.isUnlocked }.count }
}

// MARK: - Model

@MainActor
final class SkinsModel: ObservableObject {
    private let services = AppServices.shared
    private let flag = ScanFlag()

    let memberId: String
    let medalId: String
    let medalName: String
    let scheme: String
    /// 是否是展示成员（本人）的勋章：只有本人的勋章才记录「无皮肤序号」。
    let isOwner: Bool

    @Published private(set) var skins: [SkinItem] = []
    @Published private(set) var total = 0
    @Published private(set) var scanning = true
    @Published private(set) var error: String?
    @Published private(set) var member: Member
    @Published private(set) var artistName = ""

    init(memberId: String, medalId: String, medalName: String, scheme: String, seedMember: Member? = nil) {
        self.memberId = memberId
        self.medalId = medalId
        self.medalName = medalName
        self.scheme = scheme
        let canonical = MemberId.canonical(memberId)
        self.isOwner = !canonical.isEmpty && canonical == AppServices.shared.store.selectedMemberId
        // 非家族成员（榜单进入）本地没有成员记录，用上游带过来的成员信息兜住头像与名字。
        self.member = seedMember ?? AppServices.shared.member(memberId)
    }

    var displayTotal: Int { total > 0 ? total : skins.count }

    var headerSubtitle: String {
        let artist = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty { return "\(artist)的乐迷皮肤" }
        let fallback = member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fallback.isEmpty { return "\(fallback)的乐迷皮肤" }
        return "乐迷皮肤"
    }

    func load() async {
        // 仅 CI 截图核对用：-demoSkins 直接喂演示数据。
        if ProcessInfo.processInfo.arguments.contains("-demoSkins") {
            skins = Self.demoSkins
            total = skins.count
            scanning = false
            error = nil
            return
        }

        // 只在首屏为空时用本地缓存铺底；从系列详情页返回时保留内存里的数据，不能被缓存覆盖成空。
        if skins.isEmpty {
            let cached = services.medals.cachedSkins(medalId, memberId: memberId)
            if !cached.isEmpty {
                skins = cached
                total = Swift.max(total, cached.count)
            }
        }
        // 从系列页返回会重新进来，这里把扫描开关打开，扫描才能继续往后续。
        flag.on = true
        scanning = true
        error = nil

        if let list = try? await services.medals.skinTotal(medalId: medalId, encUin: memberId) {
            total = list.total > 0 ? list.total : list.skins.count
        }

        do {
            let detail = try await services.medals.detail(
                services.hallURL(memberId),
                medalId: medalId,
                encUin: memberId
            )
            if let fan = detail.fan, !fan.name.isEmpty { artistName = fan.name }
        } catch {
            self.error = error.localizedDescription
        }

        let flagRef = flag
        await services.medals.scanSkins(
            medalId: medalId,
            medalName: medalName.isEmpty ? medalId : medalName,
            uin: memberId,
            isOwner: isOwner,
            isActive: { flagRef.on },
            onUpdate: { [weak self] list in
                Task { @MainActor in self?.skins = list }
            }
        )
        scanning = false
    }

    /// 演示数据（仅 -demoSkins 截图用）。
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

    var groups: [SkinSeriesGroup] {
        var buckets: [String: [SkinItem]] = [:]
        for skin in skins {
            let raw = skin.categId.trimmingCharacters(in: .whitespaces)
            let key = (raw.isEmpty || raw == "0" || raw.lowercased() == "other") ? "other" : raw
            buckets[key, default: []].append(skin)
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
}

// MARK: - 乐迷皮肤页

struct SkinsView: View {
    @StateObject private var model: SkinsModel
    @State private var selectedSkin: SkinItem?
    @State private var selectedSeries = ""
    @State private var pendingSeries: ProfileDestination?
    /// 刚关掉弹窗的 0.4 秒内不接收新的点击，避免关闭动画中再开另一个弹窗。
    @State private var dismissLock = false
    /// 长按系列卡片的「编辑名字 / 隐藏系列」，两者都按勋章存、对所有成员一致生效。
    @State private var renamedSeries: [String: String]
    /// 隐藏的系列按勋章共享，对所有成员一致生效。
    @State private var hiddenSeries: Set<String>
    @State private var editingSeriesName: String?
    @State private var editDraft = ""
    @Namespace private var zoomNS

    init(memberId: String, medalId: String, medalName: String, scheme: String, seedMember: Member? = nil) {
        _hiddenSeries = State(
            initialValue: Set(MedalLocalStore.hiddenSeries(medalId))
        )
        _renamedSeries = State(
            initialValue: MedalLocalStore.seriesNames(medalId)
        )
        _model = StateObject(
            wrappedValue: SkinsModel(
                memberId: memberId,
                medalId: medalId,
                medalName: medalName,
                scheme: scheme,
                seedMember: seedMember
            )
        )
    }

    var body: some View {
        DetailPageScaffold(
            header: MemberSectionHeader(
                title: model.member.title,
                pic: model.member.pic,
                subtitle: model.headerSubtitle,
                count: "\(model.displayTotal)",
                unit: "款"
            )
        ) {
            if model.groups.isEmpty {
                // 加载中 / 暂无数据都复用同一套块 UI，只喂占位项。
                ForEach(0..<2, id: \.self) { index in
                    SeriesSection(title: "", card: true) {
                        DetailTileGrid(tiles: Self.placeholderTiles(ns: index), zoomNamespace: nil) { _ in }
                    }
                }
            } else {
                ForEach(model.groups.filter { !hiddenSeries.contains($0.name) }) { group in
                    SeriesSection(
                        title: seriesTitle(for: group),
                        trailing: "已收集 \(group.unlockedCount)/\(group.skins.count)",
                        onTrailingTap: { pendingSeries = route(for: group) },
                        card: true
                    ) {
                        DetailTileGrid(
                            tiles: Array(group.skins.prefix(3)).map(DetailTile.init(skin:)),
                            zoomNamespace: zoomNS
                        ) { tile in
                            guard !dismissLock else { return }
                            guard let skin = group.skins.first(where: { $0.id == tile.id }) else { return }
                            selectedSeries = seriesTitle(for: group)
                            selectedSkin = skin
                        }
                    }
                    // 长按出系统原生选项菜单（二级菜单，不自绘）。
                    .contextMenu {
                        Button {
                            // 输入框默认空着，提示文字里放当前系列名。
                            editDraft = ""
                            editingSeriesName = group.name
                        } label: {
                            Text("编辑名字")
                        }
                        Button(role: .destructive) {
                            hiddenSeries.insert(group.name)
                            MedalLocalStore.saveHiddenSeries(model.medalId, Array(hiddenSeries))
                        } label: {
                            Text("隐藏系列")
                        }
                    }
                }
            }
        }
        .navigationTitle(model.medalName.isEmpty ? "乐迷皮肤" : model.medalName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .navigationDestination(isPresented: Binding(
            get: { pendingSeries != nil },
            set: { if !$0 { pendingSeries = nil } }
        )) {
            if let route = pendingSeries {
                pushDestination(route)
            }
        }
        .sheet(item: $selectedSkin, onDismiss: unlockDelay) { skin in
            SkinDetailSheet(
                skin: skin,
                seriesName: selectedSeries,
                uin: model.memberId,
                zoomNamespace: zoomNS
            )
        }
        .alert("编辑名字", isPresented: Binding(
            get: { editingSeriesName != nil },
            set: { if !$0 { editingSeriesName = nil } }
        )) {
            TextField("", text: $editDraft, prompt: Text(displayTitle(editingSeriesName ?? "")))
            Button("取消", role: .cancel) { editingSeriesName = nil }
            Button("保存") {
                if let key = editingSeriesName {
                    let draft = editDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    // 空着保存＝不修改，保留当前名字。
                    if !draft.isEmpty {
                        renamedSeries[key] = draft
                        // 与「隐藏系列」同一套作用域：按勋章存，不是只对这个成员生效。
                        MedalLocalStore.saveSeriesNames(model.medalId, renamedSeries)
                    }
                }
                editingSeriesName = nil
            }
        }
    }

    /// 系列显示名：本地改过名字就用改后的名字。
    private func seriesTitle(for group: SkinSeriesGroup) -> String {
        displayTitle(group.name)
    }

    /// 按分组键取显示名（编辑弹窗的提示文字也用它）。
    private func displayTitle(_ key: String) -> String {
        let custom = renamedSeries[key] ?? ""
        return custom.isEmpty ? key : custom
    }

    static func placeholderTiles(ns: Int) -> [DetailTile] {
        (0..<3).map { index in
            DetailTile(id: "placeholder-\(ns)-\(index)", name: "", subtitle: "", pic: "")
        }
    }

    /// 弹窗关闭后短暂锁一下，避免快速点另一个皮肤时新弹窗高度被旧弹窗动画打断。
    private func unlockDelay() {
        dismissLock = true
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            dismissLock = false
        }
    }

    @ViewBuilder
    private func pushDestination(_ route: ProfileDestination) -> some View {
        switch route {
        case let .skinSeries(member, artistName, seriesName, skins):
            SkinSeriesView(member: member, artistName: artistName, seriesName: seriesName, skins: skins)
        default:
            EmptyView()
        }
    }

    private func route(for group: SkinSeriesGroup) -> ProfileDestination {
        .skinSeries(
            member: model.member,
            artistName: model.artistName,
            seriesName: seriesTitle(for: group),
            skins: group.skins
        )
    }
}

// MARK: - 乐迷皮肤系列页（与乐迷皮肤页同一套 UI，只是只有一组，且不用卡片包裹）

struct SkinSeriesPage: View {
    let member: Member
    let artistName: String
    let seriesName: String
    let skins: [SkinItem]
    let uin: String

    @State private var selectedSkin: SkinItem?
    @State private var dismissLock = false
    @Namespace private var zoomNS

    private var unlockedCount: Int { skins.filter { $0.isUnlocked }.count }

    private var headerSubtitle: String {
        let artist = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = artist.isEmpty ? fallback : artist
        return name.isEmpty ? seriesName : "\(name)的\(seriesName)"
    }

    var body: some View {
        DetailPageScaffold(
            header: MemberSectionHeader(
                title: member.title,
                pic: member.pic,
                subtitle: headerSubtitle,
                count: "\(unlockedCount)",
                unit: "款"
            )
        ) {
            if skins.isEmpty {
                StateNotice(title: "这个系列还没有皮肤")
                    .padding(.horizontal, 16)
            } else {
                SeriesSection(title: "") {
                    DetailTileGrid(
                        tiles: skins.sorted { $0.seq < $1.seq }.map(DetailTile.init(skin:)),
                        zoomNamespace: zoomNS
                    ) { tile in
                        guard !dismissLock else { return }
                        guard let skin = skins.first(where: { $0.id == tile.id }) else { return }
                        selectedSkin = skin
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedSkin, onDismiss: unlockDelay) { skin in
            SkinDetailSheet(
                skin: skin,
                seriesName: seriesName,
                uin: uin,
                zoomNamespace: zoomNS
            )
        }
    }

    private func unlockDelay() {
        dismissLock = true
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            dismissLock = false
        }
    }
}

#Preview {
    NavigationStack {
        SkinsView(memberId: "12345", medalId: "3069960", medalName: "虞书欣乐迷", scheme: "")
    }
}
