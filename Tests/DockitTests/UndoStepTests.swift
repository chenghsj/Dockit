import AppKit
import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome")]

/// What is one step to undo: all that a slider changes while it is held, a colour while it is picked, and any
/// other change by itself.
@MainActor @Suite struct UndoStepTests {
    /// Something that a slider sets.
    struct Setting: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let step: String
        /// Sets it to a share of its range.
        let set: @MainActor @Sendable (DockModel, Double) -> Void
        let value: @MainActor @Sendable (DockModel) -> Double?

        static let all = [
            Setting(testDescription: "separator", step: "變更分隔方式") {
                $0.setSpacer(Separator(.line, position: $1))
            } value: { $0.settings.spacer.position },
            Setting(testDescription: "separator of one place", step: "變更分隔方式") {
                $0.setSeparator(Separator(.line, position: $1), before: "communication")
            } value: { $0.settings.separators["communication"]?.position },
            Setting(testDescription: "divider", step: "調整分隔線") {
                var style = $0.settings.dividerStyle
                style.length = $1
                $0.setDividerStyle(style)
            } value: { $0.settings.dividerStyle.length },
            Setting(testDescription: "block padding", step: "區塊留白") { $0.setBlockPadding($1) } value: { $0.settings.blockPadding },
            Setting(testDescription: "block corner", step: "圓角") { $0.setBlockCorner($1 / 2) } value: { $0.settings.blockCorner * 2 },
            Setting(testDescription: "indicator", step: "調整指示燈") {
                var style = $0.settings.indicator
                style.opacity = $1
                $0.setIndicator(style)
            } value: { $0.settings.indicator.opacity },
            Setting(testDescription: "timing", step: "調整 Dock 出現方式") {
                var timing = $0.timing
                timing.delay = $1
                $0.setTiming(timing)
            } value: { $0.timing.delay },
        ]
    }

    /// A model with an undo manager, and a way to have each event be a group of its own, as in the app.
    @MainActor private final class Steps {
        let fixture: Fixture
        let undo = UndoManager()
        var model: DockModel { fixture.model }

        init() throws {
            fixture = try Fixture(apps)
            model.undoManager = undo
        }

        func event(_ change: () -> Void) async {
            change()
            // The manager opens a group for the first step of an event, and closes it when that is over.
            for _ in 0..<1000 where undo.groupingLevel > 0 { try? await Task.sleep(for: .milliseconds(1)) }
            #expect(undo.groupingLevel == 0)
        }

        /// Takes hold of a slider, has it set these values, and lets go.
        func hold(_ setting: Setting, _ values: [Double]) async {
            await event { model.holdSlider(true) }
            for value in values { await event { setting.set(model, value) } }
            await event { model.holdSlider(false) }
        }

        /// How many steps there are to undo. Undoes them all.
        func undoAll() -> Int {
            var count = 0
            while undo.canUndo { undo.undo(); count += 1 }
            return count
        }
    }

    @Test(arguments: Setting.all) func aMovementOfASliderIsOneStep(_ setting: Setting) async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { setting.set(model, 0.5) }
        undo.removeAllActions()
        await steps.hold(setting, [0.4, 0.3, 0.2])
        #expect(setting.value(model) == 0.2 && undo.canUndo && undo.undoActionName == setting.step)
        await steps.hold(setting, [0.6, 0.7])
        undo.undo()
        #expect(setting.value(model) == 0.2)
        undo.undo()
        #expect(setting.value(model) == 0.5 && !undo.canUndo)
        undo.redo()
        undo.redo()
        #expect(setting.value(model) == 0.7 && !undo.canRedo)
    }

    @Test(arguments: Setting.all) func aMovementThatComesToNothingLeavesNoTrace(_ setting: Setting) async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { setting.set(model, 0.4) }
        await steps.event { setting.set(model, 0.8) }
        undo.undo()
        // Taken hold of and let go, set to what it was, and moved away and back.
        for values in [[], [0.4], [0.5, 0.3, 0.4]] {
            await steps.hold(setting, values)
            #expect(setting.value(model) == 0.4 && undo.canUndo && undo.canRedo)
        }
        undo.redo()
        #expect(setting.value(model) == 0.8)
        #expect(steps.undoAll() == 2)
    }

    @Test(arguments: Setting.all) func aChangeWithoutASliderBeingHeldIsOneStep(_ setting: Setting) async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        for value in [0.4, 0.6, 0.6, 0.7] { await steps.event { setting.set(steps.model, value) } }
        #expect(steps.undo.undoActionName == setting.step)
        #expect(steps.undoAll() == 3)
    }

    @Test func aDelayThatIsChosenIsNotTheSystemsOwnThoughItIsAsLong() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let model = steps.model
        #expect(model.timing.delay == nil)
        let timing = Setting.all[6]
        await steps.hold(timing, [0.3, DockTiming.systemDelay])
        #expect(model.timing.delay == DockTiming.systemDelay && steps.undo.canUndo)
        steps.undo.undo()
        #expect(model.timing.delay == nil && !steps.undo.canUndo)
    }

    @Test func choosingOtherMarksIsOneStepAndKept() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        let file = Storage(directory: steps.fixture.directory)
        await steps.event { model.setMarks(.none) }
        #expect(model.marks == .none && undo.undoActionName == "調整指示燈" && file.loadSettings() == model.settings)
        await steps.event { model.setMarks(.own) }
        await steps.event { model.setMarks(.own) }
        #expect(file.loadSettings().indicator.isOwn)
        undo.undo()
        #expect(model.marks == .none)
        undo.undo()
        #expect(model.marks == .system && !undo.canUndo)
    }

    // MARK: Colours

    private func colour(_ green: Double) -> NSColor { NSColor(srgbRed: 1, green: green, blue: 0, alpha: 0.4) }

    @Test func aColourBeingPickedIsOneStep() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { model.move(tileID: "com.apple.mail", to: "browser") }
        // Over three seconds in all, but never one between two of them.
        for (index, green) in [0.1, 0.2, 0.3, 0.4, 0.45].enumerated() {
            await steps.event { model.setDockTint(colour(green), at: 100 + Double(index) * 0.9) }
        }
        let first = model.dockTint
        #expect(undo.undoActionName == "Dock 底色")
        // After a pause it is picked anew.
        await steps.event { model.setDockTint(colour(0.5), at: 105) }
        undo.undo()
        #expect(model.dockTint == first)
        undo.undo()
        #expect(model.dockTint == nil && model.placement["com.apple.mail"] == "browser", "The step before it stays")
        #expect(steps.undoAll() == 1)
    }

    @Test func noColourIsAStepOfItsOwnAndSoIsWhatIsPickedAfterAnotherStep() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let model = steps.model
        await steps.event { model.setDockTint(colour(0.1), at: 100) }
        await steps.event { model.setDockTint(nil, at: 100.1) }
        await steps.event { model.setDockTint(colour(0.2), at: 100.2) }
        await steps.event { model.setSpacer(.small) }
        await steps.event { model.setDockTint(colour(0.3), at: 100.3) }
        #expect(steps.undoAll() == 5)
    }

    /// Unlike with a slider: nothing tells when picking ends, and until it did the colour could not be undone.
    @Test func aColourPickedBackToWhereItWasLeavesItsStep() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { model.setDockTint(colour(0.1), at: 100) }
        await steps.event { model.setSpacer(.small) }
        undo.undo()
        #expect(undo.canRedo)
        // The colour it has already is no change.
        await steps.event { model.setDockTint(colour(0.1), at: 200) }
        #expect(undo.canRedo)
        await steps.event { model.setDockTint(colour(0.2), at: 200.1) }
        await steps.event { model.setDockTint(colour(0.1), at: 200.2) }
        #expect(!undo.canRedo)
        #expect(steps.undoAll() == 2)
    }

    @Test func aColourOfALineOrAMarkBeingPickedIsOneStep() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        func line(_ tint: DividerStyle.Tint, _ time: Double) async {
            var style = model.settings.dividerStyle
            style.tint = tint
            await steps.event { model.setDividerStyle(style, at: time) }
        }
        func mark(_ tint: DividerStyle.Tint, _ time: Double) async {
            var style = model.settings.indicator
            style.tint = tint
            await steps.event { model.setIndicator(style, at: time) }
        }
        for set in [line, mark] {
            await set(.black, 100)
            await set(.custom("110000"), 100.1)
            await set(.custom("220000"), 100.2)
            await set(.custom("330000"), 101.1)
            // One of the plain colours is a choice of its own, and so is what is picked after a pause.
            await set(.category, 101.2)
            await set(.custom("440000"), 101.3)
            await set(.custom("550000"), 103)
        }
        for tint in [\DockModel.settings.indicator.tint, \.settings.dividerStyle.tint] {
            #expect(model[keyPath: tint] == .custom("550000"))
            for before in [DividerStyle.Tint.custom("440000"), .category, .custom("330000"), .black] {
                undo.undo()
                #expect(model[keyPath: tint] == before)
            }
            undo.undo()
        }
        #expect(!undo.canUndo && model.settings.dividerStyle == DividerStyle() && model.settings.indicator == IndicatorStyle())
    }

    @Test func anotherSettingOfALineWithAColourOfItsOwnIsAStepOfItsOwn() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        var style = DividerStyle()
        style.tint = .custom("110000")
        await steps.event { steps.model.setDividerStyle(style, at: 100) }
        style.shape = .dashed
        await steps.event { steps.model.setDividerStyle(style, at: 100.1) }
        #expect(steps.undoAll() == 2)
    }

    // MARK: While a slider is held

    private var padding: Setting { Setting.all[3] }

    @Test func anotherCommandWhileASliderIsHeldIsAStepOfItsOwn() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { model.setBlockPadding(0.5) }
        await steps.event { model.holdSlider(true) }
        await steps.event { model.setBlockPadding(0.6) }
        await steps.event { model.reorderCategories(["communication", "browser"]) }
        await steps.event { model.setBlockPadding(0.7) }
        await steps.event { model.holdSlider(false) }
        undo.undo()
        #expect(model.settings.blockPadding == 0.6 && model.filledCategories.map(\.id) == ["communication", "browser"])
        undo.undo()
        #expect(model.settings.blockPadding == 0.6 && model.filledCategories.map(\.id) == ["browser", "communication"])
        undo.undo()
        #expect(model.settings.blockPadding == 0.5)
    }

    /// The toolbar and the menu both ask the manager itself. It takes back the last step it knows, and what the
    /// slider did since goes along: a step that is recorded while it undoes would be one to redo.
    @Test func undoingWhileASliderIsHeldTakesItsMovementAlong() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { model.setBlockPadding(0.5) }
        await steps.event { model.setBlockPadding(0.6) }
        await steps.event { model.holdSlider(true) }
        await steps.event { model.setBlockPadding(0.7) }
        undo.undo()
        #expect(model.settings.blockPadding == 0.5)
        await steps.event { model.holdSlider(false) }
        // One step was undone, and one is there to redo.
        undo.redo()
        #expect(model.settings.blockPadding == 0.7 && !undo.canRedo)
        undo.undo()
        #expect(model.settings.blockPadding == 0.5 && undo.canUndo)
        undo.redo()
        // What a slider goes on to do after that is a movement of its own.
        await steps.event { model.holdSlider(true) }
        await steps.event { model.setBlockPadding(0.8) }
        undo.undo()
        await steps.event { model.setBlockPadding(0.9) }
        await steps.event { model.holdSlider(false) }
        #expect(!undo.canRedo)
        undo.undo()
        #expect(model.settings.blockPadding == 0.5)
    }

    @Test func undoingWhileASliderIsHeldDoesNothingWithoutAStep() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        let before = model.settings.blockPadding
        await steps.event { model.holdSlider(true) }
        await steps.event { model.setBlockPadding(0.7) }
        #expect(!undo.canUndo && !model.canUndo)
        undo.undo()
        #expect(model.settings.blockPadding == 0.7)
        await steps.event { model.setBlockPadding(0.8) }
        await steps.event { model.holdSlider(false) }
        #expect(model.canUndo)
        undo.undo()
        #expect(model.settings.blockPadding == before && !undo.canUndo)
    }

    @Test func aDockWithOtherAppsLeavesNothingToUndoOfASliderThatIsHeld() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        let (model, undo) = (steps.model, steps.undo)
        await steps.event { model.holdSlider(true) }
        await steps.event { model.setBlockPadding(0.7) }
        try steps.fixture.preferences.write(DockContents(apps: (apps + [("com.apple.TV", "TV")]).map(Fixture.tile), others: [Fixture.downloads]))
        await steps.event { model.reload() }
        #expect(model.tiles.count == 4)
        await steps.event { model.holdSlider(false) }
        #expect(!undo.canUndo && model.settings.blockPadding == 0.7)
        // Only what comes after can be undone.
        await steps.hold(padding, [0.8, 0.9])
        undo.undo()
        #expect(model.settings.blockPadding == 0.7 && model.tiles.count == 4)
    }

    @Test func aSliderThatWasNeverLetGoEndsItsMovementWithTheNextOne() async throws {
        let steps = try Steps()
        defer { steps.fixture.tearDown() }
        await steps.event { steps.model.holdSlider(true) }
        await steps.event { steps.model.setBlockPadding(0.5) }
        await steps.hold(padding, [0.6, 0.7])
        steps.undo.undo()
        #expect(steps.model.settings.blockPadding == 0.5)
        #expect(steps.undoAll() == 1)
    }

    /// A slider's steps are the numbers as they are written, and not what comes of multiplying. Or one that comes
    /// back to the 70% it began at would have changed something.
    @Test func aSliderComesBackToTheNumberItBeganAt() {
        for tick in 0...20 {
            #expect(SliderRow.snapped(Double(tick) * 0.05 + 0.01, to: 0.05) == Double(tick * 5) / 100)
        }
        #expect(SliderRow.snapped(0.71, to: 0.05) == DividerStyle().length)
        #expect(SliderRow.snapped(0.58, to: 0.05) == DividerStyle().opacity)
        #expect(SliderRow.snapped(2.7, to: 0.5) == 2.5 && SliderRow.snapped(3.4, to: 1) == 3)
    }
}
