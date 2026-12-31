//
//  ConnectWiresTests.swift
//  Harness BuilderTests
//
//  Connect wires: the plugs offered, joined pairs, suggestions, joining and
//  unlinking in the store, moving a pin off a wire, and continuity marks.
//

import Foundation
import Testing
@testable import Harness_Builder

@MainActor
struct ConnectWiresTests {
    private func p(_ n: Int, _ color: String?, _ job: String?, net: String? = nil, populated: Bool = true) -> Pin {
        Fixture.pin(n, color: color, guess: job, netId: net, netType: net == nil ? nil : "wire", populated: populated)
    }

    /// H1: A (1 on W1, 2 GRN/WHT unjoined, 3 empty), B (1 on W1, 2 BLU unjoined, 3 GRN/WHT, 4 "Tach" on W5).
    /// H2: C (1 on W1).
    private func state() -> AppState {
        AppState(harnesses: [
            Fixture.harness("H1", title: "Engine", plugs: [
                Fixture.connector("A", name: "Alpha", pins: [p(1, "RED", "Power", net: "W1"), p(2, "GRN/WHT", "Tach"),
                                                              p(3, nil, nil, populated: false)]),
                Fixture.connector("B", name: "Bravo", pins: [p(1, "RED", "Power", net: "W1"), p(2, "BLU", "Speed"),
                                                              p(3, "grn/wht", "Signal"), p(4, "YEL", " tach ", net: "W5")]),
            ]),
            Fixture.harness("H2", title: "Dash", plugs: [
                Fixture.connector("C", name: "Charlie", pins: [p(1, "RED", "Power", net: "W1")]),
            ]),
        ], activeID: "H1")
    }

    private func store() throws -> HarnessStore {
        try Fixture.store(state(), at: Fixture.tempFileURL())
    }

    private func pin(_ s: HarnessStore, _ plug: String, _ n: Int) -> Pin? {
        ConnectWires.pin(PinKey(plug: plug, pin: n), in: s.harnesses)
    }

    @Test func otherPlugsListThisHarnessFirstWithJoinedCounts() {
        let others = ConnectWires.others(for: "A", in: state().harnesses)
        #expect(others.map(\.id) == ["B", "C"])
        #expect(others.map(\.sameHarness) == [true, false])
        #expect(others.map(\.joined) == [1, 1])
        #expect(others.last?.harnessTitle == "Dash")
        #expect(ConnectWires.others(for: "nope", in: state().harnesses).isEmpty)
    }

    @Test func theFirstPlugShownIsTheMostJoined() {
        var a = ConnectWires.others(for: "A", in: state().harnesses)
        #expect(ConnectWires.firstChoice(a)?.id == "B")
        a[1].joined = 3
        #expect(ConnectWires.firstChoice(a)?.id == "C")
        a[0].joined = 0; a[1].joined = 0
        #expect(ConnectWires.firstChoice(a)?.id == "B")
    }

    @Test func joinedPairsArePinsOnTheSameWire() throws {
        let h = state().harnesses[0]
        let pairs = ConnectWires.joinedPairs(h.connectors[0], h.connectors[1])
        #expect(pairs.count == 1)
        #expect(pairs.first?.left == 1)
        #expect(pairs.first?.right == 1)
    }

    @Test func suggestionsAreSameColorThenSameJob() {
        let a2 = p(2, "GRN/WHT", "Tach")
        #expect(ConnectWires.suggestion(for: a2, p(3, "grn/wht", "Signal")) == .sameColor)
        #expect(ConnectWires.suggestion(for: a2, p(4, "YEL", " tach ")) == .sameJob)
        #expect(ConnectWires.suggestion(for: a2, p(2, "BLU", "Speed")) == nil)
        #expect(ConnectWires.suggestion(for: a2, p(5, "GRN/WHT", "Tach", populated: false)) == nil)
        // Already on the same wire: nothing to suggest.
        #expect(ConnectWires.suggestion(for: p(1, "RED", "Power", net: "W1"), p(1, "RED", "Power", net: "W1")) == nil)
        // Unlabeled wires don't count as the same job.
        #expect(ConnectWires.suggestion(for: p(1, "BLU", "Not labeled"), p(2, "RED", "not labeled")) == nil)
    }

    @Test func joiningTwoLoosePinsMakesANewWire() throws {
        let s = try store()
        s.joinPins(this: PinKey(plug: "A", pin: 2), other: PinKey(plug: "B", pin: 3))
        let a = try #require(pin(s, "A", 2)), b = try #require(pin(s, "B", 3))
        let net = try #require(a.netId)
        #expect(net.hasPrefix("W-"))
        #expect(b.netId == net)
        #expect(a.netType == "wire")
        #expect(b.netType == "wire")
    }

