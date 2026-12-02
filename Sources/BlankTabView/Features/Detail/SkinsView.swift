import SwiftUI
import UIKit

// MARK: - 乐迷皮肤页

/// 一枚「乐迷」勋章的皮肤列表：数据全部来自 `SkinsFeed`，这里只负责分组展示与交互。
struct SkinsView: View {
    @StateObject private var feed: SkinsFeed
    @State private var selectedSkin: SkinItem?
    @State private var selectedSeries = ""
    @State private var pendingSeries: SkinSeriesRoute?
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
        _hiddenSeries = State(initialValue: Set(MedalLocalStore.hiddenSeries(medalId)))
        _renamedSeries = State(initialValue: MedalLocalStore.seriesNames(medalId))
        _feed = StateObject(
            wrappedValue: SkinsFeed.feed(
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
                title: feed.member.title,
                pic: feed.member.pic,
                subtitle: feed.headerSubtitle,
                count: "\(feed.displayTotal)",
                unit: "款"
            )
        ) {
            if feed.groups.isEmpty {
                // 加载中 / 暂无数据都复用同一套块 UI，只喂占位项。
                ForEach(0..<2, id: \.self) { index in
                    SeriesSection(title: "", card: true) {
                        DetailTileGrid(tiles: Self.placeholderTiles(ns: index), zoomNamespace: nil) { _ in }
                    }
                }
            } else {
                ForEach(visibleGroups) { group in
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
                            editingSeriesName = group.categKey
                        } label: {
                            Text("编辑名字")
                        }
                        Button(role: .destructive) {
                            hiddenSeries.insert(group.categKey)
                            MedalLocalStore.saveHiddenSeries(feed.medalId, Array(hiddenSeries))
                        } label: {
                            Text("隐藏系列")
                        }
                    }
                }
            }
        }
        .navigationTitle(feed.medalName.isEmpty ? "乐迷皮肤" : feed.medalName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await feed.load() }
        .navigationDestination(isPresented: Binding(
            get: { pendingSeries != nil },
            set: { if !$0 { pendingSeries = nil } }
        )) {
            if let route = pendingSeries {
                SkinSeriesView(route: route)
            }
        }
        .sheet(item: $selectedSkin, onDismiss: unlockDelay) { skin in
            SkinDetailSheet(
                skin: skin,
                seriesName: selectedSeries,
                uin: feed.memberId,
                zoomNamespace: zoomNS
            )
        }
        .alert("编辑名字", isPresented: Binding(
            get: { editingSeriesName != nil },
            set: { if !$0 { editingSeriesName = nil } }
        )) {
            TextField("", text: $editDraft, prompt: Text(displayTitle(editingSeriesName ?? "", key: editingSeriesName ?? "")))
            Button("取消", role: .cancel) { editingSeriesName = nil }
            Button("保存") {
                if let key = editingSeriesName {
                    let draft = editDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    // 空着保存＝不修改，保留当前名字。
                    if !draft.isEmpty {
                        renamedSeries[key] = draft
                        // 与「隐藏系列」同一套作用域：按勋章存，不是只对这个成员生效。
                        MedalLocalStore.saveSeriesNames(feed.medalId, renamedSeries)
                    }
                }
                editingSeriesName = nil
            }
        }
    }

    private var visibleGroups: [SkinSeriesGroup] {
        feed.groups.filter { !hiddenSeries.contains($0.categKey) }
    }

    /// 系列显示名：本地改过名字就用改后的名字。
    private func seriesTitle(for group: SkinSeriesGroup) -> String {
        displayTitle(group.name, key: group.categKey)
    }

    /// 按分组键取显示名（编辑弹窗的提示文字也用它）。
    private func displayTitle(_ fallback: String, key: String) -> String {
        let custom = renamedSeries[key] ?? ""
        return custom.isEmpty ? fallback : custom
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

    private func route(for group: SkinSeriesGroup) -> SkinSeriesRoute {
        SkinSeriesRoute(
            member: feed.member,
            artistName: feed.artistName,
            uin: feed.memberId,
            medalId: feed.medalId,
            medalName: feed.medalName,
            seriesKey: group.categKey,
            seriesName: seriesTitle(for: group)
        )
    }
}

// MARK: - 系列详情页

/// 系列详情：与乐迷皮肤页同一套 UI，只是只有一组、且不用卡片包裹；
/// 数据同样来自 `SkinsFeed`，列表页刷到第几页，这里就有第几页。
struct SkinSeriesView: View {
    let route: SkinSeriesRoute

    var body: some View {
        SkinSeriesPage(route: route)
    }
}

struct SkinSeriesPage: View {
    let route: SkinSeriesRoute

    @StateObject private var feed: SkinsFeed
    @State private var selectedSkin: SkinItem?
    @State private var dismissLock = false
    @Namespace private var zoomNS

    init(route: SkinSeriesRoute) {
        self.route = route
        _feed = StateObject(
            wrappedValue: SkinsFeed.feed(
                memberId: route.uin,
                medalId: route.medalId,
                medalName: route.medalName,
                seedMember: route.member
            )
        )
    }

    private var group: SkinSeriesGroup? {
        feed.groups.first { $0.categKey == route.seriesKey }
    }

    private var skins: [SkinItem] {
        group?.skins ?? []
    }

    private var unlockedCount: Int {
        group?.unlockedCount ?? 0
    }

    private var headerSubtitle: String {
        let artist = route.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = route.member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = artist.isEmpty ? fallback : artist
        return name.isEmpty ? route.seriesName : "\(name)的\(route.seriesName)"
    }

    var body: some View {
        DetailPageScaffold(
            header: MemberSectionHeader(
                title: route.member.title,
                pic: route.member.pic,
                subtitle: headerSubtitle,
                count: "\(unlockedCount)",
                unit: "款"
            )
        ) {
            if skins.isEmpty {
                if feed.isRefreshing {
                    SeriesSection(title: "") {
                        DetailTileGrid(tiles: SkinsView.placeholderTiles(ns: 0), zoomNamespace: nil) { _ in }
                    }
                } else {
                    StateNotice(title: "这个系列还没有皮肤")
                        .padding(.horizontal, 16)
                }
            } else {
                SeriesSection(title: "") {
                    DetailTileGrid(
                        tiles: skins.map(DetailTile.init(skin:)),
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
        .task { await feed.load() }
        .sheet(item: $selectedSkin, onDismiss: unlockDelay) { skin in
            SkinDetailSheet(
                skin: skin,
                seriesName: route.seriesName,
                uin: route.uin,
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
