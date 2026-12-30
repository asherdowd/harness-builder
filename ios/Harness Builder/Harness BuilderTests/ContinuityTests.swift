//
//  ContinuityTests.swift
//  Harness BuilderTests
//
//  Saving a run onto the pins, confidence on a flag, plug and harness status,
//  locking, parts, and clearing marks when wiring changes.
//

import Foundation
import Testing
@testable import Harness_Builder

@MainActor
struct ContinuityTests {
    private func w(_ n: Int, _ net: String?, color: String = "GRN") -> Pin {
        Fixture.pin(n, color: color, netId: net, netType: net == nil ? nil : "wire")
    }

    /// A: 1 on W1, 2 on W2. B: 1 on W1, 2 on W2, 3 on W9 (nothing else on W9).
    private func harness() -> Harness {
        Fixture.harness("H1", title: "Engine", plugs: [
            Fixture.connector("A", name: "Alpha", pins: [w(1, "W1"), w(2, "W2")]),
            Fixture.connector("B", name: "Bravo", pins: [w(1, "W1"), w(2, "W2"), w(3, "W9")]),
        ])
    }

    private func pin(_ h: Harness, _ plug: String, _ n: Int) -> Pin? {
        h.connectors.first { $0.id == plug }?.flatPins.first { $0.number == n }?.pin
    }