    @Test func theOtherPinsWireWins() throws {
        let s = try store()
        s.joinPins(this: PinKey(plug: "A", pin: 2), other: PinKey(plug: "B", pin: 4))
        #expect(pin(s, "A", 2)?.netId == "W5")
        #expect(pin(s, "B", 4)?.netId == "W5")
    }

    @Test func thisPinsWireIsKeptWhenTheOtherHasNone() throws {
        let s = try store()
        s.joinPins(this: PinKey(plug: "A", pin: 1), other: PinKey(plug: "B", pin: 2))
        #expect(pin(s, "B", 2)?.netId == "W1")
        #expect(ConnectWires.pinsOnWire("W1|wire", in: s.harnesses).count == 4)
    }

    @Test func emptyPinsAreNeverJoined() throws {
        let s = try store()
        s.joinPins(this: PinKey(plug: "A", pin: 3), other: PinKey(plug: "B", pin: 2))
        #expect(pin(s, "A", 3)?.netId == nil)
        #expect(pin(s, "B", 2)?.netId == nil)
    }

    @Test func movingAPinOffAWireCountsThePinsLeftBehind() {
        let hs = state().harnesses
        // A1 is on W1 with B1 and C1; B4 is on W5.
        #expect(ConnectWires.pinsLeftBehind(this: PinKey(plug: "A", pin: 1), other: PinKey(plug: "B", pin: 4), in: hs) == 2)
        // A2 has no wire yet: nothing left behind.
        #expect(ConnectWires.pinsLeftBehind(this: PinKey(plug: "A", pin: 2), other: PinKey(plug: "B", pin: 4), in: hs) == 0)
        // The other pin has no wire, so this pin keeps its own.
        #expect(ConnectWires.pinsLeftBehind(this: PinKey(plug: "A", pin: 1), other: PinKey(plug: "B", pin: 2), in: hs) == 0)
    }

    @Test func unlinkTakesOnlyThatPinOffTheWire() throws {
        let s = try store()
        s.unlinkPin(PinKey(plug: "B", pin: 1))
        #expect(pin(s, "B", 1)?.netId == nil)
        #expect(pin(s, "B", 1)?.netType == nil)
        #expect(pin(s, "A", 1)?.netId == "W1")
        #expect(pin(s, "C", 1)?.netId == "W1")
    }

    @Test func joiningClearsContinuityMarksAndUnlocksThePlugs() throws {
        var st = state()
        let mark = PinTest(result: .pass, ohms: 0.3, date: "2026-12-29T20:00:00Z", meter: nil, priorConfidence: nil)
        for ci in st.harnesses[0].connectors.indices {
            for ri in st.harnesses[0].connectors[ci].rows.indices {
                for pi in st.harnesses[0].connectors[ci].rows[ri].pins.indices where st.harnesses[0].connectors[ci].rows[ri].pins[pi].populated {
                    st.harnesses[0].connectors[ci].rows[ri].pins[pi].test = mark
                }
            }
            st.harnesses[0].connectors[ci].locked = "2026-12-29T20:00:00Z"
        }
        let s = try Fixture.store(st, at: Fixture.tempFileURL())
        s.joinPins(this: PinKey(plug: "A", pin: 2), other: PinKey(plug: "B", pin: 3))
        #expect(pin(s, "A", 2)?.test == nil)
        #expect(pin(s, "B", 3)?.test == nil)
        #expect(pin(s, "B", 2)?.test != nil)
        let locks = s.harnesses[0].connectors.map(\.locked)
        #expect(locks == [nil, nil])
    }

    @Test func aJoinedWireIsTracedFromBothPlugs() throws {
        let s = try store()
        s.joinPins(this: PinKey(plug: "A", pin: 2), other: PinKey(plug: "B", pin: 3))
        let a = try #require(s.plug(id: "A")).connector
        let fromA = WireTrace.links(for: a.flatPins[1], in: a, harnesses: s.harnesses)
        #expect(fromA.map(\.plugID) == ["B"])
        #expect(fromA.first?.same == true)
        #expect(fromA.first?.precise == true)
        let b = try #require(s.plug(id: "B")).connector
        let fromB = WireTrace.links(for: b.flatPins[2], in: b, harnesses: s.harnesses)
        #expect(fromB.map(\.plugID) == ["A"])
    }

    @Test func cancelPutsEverythingBack() throws {
        let s = try store()
        let before = s.state
        s.joinPins(this: PinKey(plug: "A", pin: 2), other: PinKey(plug: "B", pin: 3))
        s.unlinkPin(PinKey(plug: "C", pin: 1))
        #expect(s.state != before)
        s.replaceState(before)
        #expect(s.state == before)
    }
}
