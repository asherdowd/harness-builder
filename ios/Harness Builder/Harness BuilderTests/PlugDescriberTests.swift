//
//  PlugDescriberTests.swift
//  Harness BuilderTests
//
//  Plug from text: checking the assistant's fill_plug answer, filling the
//  wizard draft from it, listing values it would replace, notes on the draft,
//  and the describe session (question, result, one retry, failures).
//

import Foundation
import Testing
@testable import Harness_Builder

func fillReply(_ json: String, text: String = "") -> String {
    let t = text.isEmpty ? "" : #"{"type":"text","text":"\#(text)"},"#
    return #"{"content":[\#(t){"type":"tool_use","id":"t1","name":"fill_plug","input":\#(json)}],"stop_reason":"tool_use"}"#
}

@MainActor
struct PlugDescriberTests {
    private func decode(_ json: String) throws -> PlugDescription {
        try JSONDecoder().decode(PlugDescription.self, from: Data(json.utf8))
    }

    /// An existing plug in the wizard: pin 1 red 12V feed, pin 2 black, pins 3-6 empty.
    private func editingDraft(notes: String? = nil) -> PlugDraft {
        var c = Fixture.connector("EH-07", name: "Injector plug", shape: "rectangular-block",
                                  pins: [Fixture.pin(1, color: "RED", guess: "12V feed"), Fixture.pin(2, color: "BLK", guess: nil),
                                         Fixture.pin(3, color: nil, guess: nil), Fixture.pin(4, color: nil, guess: nil),
                                         Fixture.pin(5, color: nil, guess: nil), Fixture.pin(6, color: nil, guess: nil)],
                                  perRow: 3)
        c.description = notes
        return PlugDraft(editing: c)
    }

    // MARK: new plug

