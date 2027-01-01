import DockitCore
import Observation
import SwiftUI

/// What the window shows under the preview of the Dock: the arrangement, or the settings by what they are
/// about. Everything is in the one window, so that each change shows in the preview above it.
enum WindowPage: CaseIterable {
    case arrange, separators, dock, groups, general, about

    /// The pages of the settings, in the order of their tabs.
    static let settings = allCases.filter { $0 != .arrange }

    var name: String {
        switch self {
        case .arrange: localized("排列")
        case .separators: localized("分隔")
        case .dock: "Dock"
        case .groups: localized("子群組")
        case .general: localized("一般")
        case .about: localized("關於")
        }
    }

    /// In the menu bar, which keeps the language the app was opened in: the system's own menus there do,
    /// and one language is better than two.
    var menuName: LocalizedStringKey {
        switch self {
        case .arrange: "排列"
        case .separators: "分隔"
        case .dock: "Dock"
        case .groups: "子群組"
        case .general: "一般"
        case .about: "關於"
        }
    }
}

/// What the window shows, and what it shows on top of the arrangement. Menu commands reach it from
/// outside the window.
@MainActor @Observable
final class WindowState {
    /// Where a category's settings open: beside its card, or under its part of the preview.
    enum Place { case board, preview }

    /// The category in the sheet with all symbols: a new one, or one that gets another symbol.
    var editing: DockCategory?
    /// Apps that go into the new category once it is saved.
    var members: [String] = []
    /// The category whose settings are open, and where.
    var info: (id: String, place: Place)?
    var confirmsReset = false
    /// What the sheet about Accessibility is shown for.
    var asking: Permissions.Use?
    var page = WindowPage.arrange {
        didSet { if page != .arrange { settingsPage = page } }
    }
    /// The page of the settings that was open last, which is where they open again.
    private(set) var settingsPage = WindowPage.separators
    /// An app to bring into view once the board is back.
    @ObservationIgnored private var awaited: String?
    @ObservationIgnored let geometry = WorkspaceGeometry()

    /// Whether the settings show in place of the arrangement.
    var showsSettings: Bool {
        get { page != .arrange }
        set { page = newValue ? settingsPage : .arrange }
    }

    func newCategory(with members: [String] = []) {
        // Where the new category will be.
        page = .arrange
        self.members = members
        editing = DockCategory(name: "", symbol: "folder", color: .blue)
    }

    /// Brings an app on the board into view. The board comes back first if the settings are in its place.
    func show(_ id: String) {
        if page == .arrange {
            geometry.showCell(id)
        } else {
            awaited = id
            page = .arrange
            // The board has kept its scroll view while the settings were in its place, and will not say that
            // it has one again. Not while the views are being updated.
            Task { showAwaited() }
        }
    }

    /// For the board, once it has its scroll view again.
    func showAwaited() {
        guard let id = awaited, geometry.boardScrollView != nil else { return }
        awaited = nil
        geometry.showCell(id)
    }

    func showsInfo(of id: String, _ place: Place) -> Bool {
        info?.id == id && info?.place == place
    }
}
