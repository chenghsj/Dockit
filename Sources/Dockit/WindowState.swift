import DockitCore
import Observation

/// What the window shows on top of the arrangement. Menu commands reach it from outside the window.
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
    @ObservationIgnored let geometry = WorkspaceGeometry()

    func newCategory(with members: [String] = []) {
        self.members = members
        editing = DockCategory(name: "", symbol: "folder", color: .blue)
    }

    func showsInfo(of id: String, _ place: Place) -> Bool {
        info?.id == id && info?.place == place
    }
}
