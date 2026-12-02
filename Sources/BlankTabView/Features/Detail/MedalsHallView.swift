import SwiftUI
import UIKit

/// 勋章详情 sheet 入参。
struct MedalSheetTarget: Identifiable {
    let medalId: String
    let medalName: String
    let scheme: String
    let imageUrl: String
    let date: String
    /// 限定编号（接口 NumberInfo.Content，降级读 Corner.Title）。
    var number: String = ""
    /// Corner.Title：可能承载「NO.xxx」也可能承载日期。
    var cornerTitle: String = ""

    var id: String { medalId + "|" + imageUrl }

    /// 编号优先取 NumberInfo，其次取 Corner.Title 里的 NO.x。
    static func numberText(of item: MedalItem) -> String {
        let number = item.numberText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !number.isEmpty && number != "NO.----" { return number }
        let corner = item.cornerTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if corner.hasPrefix("NO.") { return corner }
        return ""
    }
}

// MARK: - Model

@MainActor
final class MedalsHallModel: ObservableObject {
    private let services = AppServices.shared

    let memberId: String

    @Published private(set) var tabs: [MedalTab] = []
    @Published private(set) var results: [ModuleTabResult] = []
    @Published private(set) var selectedIndex = 0
    @Published private(set) var desc = ""
    @Published private(set) var loading = true
    /// 切换分类时的加载态（与首屏 loading 分开，避免卡片闪成错误态）。
    @Published private(set) var tabLoading = false
    @Published private(set) var error: String?
    @Published private(set) var member: Member
    @Published var sheetTarget: MedalSheetTarget?
    /// 当前弹窗所属的系列（模块）名，弹窗标题栏显示它。
    @Published var sheetSeries = ""

    private var page: MedalHallPage?

    init(memberId: String, seedMember: Member? = nil) {
        self.memberId = memberId
        self.member = seedMember ?? AppServices.shared.member(memberId)
    }