    private func store() -> HarnessStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        let s = HarnessStore(fileURL: url, library: Fixture.emptyLibrary)
        s.replaceState(AppState(harnesses: [harness()], activeID: "H1"))
        return s
    }

    @Test func aFullPassSavesOhmsAndLocksEveryPlug() throws {
        var h = harness()
        var run = TestRun(harness: h, harnesses: [h], scope: .harness)
        run.record(CheckResult(result: .pass, ohms: 0.3, metered: true))
        run.record(CheckResult(result: .pass, ohms: 0.4, metered: true))
        run.record(.off)
        let locked = Continuity.apply(run, to: &h, date: "2026-12-29T20:00:00Z", meter: "Pokit Pro")
        #expect(locked == ["A", "B"])
        let a1 = try #require(pin(h, "A", 1)?.test)
        #expect(a1.ohms == 0.3)
        #expect(a1.meter == "Pokit Pro")
        #expect(a1.result == .pass)
        #expect(pin(h, "B", 3)?.test?.result == .off)
        #expect(Continuity.status(of: h).complete)
        #expect(Continuity.testedDate(of: h) == "2026-12-29T20:00:00Z")
    }

    @Test func aFlagDropsConfidenceAndAPassPutsItBack() {
        var h = harness()
        var run = TestRun(harness: h, harnesses: [h], scope: .harness)
        run.record(CheckResult(result: .flag, ohms: 3.9, metered: true))
        Continuity.apply(run, to: &h, date: "d1", meter: "Pokit Pro")
        #expect(pin(h, "A", 1)?.confidence == "Low")
        #expect(pin(h, "B", 1)?.test?.priorConfidence == "High")
        #expect(h.connectors.allSatisfy { $0.locked == nil })
        #expect(!Continuity.status(of: h).complete)

        var again = TestRun(harness: h, harnesses: [h], scope: .harness)
        again.record(CheckResult(result: .pass, ohms: 0.3, metered: true))
        Continuity.apply(again, to: &h, date: "d2", meter: "Pokit Pro")
        #expect(pin(h, "A", 1)?.confidence == "High")
        #expect(pin(h, "A", 1)?.test?.priorConfidence == nil)
    }

    @Test func resultsAddUpAcrossRuns() {
        var h = harness()
        var first = TestRun(harness: h, harnesses: [h], scope: .plug("A"))
        first.record(.pass)
        first.record(.pass)
        Continuity.apply(first, to: &h, date: "d1", meter: nil)
        // A is done; B still has its off-canvas pin.
        #expect(h.connectors[0].locked == "d1")
        #expect(h.connectors[1].locked == nil)
        #expect(Continuity.status(of: h.connectors[1]) == Continuity.Status(done: 2, total: 3))
        var second = TestRun(harness: h, harnesses: [h], scope: .plug("B"))
        #expect(second.checks.count == 3)
        second.record(.pass)
        second.record(.pass)
        second.record(.off)
        let locked = Continuity.apply(second, to: &h, date: "d2", meter: nil)
        #expect(locked == ["B"])
        #expect(Continuity.status(of: h).complete)
    }

    @Test func changingAWireClearsBothEndsAndUnlocks() {
        let s = store()
        var h = harness()
        var run = TestRun(harness: h, harnesses: [h], scope: .harness)
        run.record(.pass)
        run.record(.pass)
        run.record(.off)
        _ = s.saveTestRun(run, harnessID: "H1", meter: nil)
        h = s.harnesses[0]
        #expect(h.connectors.allSatisfy { $0.locked != nil })

        // Recolor A pin 1 (on W1): A1 and B1 lose their marks; W2 keeps its.
        s.updatePlug(id: "A") { $0.rows[0].pins[0].color = "RED" }
        h = s.harnesses[0]
        #expect(pin(h, "A", 1)?.test == nil)
        #expect(pin(h, "B", 1)?.test == nil)
        #expect(pin(h, "A", 2)?.test?.result == .pass)
        #expect(pin(h, "B", 3)?.test?.result == .off)
        #expect(h.connectors.allSatisfy { $0.locked == nil })
    }

    @Test func notesAndTestRecordsDontClearMarks() {
        let s = store()
        var run = TestRun(harness: s.harnesses[0], harnesses: s.harnesses, scope: .harness)
        run.record(.pass)
        run.record(.pass)
        run.record(.off)
        _ = s.saveTestRun(run, harnessID: "H1", meter: nil)
        s.updatePlug(id: "A") { $0.description = "A note" }
        #expect(s.harnesses[0].connectors[0].locked != nil)
        #expect(pin(s.harnesses[0], "A", 1)?.test != nil)
    }

    @Test func unlockingKeepsTheMarks() {
        let s = store()
        var run = TestRun(harness: s.harnesses[0], harnesses: s.harnesses, scope: .harness)
        run.record(.pass)
        run.record(.pass)
        run.record(.off)
        _ = s.saveTestRun(run, harnessID: "H1", meter: nil)
        s.unlockPlug(id: "A")
        #expect(s.harnesses[0].connectors[0].locked == nil)
        #expect(pin(s.harnesses[0], "A", 1)?.test?.result == .pass)
    }

    @Test func partsAreFoundEitherWayRoundAndCheckTheirValue() throws {
        let s = store()
        let a = PinKey(plug: "A", pin: 2), b = PinKey(plug: "B", pin: 2)
        s.setPart(WirePart(a: b, b: a, kind: .resistor, ohms: 1.5, tolerance: 0.1), between: b, a, harnessID: "H1")
        let run = TestRun(harness: s.harnesses[0], harnesses: s.harnesses, scope: .harness)
        let part = try #require(Continuity.part(for: run.checks[1], in: s.harnesses[0]))
        #expect(part.accepts(1.6))
        #expect(!part.accepts(1.7))
        #expect(!part.accepts(1.3))
        #expect(part.summary == "Resistor 1.50 Ω ± 10%")
        s.setPart(nil, between: a, b, harnessID: "H1")
        #expect(s.harnesses[0].parts == nil)
    }

    @Test func oldFilesWithoutTestFieldsStillOpen() throws {
        let json = #"{"position":1,"populated":true,"color":"RED"}"#
        let p = try JSONDecoder().decode(Pin.self, from: Data(json.utf8))
        #expect(p.test == nil)
        var withTest = p
        withTest.test = PinTest(result: .pass, ohms: 0.3, date: "d", meter: "Pokit Pro", priorConfidence: nil)
        let back = try JSONDecoder().decode(Pin.self, from: JSONEncoder().encode(withTest))
        #expect(back.test == withTest.test)
    }

    @Test func ohmsAreFormattedForTheirSize() {
        #expect(MeterFormat.ohms(0.3) == "0.30 Ω")
        #expect(MeterFormat.ohms(145) == "145.0 Ω")
        #expect(MeterFormat.ohms(3950000) == "3.95 MΩ")
        #expect(MeterFormat.ohms(.infinity) == "open")
    }
}
