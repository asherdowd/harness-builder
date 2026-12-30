//
//  TestRun.swift
//  Harness Builder
//
//  A continuity test run: the list of checks for one plug or a whole
//  harness, and where the user is in it. Each linked wire ("same wire": same
//  net and net type, as WirePaths draws it) is checked once, from its first
//  pin in plug order to each of its other pins on this harness. A wire with
//  only one pin on this harness goes off canvas: it gets its own step, which
//  the user accepts (there's nothing here to test it against).
//
//  A flagged wire can be set aside ("Test at the end"); after the last check
//  the run goes back through those in a retest round. HarnessStore.saveTestRun
//  writes the results to the pins when the run ends.
//

import Foundation

struct TestPinRef: Hashable {
    var plugID: String
    var plugTitle: String
    var number: Int

    var key: PinKey { PinKey(plug: plugID, pin: number) }
}

struct TestCheck: Identifiable, Hashable {
    var id: String { "\(a.plugID)#\(a.number)>\(b.plugID)#\(b.number)" }
    /// Where the first probe goes, and where the second goes. For a wire that
    /// goes off canvas, `b` is the same pin as `a`.
    var a: TestPinRef
    var b: TestPinRef
    var color: String?
    /// The wire's key (WirePaths.key).
    var wireKey: String
    /// Set when the wire has no other end on this harness: the other harnesses
    /// it continues on (empty when it isn't drawn anywhere else).
    var offTo: [String]? = nil

    var isOff: Bool { offTo != nil }
}

/// A wire that continues on another harness.
struct TestElsewhere: Hashable {
    var pin: TestPinRef
    var harnesses: [String]
}

enum TestScope: Equatable {
    case harness
    case plug(String)
}

/// What happened to one check.
struct CheckResult: Equatable {
    var result: PinTest.Result
    var ohms: Double? = nil
    /// Tested with the meter (false when the user tapped OK without one).
    var metered = false
}

struct TestRun {
    let harnessTitle: String
    let scope: TestScope
    let checks: [TestCheck]
    let elsewhere: [TestElsewhere]

    /// The checks of the current round, as indexes into `checks`.
    private(set) var order: [Int]
    /// Position in `order`.
    private(set) var pos = 0
    /// 1 for the main run, 2 for the retest round.
    private(set) var round = 1
    /// Results by index into `checks`.
    private(set) var results: [Int: CheckResult] = [:]
    /// Checks set aside to test at the end.
    private(set) var setAside: [Int] = []

    var current: TestCheck? { pos < order.count ? checks[order[pos]] : nil }
    var currentIndex: Int? { pos < order.count ? order[pos] : nil }
    /// The main run is done and wires were set aside: time for the retest round.
    var needsRetestRound: Bool { pos >= order.count && round == 1 && !setAside.isEmpty }
    var isFinished: Bool { pos >= order.count && !needsRetestRound }
    var canGoBack: Bool { pos > 0 }
    /// Position in this round (0-based), for "3 of 12".
    var index: Int { pos }
    var roundCount: Int { order.count }
    var setAsideChecks: [TestCheck] { setAside.map { checks[$0] } }

    func result(for i: Int) -> CheckResult? { results[i] }

    var okCount: Int { results.values.filter { $0.result == .pass || $0.result == .part || $0.result == .off }.count }
    var flagCount: Int { results.values.filter { $0.result == .flag }.count }
    var problemCount: Int { results.values.filter { $0.result == .problem }.count }
    var notCheckedCount: Int { checks.count - results.count }
    var problems: [TestCheck] { checks.indices.filter { results[$0]?.result == .problem }.map { checks[$0] } }
    var flagged: [TestCheck] { checks.indices.filter { results[$0]?.result == .flag }.map { checks[$0] } }

    /// Records the current check and moves to the next one.
    mutating func record(_ r: CheckResult) {
        guard let i = currentIndex else { return }
        results[i] = r
        setAside.removeAll { $0 == i }
        pos += 1
    }

