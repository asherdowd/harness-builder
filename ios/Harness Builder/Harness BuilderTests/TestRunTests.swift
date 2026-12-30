//
//  TestRunTests.swift
//  Harness BuilderTests
//
//  The test run: which checks a plug or harness gets, their order, wires
//  that continue elsewhere, OK / Problem / Back / Exit, and the route the
//  canvas draws for one check.
//

import CoreGraphics
import Foundation
import Testing
@testable import Harness_Builder

@MainActor
struct TestRunTests {
    private func w(_ n: Int, _ net: String?, color: String = "GRN") -> Pin {
        Fixture.pin(n, color: color, netId: net, netType: net == nil ? nil : "wire")
    }

    /// A: 1 on W1, 2 on W2, 3 alone. B: 1 on W2, 2 on W3. C: 1 on W1, 2 on W3, 3 on W3.
    private func harness() -> Harness {
        Fixture.harness("H1", title: "Engine", plugs: [
            Fixture.connector("A", name: "Alpha", pins: [w(1, "W1"), w(2, "W2", color: "RED/WHT"), w(3, nil)]),
            Fixture.connector("B", name: "Bravo", pins: [w(1, "W2", color: "RED/WHT"), w(2, "W3")]),
            Fixture.connector("C", name: "Charlie", pins: [w(1, "W1"), w(2, "W3"), w(3, "W3")]),
        ])
    }

    private func names(_ run: TestRun) -> [String] {
        run.checks.map { "\($0.a.plugID)\($0.a.number)>\($0.b.plugID)\($0.b.number)" }
    }

    @Test func eachWireIsCheckedFromItsFirstPinInPlugOrder() {
        let run = TestRun(harness: harness(), harnesses: [harness()], scope: .harness)
        // W1: A1 > C1. W2: A2 > B1. W3 joins three pins: B2 > C2, B2 > C3. A3 has no other end.
        #expect(names(run) == ["A1>C1", "A2>B1", "B2>C2", "B2>C3"])
        #expect(run.checks[1].color == "RED/WHT")
        #expect(run.checks[0].a.plugTitle == "Alpha")
    }

    @Test func aPlugRunPutsThisPlugsPinFirst() {
        let run = TestRun(harness: harness(), harnesses: [harness()], scope: .plug("C"))
        #expect(names(run) == ["C1>A1", "C2>B2", "C3>B2"])
    }

    @Test func aPlugWithNoSharedWiresHasNothingToCheck() {
        let h = Fixture.harness("H1", plugs: [Fixture.connector("A", pins: [w(1, nil), w(2, nil)])])
        let run = TestRun(harness: h, harnesses: [h], scope: .harness)
        #expect(run.checks.isEmpty)
        #expect(run.isFinished)
    }

    @Test func pinsWithoutANetTypeAreNotTheSameWire() {
        let h = Fixture.harness("H1", plugs: [
            Fixture.connector("A", pins: [Fixture.pin(1, netId: "W1", netType: nil)]),
            Fixture.connector("B", pins: [Fixture.pin(1, netId: "W1", netType: nil)]),
        ])
        #expect(TestRun(harness: h, harnesses: [h], scope: .harness).checks.isEmpty)
    }

    @Test func wiresThatContinueElsewhereAreListedNotChecked() {
        let here = harness()
        let dash = Fixture.harness("H2", title: "Dash", plugs: [Fixture.connector("D", pins: [w(1, "W2"), w(2, "W9")])])
        let lone = Fixture.harness("H3", title: "Lights", plugs: [Fixture.connector("E", pins: [w(1, "W9")])])
        var h = here
        h.connectors.append(Fixture.connector("F", name: "Fox", pins: [w(1, "W9")]))
        let run = TestRun(harness: h, harnesses: [h, dash, lone], scope: .harness)
        // W9 has one pin here: an off-canvas step naming both harnesses it reaches.
        let off = run.checks.first { $0.wireKey == "W9|wire" }
        #expect(off?.isOff == true)
        #expect(off?.offTo == ["Dash", "Lights"])
        #expect(off?.a == off?.b)
        let w9 = run.elsewhere.first { $0.pin.plugID == "F" }
        #expect(w9?.harnesses == ["Dash", "Lights"])
        // W2 is checked here and also listed, from its first pin.
        #expect(run.checks.contains { $0.wireKey == "W2|wire" })
        #expect(run.elsewhere.contains { $0.pin.plugID == "A" && $0.pin.number == 2 })
    }

