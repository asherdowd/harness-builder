//
//  TestRun.swift
//  Harness Builder
//
//  A continuity test run: the list of checks for one plug or a whole
//  harness, and where the user is in it. Each linked wire ("same wire": same
//  net and net type, as WirePaths draws it) is checked once, from its first
//  pin in plug order to each of its other pins on this harness. Pins with no
//  other end are left out. Wires that continue on another harness can't be
//  checked on this drawing; they are listed for the summary instead.
//
//  Nothing here is saved. OK and Problem both go through `record`, so a
//  meter can drive the same step later (#12).
//

import Foundation

struct TestPinRef: Hashable {
    var plugID: String
    var plugTitle: String
    var number: Int
}

struct TestCheck: Identifiable, Hashable {
    var id: String { "\(a.plugID)#\(a.number)>\(b.plugID)#\(b.number)" }
    /// Where the first probe goes, and where the second goes.
    var a: TestPinRef
    var b: TestPinRef
    var color: String?
    /// The wire's key (WirePaths.key).
    var wireKey: String
}

/// A wire that continues on another harness, so it can't be checked here.
struct TestElsewhere: Hashable {
    var pin: TestPinRef
    var harnesses: [String]
}

enum TestScope: Equatable {
    case harness
    case plug(String)
}

enum TestResult: Equatable {
    case ok, problem
}

struct TestRun {
    let harnessTitle: String
    let scope: TestScope
    let checks: [TestCheck]
    let elsewhere: [TestElsewhere]
    private(set) var index = 0
    private(set) var results: [TestResult] = []

    var current: TestCheck? { index < checks.count ? checks[index] : nil }
    var isFinished: Bool { index >= checks.count }
    var canGoBack: Bool { index > 0 }

    var okCount: Int { results.filter { $0 == .ok }.count }
    var problemCount: Int { results.filter { $0 == .problem }.count }
    var notCheckedCount: Int { checks.count - results.count }
    var problems: [TestCheck] { zip(checks, results).filter { $0.1 == .problem }.map(\.0) }

    /// Records the current check and moves to the next one.
    mutating func record(_ result: TestResult) {
        guard !isFinished else { return }
        results.append(result)
        index += 1
    }

    /// Goes back one check and forgets its result.
    mutating func back() {
        guard canGoBack else { return }
        index -= 1
        results.removeLast()
    }

    /// Ends the run early: the checks not done stay "not checked".
    mutating func stop() {
        index = checks.count
    }

    init(harness: Harness, harnesses: [Harness], scope: TestScope) {
        harnessTitle = harness.title
        self.scope = scope

        // Pins on each wire, in plug order, pin 1 upward.
        var order: [String] = []
        var pins: [String: [(ref: TestPinRef, color: String?)]] = [:]
        for c in harness.connectors {
            for fp in c.flatPins {
                guard let k = WirePaths.key(for: fp.pin) else { continue }
                if pins[k] == nil { order.append(k) }
                pins[k, default: []].append((TestPinRef(plugID: c.id, plugTitle: c.title, number: fp.number), fp.pin.color))
            }
        }

        var all: [TestCheck] = []
        for k in order {
            guard let list = pins[k], let first = list.first else { continue }
            for other in list.dropFirst() {
                all.append(TestCheck(a: first.ref, b: other.ref, color: first.color ?? other.color, wireKey: k))
            }
        }

        var away: [TestElsewhere] = []
        for k in order {
            guard let list = pins[k] else { continue }
            var titles: [String] = []
            for h in harnesses where h.id != harness.id {
                if h.connectors.contains(where: { c in c.flatPins.contains { WirePaths.key(for: $0.pin) == k } }),
                   !titles.contains(h.title) {
                    titles.append(h.title)
                }
            }
            guard !titles.isEmpty else { continue }
            if case .plug(let id) = scope {
                guard let mine = list.first(where: { $0.ref.plugID == id }) else { continue }
                away.append(TestElsewhere(pin: mine.ref, harnesses: titles))
            } else if let first = list.first {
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
                if c.b.plugID == id { return TestCheck(a: c.b, b: c.a, color: c.color, wireKey: c.wireKey) }
                return nil
            }
            .enumerated()
            .sorted { ($0.element.a.number, $0.offset) < ($1.element.a.number, $1.offset) }
            .map(\.element)
        }
        elsewhere = away
    }
}
