import SwiftUI

// MARK: - Model

@MainActor
final class MedalModuleModel: ObservableObject {
    private let services = AppServices.shared

    let memberId: String
    let moduleId: String
    let moduleName: String
    let tabName: String

    @Published private(set) var items: [MedalItem] = []
    @Published private(set) var loading = true
    @Published private(set) var loadingMore = false
    @Published private(set) var error: String?
    @Published private(set) var member: Member
    @Published var sheetTarget: MedalSheetTarget?

    private var finished = false

    init(memberId: String, moduleId: String, moduleName: String, tabName: String) {
        self.memberId = memberId
        self.moduleId = moduleId
        self.moduleName = moduleName
        self.tabName = tabName
        self.member = AppServices.shared.member(memberId)
    }

    var unlockedCount: Int { items.filter { $0.attained }.count }

    var headerSubtitle: String {
        let name = moduleName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "的勋章" : "的\(name)"
    }

    static let demoItems: [MedalItem] = (0..<9).map { index in
        var item = MedalItem()
        item.medalId = "demo-series-\(index)"
        item.name = "\(index + 1) 号勋章"
        item.picUrl = ""
        item.level = 3
        item.state = 2
        return item
    }

    func load() async {
        loading = true
        loadingMore = false
        error = nil
        finished = false
        // 仅 CI 截图核对：-demoSeries 直接喂演示数据。
        if ProcessInfo.processInfo.arguments.contains("-demoSeries") {
            items = Self.demoItems
            loading = false
            return
        }
        do {
            let result = try await services.medals.modulePage(
                services.hallURL(memberId),
                moduleId: moduleId,
                encUin: services.medals.cachedHall(memberId)?.encUin ?? memberId
            )
            items = result.items
            finished = result.finished || result.items.isEmpty
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    func loadMoreIfNeeded() async {
        guard !loadingMore, !loading, !finished else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let encUin = services.medals.cachedHall(memberId)?.encUin ?? memberId
            let result = try await services.medals.modulePage(
                services.hallURL(memberId),
                moduleId: moduleId,
                encUin: encUin,
                more: true
            )
            guard !result.items.isEmpty else {
                finished = true
                return
            }
            let known = Set(items.map(\.medalId))
            let fresh = result.items.filter { !known.contains($0.medalId) }
            if fresh.isEmpty && !result.finished {
                finished = true
            } else {
                items.append(contentsOf: fresh)
                finished = result.finished
            }
        } catch {
            // 续拉失败不破坏已有列表，用户可以再划一次重试。
            finished = false
        }
    }

    func openTile(_ item: MedalItem) -> ProfileDestination? {
        if tabName.contains("乐迷") {
            return .skins(
                memberId: memberId,
                medalId: item.medalId,
                medalName: item.name,
                scheme: item.scheme
            )
        }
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

/// 模块详情（卡片右上角「全部」进入）：与乐迷皮肤系列详情页同一套 UI，无卡片包裹、无工具栏标题。
struct MedalModuleView: View {
    @StateObject private var model: MedalModuleModel
    @State private var pendingPush: ProfileDestination?
    @Namespace private var zoomNS

    init(memberId: String, moduleId: String, moduleName: String, tabName: String) {
        _model = StateObject(
            wrappedValue: MedalModuleModel(
                memberId: memberId,
                moduleId: moduleId,
                moduleName: moduleName,
                tabName: tabName
            )
        )
    }

    var body: some View {
        DetailPageScaffold(
            header: MemberSectionHeader(
                title: model.member.title,
                pic: model.member.pic,
                subtitle: model.headerSubtitle,
                count: "\(model.unlockedCount)",
                unit: "枚"
            )
        ) {
            if model.loading {
                // 加载中复用同一套块 UI，只是喂占位项。
                SeriesSection(title: "") {
                    DetailTileGrid(tiles: MedalsHallView.placeholderTiles(ns: 1), zoomNamespace: nil) { _ in }
                }
            } else if model.items.isEmpty {
                DetailPageNotice(StateNotice(title: "这个模块还没有勋章"))
            } else {
                // 与乐迷皮肤系列详情页一致：三列直接平铺，不用卡片包裹。
                DetailTileGrid(
                    tiles: model.items.map(DetailTile.init(medal:)),
                    zoomNamespace: zoomNS,
                    onLastAppear: {
                        // 划到最后一张自动续拉，不再放「加载更多」按钮。
                        Task { await model.loadMoreIfNeeded() }
                    }
                ) { tile in
                    guard let item = model.items.first(where: { $0.medalId == tile.id }),
                          let route = model.openTile(item) else { return }
                    pendingPush = route
                }
                .padding(.horizontal, 16)

                if model.loadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }

            if let error = model.error, !model.loading {
                DetailPageNotice(
                    StateNotice(title: "模块加载失败", message: error, actionTitle: "重试") {
                        Task { await model.load() }
                    }
                )
            }
        }
        .navigationTitle(model.moduleName.isEmpty ? "模块详情" : model.moduleName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .sheet(item: $model.sheetTarget) { target in
            MedalDetailSheet(memberId: model.memberId, target: target, zoomNamespace: zoomNS)
        }
        .navigationDestination(isPresented: Binding(
            get: { pendingPush != nil },
            set: { if !$0 { pendingPush = nil } }
        )) {
            if let route = pendingPush, case let .skins(memberId, medalId, medalName, scheme) = route {
                SkinsView(memberId: memberId, medalId: medalId, medalName: medalName, scheme: scheme)
            }
        }
    }
}
