import MusicUINavigation
import SwiftUI

public struct MusicUIPageToolbarAccessory {
    private let makeView: @MainActor () -> AnyView

    public init<Content: View>(@ViewBuilder _ content: @escaping @MainActor () -> Content) {
        makeView = { AnyView(content()) }
    }

    @MainActor func callAsFunction() -> AnyView { makeView() }
}

extension EnvironmentValues {
    @Entry public var musicUILinkedPlaylistProvider = pageText("在线")
    @Entry public var musicUIPageToolbarAccessory: MusicUIPageToolbarAccessory? = nil
}

struct MusicUIPageToolbar: ToolbarContent {
    @Environment(\.musicUIPageToolbarAccessory) private var accessory
    @Environment(\.musicUISidebarVisible) private var sidebarVisible

    var body: some ToolbarContent {
        if !sidebarVisible, let accessory {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { accessory() }
        }
    }
}

extension View {
    func libraryRootAccountButton() -> some View { modifier(MusicUIRootToolbar()) }
}

private struct MusicUIRootToolbar: ViewModifier {
    @Environment(\.libraryNavigationChrome) private var chrome

    func body(content: Content) -> some View {
        content.toolbar { if chrome?.isRoot == true { MusicUIPageToolbar() } }
    }
}