    var current: ModuleTabResult? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : results.first
    }

    var medalUnlocked: Int { modules.flatMap(\.items).filter { $0.attained }.count }

    /// 没有任何勋章数据的模块直接不展示。
    var modules: [MedalModule] {
        guard let current, current.success else { return [] }
        return current.modules.filter { !$0.items.isEmpty }
    }

    static let demoTabs: [MedalTab] = (0..<9).map { index in
        // 首个分类取「乐迷」，截图里就能直接看到乐迷用的平铺样式。
        MedalTab(name: index == 0 ? "乐迷" : "分类 \(index + 1)", type: index, id: index)
    }

    static let demoModules: [MedalModule] = (0..<3).map { index in
        MedalModule(
            moduleId: "demo-module-\(index)",
            moduleName: "系列 \(index + 1)",
            items: (0..<3).map { itemIndex in
                var item = MedalItem()
                item.medalId = "demo-\(index)-\(itemIndex)"
                item.name = "\(index + 1)-\(itemIndex + 1) 十周年限定"
                item.picUrl = ""
                // 第一张单级已获得，第二张是分级勋章（只解锁一级），第三张未解锁。
                item.level = itemIndex == 0 ? 3 : (itemIndex == 1 ? 1 : 0)
                item.state = itemIndex == 0 ? 2 : 1
                item.numberText = itemIndex == 1 ? "NO.0025" : ""
                return item
            }
        )
    }

    var errorIndexes: Set<Int> {
        Set(results.indices.filter { !results[$0].success && !results[$0].loading })
    }

    /// 成员信息下方的文案：固定为「的勋章馆」。
    var headerSubtitle: String {
        let artist = member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        return artist.isEmpty ? "的勋章馆" : "\(artist)的勋章馆"
    }

    /// 首屏只解析当前 Tab 的卡片数据（其余 Tab 等点到再拉）。
    func load() async {
        loading = true
        error = nil
        // 仅 CI 截图核对：-demoMedals 直接喂演示数据。
        if ProcessInfo.processInfo.arguments.contains("-demoMedals") {
            tabs = Self.demoTabs
            results = [ModuleTabResult(tab: Self.demoTabs[0], success: true, modules: Self.demoModules)]
            selectedIndex = 0
            loading = false
            return
        }
        // 先把上次落盘的「已获得奖章」摆出来（图片按本机原图展示），再走网络刷新。
        let snapshot = services.medals.cachedHall(memberId)
        if let snapshot, !snapshot.tabs.isEmpty {
            let cachedPage = MedalHallPage(
                encUin: snapshot.encUin,
                desc: snapshot.desc,
                tabs: snapshot.tabs,
                results: snapshot.results,
                currentTabId: snapshot.currentTabId
            )
            page = cachedPage
            tabs = snapshot.tabs
            desc = snapshot.desc
            results = snapshot.results.map { item in
                var copy = item
                if !copy.success { copy.loading = true }
                return copy
            }
            selectedIndex = cachedPage.initialTabIndex
            loading = false
        }
        do {
            let page = try await services.medals.hallPage(services.hallURL(memberId), onlyInitial: true)
            self.page = page
            tabs = page.tabs
            desc = page.desc
            var fresh = page.results
            // 网络没拿到的分类，继续留着落盘里的那份，不把已有内容清掉。
            if let snapshot, snapshot.tabs.count == fresh.count {
                for index in fresh.indices where !fresh[index].success {
                    guard snapshot.results.indices.contains(index) else { continue }
                    if snapshot.results[index].success { fresh[index] = snapshot.results[index] }
                }
                page.results = fresh
            }
            results = fresh
            selectedIndex = page.initialTabIndex
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    func select(_ index: Int) async {
        guard results.indices.contains(index) else { return }
        selectedIndex = index
        if results[index].success { return }
        guard let page else { return }
        tabLoading = true
        defer { tabLoading = false }
        _ = await services.medals.hallTab(page, index: index)
        results = page.results
    }

    // MARK: - 勋章点击

    func openTile(_ item: MedalItem, tabName: String, seriesName: String) -> ProfileDestination? {
        if tabName.contains("乐迷") {
            return .skins(
                memberId: memberId,
                medalId: item.medalId,
                medalName: item.name,
                scheme: item.scheme
            )
        }
        sheetSeries = seriesName
        sheetTarget = MedalSheetTarget(
            medalId: item.medalId,
            medalName: item.name,
            scheme: item.scheme,
            imageUrl: item.picUrl,
            date: item.createTime.isEmpty ? item.cornerTitle : item.createTime,
            number: MedalSheetTarget.numberText(of: item),
            cornerTitle: item.cornerTitle
        )
        return nil
    }
}

// MARK: - View

/// 「已获得奖章」页：与乐迷皮肤页同一套页面代码（DetailPageScaffold + SeriesSection + 共用三列格）。
/// 乐迷 tab 按「系列详情页」的平铺样式（无标题 / 全部 / 箭头），其他 tab 保留系列卡样式。
struct MedalsHallView: View {
    @StateObject private var model: MedalsHallModel
    @State private var pendingPush: ProfileDestination?
    @Namespace private var zoomNS

    init(memberId: String, seedMember: Member? = nil) {
        _model = StateObject(wrappedValue: MedalsHallModel(memberId: memberId, seedMember: seedMember))
    }

    private var showsPlaceholders: Bool {
        model.loading || model.tabLoading
    }

    /// 乐迷 tab：勋章用「系列详情页」的平铺样式，不显示系列标题 / 全部 / 箭头。
    private var isSkinTab: Bool {
        (model.current?.tab.name ?? "").contains("乐迷")
    }

    var body: some View {
        DetailPageScaffold(
            header: MemberSectionHeader(
                title: model.member.title,
                pic: model.member.pic,
                subtitle: model.headerSubtitle,
                count: "\(model.medalUnlocked)",
                unit: "枚"
            )
        ) {
            if model.tabs.count > 1 {
                PillTabsView(
                    titles: model.tabs.map { Fmt.cleanTabName($0.name) },
                    selected: model.selectedIndex,
                    errorIndexes: model.errorIndexes,
                    onSelect: { index in Task { await model.select(index) } }
                )
            }

            if showsPlaceholders {
                // 加载中也用同一套块 UI，只是喂占位项。
                ForEach(0..<2, id: \.self) { index in
                    if isSkinTab {
                        SeriesSection(title: "") {
                            DetailTileGrid(tiles: Self.placeholderTiles(ns: index), zoomNamespace: nil) { _ in }
                        }
                    } else {
                        placeholderCard(ns: index)
                    }
                }
            } else {
                ForEach(Array(model.modules.enumerated()), id: \.offset) { _, module in
                    if isSkinTab {
                        skinModuleSection(module)
                    } else {
                        moduleCard(module, tabName: model.current?.tab.name ?? "")
                    }
                }
            }

            if let error = model.error, !showsPlaceholders {
                DetailPageNotice(
                    StateNotice(title: "勋章数据加载失败", message: error, actionTitle: "重试") {
                        Task { await model.load() }
                    }
                )
            } else if !showsPlaceholders, let current = model.current, !current.success {
                DetailPageNotice(
                    StateNotice(title: "该分类加载失败", message: current.error, actionTitle: "重试") {
                        Task { await model.select(model.selectedIndex) }
                    }
                )
            } else if !showsPlaceholders, model.modules.isEmpty {
                DetailPageNotice(StateNotice(title: "暂无奖章数据"))
            }
        }
        .navigationTitle("已获得奖章")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $model.sheetTarget) { target in
            MedalDetailSheet(
                memberId: model.memberId,
                target: target,
                seriesName: model.sheetSeries,
                zoomNamespace: zoomNS
            )
        }
        .navigationDestination(isPresented: Binding(
            get: { pendingPush != nil },
            set: { if !$0 { pendingPush = nil } }
        )) {
            if let route = pendingPush {
                pushDestination(route)
            }
        }
    }

    /// 加载中的占位（非乐迷 tab）：与真实卡完全同一套组件，只是数据为空。
    private func placeholderCard(ns: Int) -> some View {
        SeriesSection(title: "", card: true) {
            DetailTileGrid(tiles: Self.placeholderTiles(ns: ns), zoomNamespace: nil) { _ in }
        }
    }

    static func placeholderTiles(ns: Int) -> [DetailTile] {
        (0..<3).map { index in
            DetailTile(id: "placeholder-\(ns)-\(index)", name: "", subtitle: "", pic: "")
        }
    }

    /// 乐迷 tab 的一组勋章：与系列详情页完全一致，只有三列格，没有标题、「全部」和箭头。
    private func skinModuleSection(_ module: MedalModule) -> some View {
        DetailTileGrid(
            tiles: Array(module.items.prefix(3)).map(DetailTile.init(medal:)),
            zoomNamespace: zoomNS
        ) { tile in
            guard let item = module.items.first(where: { $0.medalId == tile.id }),
                  let route = model.openTile(
                    item,
                    tabName: model.current?.tab.name ?? "乐迷",
                    seriesName: module.moduleName
                  ) else { return }
            pendingPush = route
        }
        .padding(.horizontal, 16)
    }

    /// 非乐迷 tab 的系列卡：标题 + 「全部」+ 三列奖章（不能改名 / 隐藏）。
    private func moduleCard(_ module: MedalModule, tabName: String) -> some View {
        SeriesSection(
            title: module.moduleName.isEmpty ? "模块 \(module.moduleId)" : module.moduleName,
            trailing: module.moduleId.isEmpty ? nil : "全部",
            onTrailingTap: module.moduleId.isEmpty ? nil : {
                pendingPush = .medalModule(
                    memberId: model.memberId,
                    moduleId: module.moduleId,
                    moduleName: module.moduleName,
                    tabName: tabName
                )
            },
            card: true
        ) {
            DetailTileGrid(
                tiles: Array(module.items.prefix(3)).map(DetailTile.init(medal:)),
                zoomNamespace: zoomNS
            ) { tile in
                guard let item = module.items.first(where: { $0.medalId == tile.id }),
                      let route = model.openTile(item, tabName: tabName, seriesName: module.moduleName) else { return }
                pendingPush = route
            }
        }
    }

    @ViewBuilder
    private func pushDestination(_ route: ProfileDestination) -> some View {
        switch route {
        case let .medalModule(memberId, moduleId, moduleName, tabName):
            MedalModuleView(memberId: memberId, moduleId: moduleId, moduleName: moduleName, tabName: tabName)
        case let .skins(memberId, medalId, medalName, scheme):
            SkinsView(
                memberId: memberId,
                medalId: medalId,
                medalName: medalName,
                scheme: scheme,
                seedMember: model.member
            )
        default:
            EmptyView()
        }
    }
}

#Preview {
    NavigationStack {
        MedalsHallView(memberId: "12345")
    }
}