    /// OK (no meter) or Problem, as the plain test run had them.
    mutating func record(_ r: PinTest.Result) { record(CheckResult(result: r)) }

    /// Records a result for the current check without moving on (a flag waiting for the user's choice).
    mutating func mark(_ r: CheckResult) {
        guard let i = currentIndex else { return }
        results[i] = r
    }

    /// Flags the current check and sets it aside for the retest round.
    mutating func testAtTheEnd(ohms: Double?) {
        guard let i = currentIndex else { return }
        results[i] = CheckResult(result: .flag, ohms: ohms, metered: true)
        if round == 1, !setAside.contains(i) { setAside.append(i) }
        pos += 1
    }

    /// Starts going back through the wires set aside.
    mutating func startRetestRound() {
        guard needsRetestRound else { return }
        order = setAside
        setAside = []
        pos = 0
        round = 2
    }

    /// Leaves the wires set aside flagged and ends the run.
    mutating func skipRetestRound() {
        setAside = []
    }

    /// Goes back one check and forgets its result.
    mutating func back() {
        guard canGoBack else { return }
        pos -= 1
        let i = order[pos]
        results[i] = nil
        setAside.removeAll { $0 == i }
    }

    /// Ends the run early: the checks not done stay "not checked"; set-aside wires stay flagged.
    mutating func stop() {
        pos = order.count
        setAside = []
    }

    init(harness: Harness, harnesses: [Harness], scope: TestScope) {
        harnessTitle = harness.title
        self.scope = scope

        // Pins on each wire, in plug order, pin 1 upward.
        var keys: [String] = []
        var pins: [String: [(ref: TestPinRef, color: String?)]] = [:]
        for c in harness.connectors {
            for fp in c.flatPins {
                guard let k = WirePaths.key(for: fp.pin) else { continue }
                if pins[k] == nil { keys.append(k) }
                pins[k, default: []].append((TestPinRef(plugID: c.id, plugTitle: c.title, number: fp.number), fp.pin.color))
            }
        }

        func otherHarnesses(_ k: String) -> [String] {
            var titles: [String] = []
            for h in harnesses where h.id != harness.id {
                if h.connectors.contains(where: { c in c.flatPins.contains { WirePaths.key(for: $0.pin) == k } }),
                   !titles.contains(h.title) {
                    titles.append(h.title)
                }
            }
            return titles
        }

        var all: [TestCheck] = []
        var away: [TestElsewhere] = []
        for k in keys {
            guard let list = pins[k], let first = list.first else { continue }
            let titles = otherHarnesses(k)
            if list.count == 1 {
                all.append(TestCheck(a: first.ref, b: first.ref, color: first.color, wireKey: k, offTo: titles))
            }
            for other in list.dropFirst() {
                all.append(TestCheck(a: first.ref, b: other.ref, color: first.color ?? other.color, wireKey: k))
            }
            guard !titles.isEmpty else { continue }
            if case .plug(let id) = scope {
                guard let mine = list.first(where: { $0.ref.plugID == id }) else { continue }
                away.append(TestElsewhere(pin: mine.ref, harnesses: titles))
            } else {
                away.append(TestElsewhere(pin: first.ref, harnesses: titles))
            }
        }

        switch scope {
        case .harness:
            checks = all
        case .plug(let id):
            // Checks that touch this plug, with this plug's pin first, by its pin number.
            checks = all.compactMap { c -> TestCheck? in
                if c.a.plugID == id { return c }
                if c.b.plugID == id { return TestCheck(a: c.b, b: c.a, color: c.color, wireKey: c.wireKey, offTo: c.offTo) }
                return nil
            }
            .enumerated()
            .sorted { ($0.element.a.number, $0.offset) < ($1.element.a.number, $1.offset) }
            .map(\.element)
        }
        elsewhere = away
        order = Array(checks.indices)
    }
}