    @Test func newSquarePlugIsFilledAndMarkedGuess() throws {
        let d = try decode(#"{"shape":"square-4pin","name":"Thermostat plug","notes":"Gray, by the thermostat housing","pins":[{"pin":1,"color":"GRN/WHT"},{"pin":2,"color":"blk"},{"pin":3,"color":"YEL"},{"pin":4,"color":"RED/BLU","role":"power"}]}"#)
        let r = try PlugDescriber.build(d, mode: .newPlug, onto: nil).get()
        #expect(r.draft.shape == "square-4pin")
        #expect(r.draft.name == "Thermostat plug")
        #expect(r.draft.notes == "Gray, by the thermostat housing")
        #expect(r.draft.pins.map(\.color) == ["GRN/WHT", "BLK", "YEL", "RED/BLU"])
        #expect(r.draft.pins.allSatisfy { $0.confidence == "Low" })
        #expect(r.draft.pins[3].role == "power")
        #expect(r.filledPins == 4)
        #expect(r.replacements.isEmpty)
        #expect(r.emptyOnly == r.draft)
    }

    @Test func newGridPlugTakesRowsAndCols() throws {
        let d = try decode(#"{"shape":"rectangular-block","name":"ECU A","rows":3,"cols":8,"pins":[{"pin":24,"color":"BRN"}]}"#)
        let r = try PlugDescriber.build(d, mode: .newPlug, onto: nil).get()
        #expect(r.draft.total == 24)
        #expect(r.draft.pins[23].color == "BRN")
        #expect(r.draft.pins[0].color == nil)
        #expect(r.draft.pins[0].confidence == "High")   // untouched pins are not marked Guess
        #expect(r.filledPins == 1)
    }

    @Test func undescribedPinsStayBlank() throws {
        let d = try decode(#"{"shape":"inline-block","name":"Inline","cols":6,"pins":[{"pin":2,"color":"GRN"}]}"#)
        let r = try PlugDescriber.build(d, mode: .newPlug, onto: nil).get()
        #expect(r.draft.pins.count == 6)
        #expect(r.draft.pins.filter { $0.color != nil }.count == 1)
    }

    @Test func newPlugNeedsAShapeAndAName() throws {
        let noShape = try decode(#"{"name":"X","pins":[]}"#)
        #expect(throws: DescribeProblems.self) { try PlugDescriber.build(noShape, mode: .newPlug, onto: nil).get() }
        let noName = try decode(#"{"shape":"square-2pin","pins":[]}"#)
        #expect(throws: DescribeProblems.self) { try PlugDescriber.build(noName, mode: .newPlug, onto: nil).get() }
    }

    @Test func badValuesAreRejectedWithTheReason() throws {
        let d = try decode(#"{"shape":"square-4pin","name":"P","rows":2,"pins":[{"pin":9,"color":"GRN"},{"pin":1,"color":"PURPLE"},{"pin":2,"gauge":7},{"pin":3,"role":"hot"}]}"#)
        guard case .failure(let p) = PlugDescriber.build(d, mode: .newPlug, onto: nil) else {
            Issue.record("expected a failure"); return
        }
        let all = p.messages.joined(separator: " ")
        #expect(all.contains("fixed size"))
        #expect(all.contains("Pin 9"))
        #expect(all.contains("PURPLE"))
        #expect(all.contains("7"))
        #expect(all.contains("hot"))
    }

    @Test func oversizeGridIsRejected() throws {
        let d = try decode(#"{"shape":"rectangular-block","name":"Huge","rows":6,"cols":20}"#)
        #expect(throws: DescribeProblems.self) { try PlugDescriber.build(d, mode: .newPlug, onto: nil).get() }
    }

    // MARK: pins mode

    @Test func pinsModeFillsEmptyPinsWithoutAsking() throws {
        let d = try decode(#"{"pins":[{"pin":3,"color":"BLU"},{"pin":4,"color":"GRN","gauge":18}]}"#)
        let r = try PlugDescriber.build(d, mode: .pins, onto: editingDraft()).get()
        #expect(r.replacements.isEmpty)
        #expect(r.draft.pins[2].color == "BLU")
        #expect(r.draft.pins[3].gauge == 18)
        #expect(r.draft.pins[2].confidence == "Low")
        #expect(r.draft.pins[0].confidence == "High")
        #expect(r.draft.name == "Injector plug")
        #expect(r.filledPins == 2)
    }

    @Test func pinsModeListsReplacementsAndCanFillEmptyOnly() throws {
        let d = try decode(#"{"pins":[{"pin":1,"color":"BRN"},{"pin":3,"color":"BLU"}]}"#)
        let r = try PlugDescriber.build(d, mode: .pins, onto: editingDraft()).get()
        #expect(r.replacements.count == 1)
        #expect(r.replacements[0].pin == 1)
        #expect(r.replacements[0].before == "RED")
        #expect(r.replacements[0].after == "BRN")
        #expect(r.draft.pins[0].color == "BRN")
        #expect(r.draft.pins[0].confidence == "Low")
        // Fill empty only keeps pin 1 as it was, and still fills pin 3.
        #expect(r.emptyOnly.pins[0].color == "RED")
        #expect(r.emptyOnly.pins[0].confidence == "High")
        #expect(r.emptyOnly.pins[2].color == "BLU")
    }

    @Test func pinsModeFillsAnEmptyFieldOnASetPin() throws {
        // Pin 2 has a color but no function: the function is filled without asking.
        let d = try decode(#"{"pins":[{"pin":2,"function":"Ground"}]}"#)
        let r = try PlugDescriber.build(d, mode: .pins, onto: editingDraft()).get()
        #expect(r.replacements.isEmpty)
        #expect(r.draft.pins[1].guess == "Ground")
        #expect(r.draft.pins[1].color == "BLK")
    }

    @Test func sameValueIsNotAReplacement() throws {
        let d = try decode(#"{"pins":[{"pin":1,"color":"RED"}]}"#)
        guard case .success(let r) = PlugDescriber.build(d, mode: .pins, onto: editingDraft()) else {
            Issue.record("expected success"); return
        }
        #expect(r.replacements.isEmpty)
        #expect(r.filledPins == 0)
        #expect(r.draft.pins[0].confidence == "High")
    }

    @Test func pinsModeCantChangeTheLayout() throws {
        let d = try decode(#"{"shape":"square-4pin","pins":[{"pin":1,"color":"GRN"}]}"#)
        #expect(throws: DescribeProblems.self) { try PlugDescriber.build(d, mode: .pins, onto: self.editingDraft()).get() }
    }

    @Test func pinsModeRenamesOnlyWhenNamedAndListsIt() throws {
        let d = try decode(#"{"name":"Injector 1 plug","pins":[]}"#)
        let r = try PlugDescriber.build(d, mode: .pins, onto: editingDraft()).get()
        #expect(r.draft.name == "Injector 1 plug")
        #expect(r.replacements.map(\.field) == ["Name"])
        #expect(r.emptyOnly.name == "Injector plug")
    }

    @Test func notesFillWhenEmptyAndAreListedWhenReplaced() throws {
        let d = try decode(#"{"notes":"Under the intake, next to EH-06"}"#)
        let empty = try PlugDescriber.build(d, mode: .pins, onto: editingDraft()).get()
        #expect(empty.replacements.isEmpty)
        #expect(empty.draft.notes == "Under the intake, next to EH-06")

        let set = try PlugDescriber.build(d, mode: .pins, onto: editingDraft(notes: "Driver side")).get()
        #expect(set.replacements.map(\.field) == ["Notes"])
        #expect(set.emptyOnly.notes == "Driver side")
    }

    @Test func anAnswerThatFillsNothingIsRejectedInPinsMode() throws {
        let d = try decode(#"{"pins":[]}"#)
        #expect(throws: DescribeProblems.self) { try PlugDescriber.build(d, mode: .pins, onto: self.editingDraft()).get() }
    }

    // MARK: the prompt

    @Test func promptCarriesTheDataEntryRules() {
        let p = PlugDescriber.systemPrompt(mode: .newPlug, draft: nil)
        #expect(p.contains("left to right"))
        #expect(p.contains("locking tab"))
        #expect(p.contains("top"))
        #expect(p.contains("notes"))
        #expect(p.contains("square-4pin"))
    }

    @Test func pinsPromptDescribesTheDraftAndForbidsLayoutChanges() {
        let p = PlugDescriber.systemPrompt(mode: .pins, draft: editingDraft(notes: "Driver side"))
        #expect(p.contains("Injector plug"))
        #expect(p.contains("pin 1: color RED; does: 12V feed"))
        #expect(p.contains("pin 3: nothing set"))
        #expect(p.contains("Notes: Driver side"))
        #expect(p.contains("don't set shape"))
        #expect(!p.contains("square-4pin:"))
    }

    // MARK: notes on the draft

    @Test func notesCountAsAChange() {
        var d = editingDraft(notes: "Driver side")
        #expect(d.notes == "Driver side")
        #expect(!d.hasChanges)
        d.notes = "Driver side, by the fuse box"
        #expect(d.notesChanged)
        #expect(d.hasChanges)

        var n = PlugDraft(newShape: "square-2pin")
        #expect(!n.hasChanges)
        n.notes = "By the fan"
        #expect(n.hasChanges)
    }

    @Test func oldSavedDraftsWithoutNotesStillLoad() throws {
        var d = PlugDraft(newShape: "square-2pin")
        d.name = "Fan"
        var json = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(d)) as! [String: Any]
        json.removeValue(forKey: "notes")
        let back = try JSONDecoder().decode(PlugDraft.self, from: try JSONSerialization.data(withJSONObject: json))
        #expect(back.name == "Fan")
        #expect(back.notes == nil)
    }
}

@MainActor
struct PlugDescribeSessionTests {
    private func session(_ mode: DescribeMode, _ script: Script?, draft: PlugDraft? = nil, model: String = "claude-haiku-5-5") -> PlugDescribeSession {
        PlugDescribeSession(mode: mode, draft: draft) {
            guard let script else { return nil }
            return AnthropicClient(key: "sk-ant-test", model: model, send: script.send)
        }
    }

    private let good = #"{"shape":"square-2pin","name":"Fan plug","pins":[{"pin":1,"color":"BLU"},{"pin":2,"color":"BLK"}]}"#
    private let bad = #"{"shape":"square-2pin","name":"Fan plug","pins":[{"pin":1,"color":"TEAL"}]}"#

    @Test func aGoodAnswerBecomesAResult() async {
        let script = Script([(200, fillReply(good))])
        let s = session(.newPlug, script)
        await s.send("square 2 pin fan plug, top blue, bottom black")
        guard case .result(let r)? = s.outcome else { Issue.record("expected a result"); return }
        #expect(r.draft.pins.map(\.color) == ["BLU", "BLK"])
        #expect(s.errorText == nil)
        #expect(!s.busy)
        // It sends the wizard's own tool, not the chat's.
        let tools = script.lastBody["tools"] as? [[String: Any]]
        #expect(tools?.first?["name"] as? String == "fill_plug")
    }

    @Test func aQuestionIsShownAndTheAnswerGoesBackWithIt() async {
        let script = Script([(200, fillReply(#"{"question":"Two rows of two, or one row of four?"}"#)), (200, fillReply(good))])
        let s = session(.newPlug, script)
        await s.send("4 pin plug")
        #expect(s.question == "Two rows of two, or one row of four?")
        await s.send("two rows")
        guard case .result? = s.outcome else { Issue.record("expected a result"); return }
        let msgs = script.lastBody["messages"] as? [[String: Any]]
        #expect(msgs?.count == 3)
        #expect(msgs?[1]["role"] as? String == "assistant")
    }

    @Test func aRejectedAnswerGetsOneChanceToBeFixed() async {
        let script = Script([(200, fillReply(bad)), (200, fillReply(good))])
        let s = session(.newPlug, script)
        await s.send("fan plug")
        #expect(script.requests.count == 2)
        let msgs = script.lastBody["messages"] as? [[String: Any]]
        let complaint = msgs?.last?["content"] as? String ?? ""
        #expect(complaint.contains("TEAL"))
        guard case .result? = s.outcome else { Issue.record("expected a result"); return }
    }

    @Test func twoRejectedAnswersShowAnError() async {
        let script = Script([(200, fillReply(bad)), (200, fillReply(bad))])
        let s = session(.newPlug, script)
        await s.send("fan plug")
        #expect(s.outcome == nil)
        #expect(s.errorText?.contains("TEAL") == true)
    }

    @Test func noKeyShowsTheKeyMessage() async {
        let s = session(.newPlug, nil)
        await s.send("fan plug")
        #expect(s.errorText == AIError.noKey.errorDescription)
        #expect(s.history.isEmpty)
    }

    @Test func networkErrorsAreShown() async {
        let s = session(.newPlug, Script([(429, #"{"error":{"message":"slow down"}}"#)]))
        await s.send("fan plug")
        #expect(s.errorText == AIError.rateLimited(retryAfter: nil).errorDescription)
    }

    @Test func pinsModeSendsTheDraft() async {
        var c = Fixture.connector("P1", name: "Relay plug", pins: [Fixture.pin(1, color: "RED", guess: nil), Fixture.pin(2, color: nil, guess: nil)])
        c.description = nil
        let draft = PlugDraft(editing: c)
        let script = Script([(200, fillReply(#"{"pins":[{"pin":2,"color":"GRN"}]}"#))])
        let s = session(.pins, script, draft: draft)
        await s.send("pin 2 green")
        let system = script.lastBody["system"] as? String ?? ""
        #expect(system.contains("Relay plug"))
        guard case .result(let r)? = s.outcome else { Issue.record("expected a result"); return }
        #expect(r.draft.pins[1].color == "GRN")
        #expect(r.draft.pins[0].color == "RED")
    }

    // MARK: retry with Sonnet

    @Test func twoRejectedHaikuAnswersOfferSonnet() async {
        let s = session(.newPlug, Script([(200, fillReply(bad)), (200, fillReply(bad))]))
        await s.send("fan plug")
        #expect(s.canRetryWithSonnet)
    }

    @Test func retryWithSonnetSendsTheSameRequestWithSonnet() async {
        let script = Script([(200, fillReply(bad)), (200, fillReply(bad)), (200, fillReply(good))])
        let s = session(.newPlug, script)
        await s.send("fan plug")
        await s.retryWithSonnet()
        #expect(script.requests.count == 3)
        let model = script.lastBody["model"] as? String
        #expect(model == AIModels.sonnet.id)
        let msgs = script.lastBody["messages"] as? [[String: Any]] ?? []
        let lastSent = msgs.last?["content"] as? String
        #expect(lastSent == "fan plug")
        #expect(s.errorText == nil)
        #expect(!s.canRetryWithSonnet)
        guard case .result? = s.outcome else { Issue.record("expected a result"); return }
    }

    @Test func sonnetIsOfferedOnlyOnce() async {
        let script = Script(Array(repeating: (200, fillReply(bad)), count: 4))
        let s = session(.newPlug, script)
        await s.send("fan plug")
        await s.retryWithSonnet()
        #expect(script.requests.count == 4)
        #expect(s.errorText?.contains("TEAL") == true)
        #expect(!s.canRetryWithSonnet)
    }

    @Test func sonnetIsNotOfferedWhenAlreadyOnSonnet() async {
        let s = session(.newPlug, Script([(200, fillReply(bad)), (200, fillReply(bad))]), model: AIModels.sonnet.id)
        await s.send("fan plug")
        #expect(!s.canRetryWithSonnet)
    }

    @Test func sonnetIsNotOfferedForOtherFailures() async {
        let s = session(.newPlug, Script([(429, #"{"error":{"message":"slow down"}}"#)]))
        await s.send("fan plug")
        #expect(s.errorText != nil)
        #expect(!s.canRetryWithSonnet)
    }
}