    @Test func okProblemAndBackMoveThroughTheChecks() {
        var run = TestRun(harness: harness(), harnesses: [harness()], scope: .harness)
        #expect(!run.canGoBack)
        run.record(.pass)
        run.record(.problem)
        #expect(run.index == 2)
        run.back()
        #expect(run.index == 1)
        #expect(run.problemCount == 0)
        run.record(.problem)
        run.record(.pass)
        run.record(.pass)
        #expect(run.isFinished)
        #expect(run.okCount == 3)
        #expect(run.problemCount == 1)
        #expect(run.notCheckedCount == 0)
        let problem = run.problems.map { "\($0.a.plugID)\($0.a.number)>\($0.b.plugID)\($0.b.number)" }
        #expect(problem == ["A2>B1"])
        // Recording after the end does nothing.
        run.record(.pass)
        #expect(run.okCount == 3)
    }

    @Test func exitingEarlyLeavesTheRestNotChecked() {
        var run = TestRun(harness: harness(), harnesses: [harness()], scope: .harness)
        run.record(.pass)
        run.stop()
        #expect(run.isFinished)
        #expect(run.current == nil)
        #expect(run.okCount == 1)
        #expect(run.notCheckedCount == 3)
    }

    @Test func aWireWithNoOtherEndIsAnOffCanvasStep() {
        var h = harness()
        h.connectors[0].rows[0].pins[2] = w(3, "W5")
        let run = TestRun(harness: h, harnesses: [h], scope: .harness)
        #expect(names(run) == ["A1>C1", "A2>B1", "A3>A3", "B2>C2", "B2>C3"])
        #expect(run.checks[2].offTo == [])
    }

    @Test func setAsideWiresComeBackInARetestRound() {
        var run = TestRun(harness: harness(), harnesses: [harness()], scope: .harness)
        run.record(CheckResult(result: .pass, ohms: 0.3, metered: true))
        run.testAtTheEnd(ohms: 3.9)
        run.record(.pass)
        run.testAtTheEnd(ohms: nil)
        #expect(run.needsRetestRound)
        #expect(!run.isFinished)
        #expect(run.flagCount == 2)
        #expect(run.setAsideChecks.map(\.wireKey) == ["W2|wire", "W3|wire"])
        run.startRetestRound()
        #expect(run.round == 2)
        #expect(run.roundCount == 2)
        #expect(run.current?.wireKey == "W2|wire")
        run.record(CheckResult(result: .pass, ohms: 0.4, metered: true))
        // Setting aside again in the retest round doesn't start another round.
        run.testAtTheEnd(ohms: 5)
        #expect(run.isFinished)
        #expect(run.okCount == 3)
        #expect(run.flagCount == 1)
    }

    @Test func theRouteRunsFromBothPinsToTheTrunk() throws {
        let h = harness()
        let layout = HarnessLayout(connectors: h.connectors)
        let run = TestRun(harness: h, harnesses: [h], scope: .harness)
        let check = try #require(run.checks.first)
        let route = try #require(WirePaths.checkRoute(layout: layout, check: check))
        let a = try #require(WirePaths.pinPoint(layout: layout, plugID: "A", number: 1))
        let c = try #require(WirePaths.pinPoint(layout: layout, plugID: "C", number: 1))
        #expect(route.lines.count == 3)
        #expect(route.lines[0].first == a)
        #expect(route.lines[1].first == c)
        #expect(route.bounds.contains(a))
        #expect(route.bounds.contains(c))
    }

    @Test func identicalPinsOnOnePlugGetTheirOwnPoints() throws {
        let twin = Fixture.connector("T", pins: [w(1, "W1"), w(1, "W1")])
        let other = Fixture.connector("U", pins: [w(1, "W1")])
        let layout = HarnessLayout(connectors: [twin, other])
        let p1 = try #require(WirePaths.pinPoint(layout: layout, plugID: "T", number: 1))
        let p2 = try #require(WirePaths.pinPoint(layout: layout, plugID: "T", number: 2))
        #expect(p1 != p2)
        #expect(WirePaths.pinPoint(layout: layout, plugID: "T", number: 3) == nil)
        #expect(WirePaths.pinPoint(layout: layout, plugID: "nope", number: 1) == nil)
    }
}
