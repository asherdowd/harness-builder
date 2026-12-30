//
//  HarnessListTests.swift
//  Harness BuilderTests
//
//  The harness list: search, the line under each name, and reordering.
//

import Foundation
import Testing
@testable import Harness_Builder

@MainActor
struct HarnessListTests {
    private func w(_ n: Int, _ net: String) -> Pin {
        Fixture.pin(n, color: "GRN", netId: net, netType: "wire")
    }

    /// A and B joined by W1 and W2.
    private func wired(_ id: String = "H1") -> Harness {
        Fixture.harness(id, title: "Engine harness", plugs: [
            Fixture.connector("A", pins: [w(1, "W1"), w(2, "W2")]),
            Fixture.connector("B", pins: [w(1, "W1"), w(2, "W2")]),
        ])
    }

    private func state() -> AppState {
        AppState(harnesses: [
            Fixture.harness("H1", title: "Engine harness"),
            Fixture.harness("H2", title: "Dash harness"),
            Fixture.harness("H3", title: "Lighting"),
        ], activeID: "H2")
    }

    @Test func searchMatchesPartOfTheNameInAnyCaseAndKeepsTheOrder() {
        let hs = state().harnesses
        #expect(HarnessListSheet.filter(hs, query: "HARN").map(\.id) == ["H1", "H2"])
        #expect(HarnessListSheet.filter(hs, query: "light").map(\.id) == ["H3"])
        #expect(HarnessListSheet.filter(hs, query: "  ").map(\.id) == ["H1", "H2", "H3"])
        #expect(HarnessListSheet.filter(hs, query: "trailer").isEmpty)
    }

    @Test func theLineUnderTheNameGivesPlugsAndContinuity() {
        #expect(HarnessListSheet.detail(Fixture.harness("H1")) == "0 plugs · Not tested")
        #expect(HarnessListSheet.detail(Fixture.harness("C1", kind: .component,
                                                         plugs: [Fixture.connector("X", pins: Fixture.pins(2))])) == "1 plug · Component")

        var h = wired()
        var run = TestRun(harness: h, harnesses: [h], scope: .harness)
        run.record(CheckResult(result: .pass, ohms: 0.3, metered: true))
        Continuity.apply(run, to: &h, date: "2026-12-29T20:00:00Z", meter: nil)
        #expect(HarnessListSheet.detail(h) == "2 plugs · Continuity: 2 of 4 pins")

        var all = TestRun(harness: h, harnesses: [h], scope: .harness)
        all.record(CheckResult(result: .pass, ohms: 0.3, metered: true))
        all.record(CheckResult(result: .pass, ohms: 0.3, metered: true))
        Continuity.apply(all, to: &h, date: "2026-12-29T20:00:00Z", meter: nil)
        let date = Continuity.display("2026-12-29T20:00:00Z")
        #expect(HarnessListSheet.detail(h) == "2 plugs · Continuity tested · \(date)")
    }

    @Test func reorderingMovesHarnessesAndKeepsTheOpenOne() throws {
        let url = Fixture.tempFileURL(); defer { Fixture.cleanup(url) }
        let store = try Fixture.store(state(), at: url)
        store.moveHarnesses(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(store.harnesses.map(\.id) == ["H3", "H1", "H2"])
        store.moveHarnesses(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(store.harnesses.map(\.id) == ["H1", "H2", "H3"])
        store.moveHarnesses(fromOffsets: IndexSet([0, 1]), toOffset: 3)
        #expect(store.harnesses.map(\.id) == ["H3", "H1", "H2"])
        #expect(store.active.id == "H2")
    }

    @Test func aReorderIsSaved() throws {
        let url = Fixture.tempFileURL(); defer { Fixture.cleanup(url) }
        let store = try Fixture.store(state(), at: url)
        store.moveHarnesses(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        let reopened = try Fixture.store(at: url)
        #expect(reopened.harnesses.map(\.id) == ["H2", "H1", "H3"])
    }
}
