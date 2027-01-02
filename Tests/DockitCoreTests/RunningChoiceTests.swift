import Foundation
import Testing
@testable import DockitCore

@Suite struct RunningChoiceTests {
    private func read(_ file: String) throws -> DockLook { try JSONDecoder().decode(SorterSettings.self, from: Data(file.utf8)).look }

    private func word(_ separator: Separator) -> String {
        #"{"kind": "\#(separator.kind.rawValue)", "halves": \#(separator.halves), "position": \#(separator.position)}"#
    }

    @Test func itIsWhatGoesBetweenTheCategoriesOrSomethingOfItsOwn() {
        let line = Separator(.line, halves: 3, position: 0.25)
        #expect(RunningChoice.overall.separator(between: line) == line)
        #expect(RunningChoice.overall.separator(between: .large) == .large && RunningChoice.overall.separator(between: .none) == .none)
        // A divider that is an app would stay there without any app to set apart.
        #expect(RunningChoice.overall.separator(between: .divider) == .line)
        for spacer in [line, .large, .divider, .none] {
            #expect(RunningChoice.line.separator(between: spacer) == .line && RunningChoice.none.separator(between: spacer) == .none)
            #expect(RunningChoice.gap.separator(between: spacer) == (spacer == .large ? .large : .small))
        }
    }

    @Test func nothingIsThereToBeginWith() throws {
        for look in [DockLook(), try read("{}"), try read(#"{"separatesRunning": false, "separatorsNow": {"@running": \#(word(.line))}}"#)] {
            #expect(look.running == .none && look.blockRunning == .none && look.runningSeparator == .none)
        }
    }

    /// What versions up to 0.9.3 put there: a gap as wide as between the categories, or a line in a small one.
    private func asBefore(_ kind: Separator.Kind?, between spacer: Separator, inBlocks: Bool) -> Separator {
        (kind ?? (inBlocks ? .gap : .line)) == .gap ? Separator(.gap, halves: spacer.kind == .gap ? spacer.halves : 1) : .line
    }

    @Test func theDockIsAsBeforeWithTheFileOfAnEarlierVersion() throws {
        let spacers = [Separator.line, Separator(.line, halves: 3), Separator(.line, position: 0.2), .small, .large, .divider, .none]
        for inBlocks in [false, true] {
            for spacer in spacers {
                for kind in [nil, Separator.Kind.gap, .line] {
                    let (between, places) = inBlocks ? ("blockSpacerNow", "blockSeparatorsNow") : ("spacerNow", "separatorsNow")
                    let own = kind.map { #""@running": \#(word(Separator($0)))"# } ?? ""
                    let look = try read("""
                        {"splitsDock": \(inBlocks), "separatesRunning": true, "blockSpacer": "small",
                         "\(between)": \(word(spacer)), "\(places)": {\(own)}}
                        """)
                    let before = asBefore(kind, between: spacer, inBlocks: inBlocks)
                    #expect(look.runningSeparator == before, "\(spacer) \(String(describing: kind)) \(inBlocks)")
                    // The same as between the categories was not told apart from following them.
                    #expect((look.currentRunning == .overall) == (before == spacer), "\(spacer) \(String(describing: kind)) \(inBlocks)")
                    #expect(look.currentSeparators.isEmpty)
                    // And so it is once this version has saved it.
                    #expect(try JSONDecoder().decode(DockLook.self, from: JSONEncoder().encode(look)) == look)
                }
            }
        }
    }

    @Test func anEarlierVersionFindsWhatItKnowsOf() throws {
        var look = DockLook()
        look.spacer = .large
        look.running = .overall
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(look)) as? [String: Any])
        #expect(file["separatesRunning"] as? Bool == true && file["separators"] as? [String: String] == ["@running": "small"])
        #expect(file["blockSeparators"] as? [String: String] == [:])
        // It saves the file without the entries that are new.
        file["running"] = nil
        file["blockRunning"] = nil
        let read = try JSONDecoder().decode(DockLook.self, from: JSONSerialization.data(withJSONObject: file))
        #expect(read.running == .overall && read.runningSeparator == .large)
        // One switch is all it has: that is as it is for the kind of Dock that is shown.
        look.splitsDock = true
        file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(look)) as? [String: Any])
        #expect(file["separatesRunning"] as? Bool == false)
    }
}
