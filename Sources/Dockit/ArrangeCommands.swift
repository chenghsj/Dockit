import DockitCore
import SwiftUI

/// The menu for the selected apps. An app's own menu in the window has the same commands.
struct ArrangeCommands: Commands {
    let model: DockModel
    let state: WindowState

    var body: some Commands {
        CommandMenu("排列") {
            // While a name is typed, the keys are for the text.
            let ids = model.renaming == nil && model.renamingCategory == nil ? model.selectedTiles.map(\.id) : []
            Menu("移到類別") {
                ForEach(model.categories) { category in
                    Button(category.name) { model.move(tileIDs: ids, to: category.id) }
                }
            }
            .disabled(ids.isEmpty)
            Button("往前移") { model.shift(tileIDs: ids, by: -1) }
                .keyboardShortcut("[")
                .disabled(ids.isEmpty)
            Button("往後移") { model.shift(tileIDs: ids, by: 1) }
                .keyboardShortcut("]")
                .disabled(ids.isEmpty)
            Divider()
            Button("合成子群組") { model.group(tileIDs: ids) }
                .keyboardShortcut("g")
                .disabled(ids.isEmpty)
            Button("移出子群組") { model.ungroup(tileIDs: ids) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!model.isGrouped(ids))
            Divider()
            // Delete alone does this too, but only while no text is being typed, so it is not a key of the menu.
            Button("從 Dock 移除") { model.remove(tileIDs: ids) }
                .disabled(ids.isEmpty)
            Divider()
            Button("新增類別…") { state.newCategory() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("用所選項目新增類別…") { state.newCategory(with: ids) }
                .keyboardShortcut("n", modifiers: [.command, .control])
                .disabled(ids.isEmpty)
            RestoreDefaultMenu(model: model)
            Divider()
            ResetButton(model: model, state: state)
        }
    }
}

// These two are in the window as well: with its icon kept out of the Dock, the app has no menu bar.

/// Asks whether every app is to go back to where the rules have it, which is always a built-in category. The name
/// must not sound like sorting: that is what the wand does, and this undoes it.
struct ResetButton: View {
    let model: DockModel
    let state: WindowState

    var body: some View {
        Button("全部移回內建類別…") {
            // An app may have been moved away and back.
            if model.returns.isEmpty {
                model.status = .notice(localized("app 都已經在原本的內建類別。"))
            } else {
                state.confirmsReset = true
            }
        }
        .disabled(model.settings.assignments.isEmpty)
    }
}

/// Brings back one of the categories this app comes with, and is only there while one is missing.
struct RestoreDefaultMenu: View {
    let model: DockModel

    var body: some View {
        if !model.deletedDefaults.isEmpty {
            Menu("加回內建類別") {
                ForEach(model.deletedDefaults) { category in
                    Button(category.name, systemImage: category.symbol) { model.restoreDefault(category) }
                }
            }
        }
    }
}
