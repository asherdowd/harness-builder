//
//  Continuity.swift
//  Harness Builder
//
//  Continuity results kept with the harness:
//  - writing a finished test run onto the pins (ohms, result, date, meter),
//  - a flag drops the pin's confidence to Low; a later pass puts it back,
//  - plug and harness status ("12 of 14 pins", "Continuity tested"),
//  - a plug locks itself once every wired pin on it is done,
//  - changing a pin's wiring clears the marks on that wire, at both ends, and
//    unlocks the plugs it touched.
//

import Foundation

enum Continuity {
    // MARK: dates

    static func stamp(_ date: Date = Date()) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    /// "Dec 29, 2026", or the raw text if it isn't a date.
    static func display(_ stamp: String) -> String {
        guard let d = ISO8601DateFormatter().date(from: stamp) else { return stamp }
        return d.formatted(date: .abbreviated, time: .omitted)
    }

    // MARK: parts

    static func part(for check: TestCheck, in harness: Harness) -> WirePart? {
        guard !check.isOff else { return nil }
        return harness.parts?.first { $0.joins(check.a.key, check.b.key) }
    }

    /// Adds or replaces the part between two pins (nil removes it).
    static func setPart(_ part: WirePart?, between a: PinKey, _ b: PinKey, in harness: inout Harness) {
        var list = harness.parts ?? []
        list.removeAll { $0.joins(a, b) }
        if let part { list.append(part) }
        harness.parts = list.isEmpty ? nil : list
    }

    // MARK: status

    struct Status: Equatable {
        var done: Int
        var total: Int
        var complete: Bool { total > 0 && done == total }
        var left: Int { total - done }
    }

    /// Wired pins on the plug, and how many are done (passed, a part, or off canvas).
    static func status(of c: Connector) -> Status {
        let wired = c.flatPins.filter { WirePaths.key(for: $0.pin) != nil }
        return Status(done: wired.filter { $0.pin.test?.isDone == true }.count, total: wired.count)
    }

    static func status(of h: Harness) -> Status {
        h.connectors.map(status(of:)).reduce(Status(done: 0, total: 0)) {
            Status(done: $0.done + $1.done, total: $0.total + $1.total)
        }
    }

    /// The newest test date on the harness, when every wired pin is done.
    static func testedDate(of h: Harness) -> String? {
        guard status(of: h).complete else { return nil }
        return h.connectors.flatMap { $0.flatPins.compactMap { $0.pin.test?.date } }.max()
    }

    // MARK: saving a run

    private static func rank(_ r: PinTest.Result) -> Int {
        switch r {
        case .problem: return 3
        case .flag: return 2
        case .pass, .part, .off: return 1
        }
    }

    /// Writes a run's results onto the pins and locks plugs that are now
    /// complete. Returns the ids of plugs that locked now.
    @discardableResult
    static func apply(_ run: TestRun, to harness: inout Harness, date: String, meter: String?) -> [String] {
        // The worst result for each pin across the checks that touch it.
        var perPin: [PinKey: CheckResult] = [:]
        for (i, check) in run.checks.enumerated() {
            guard let r = run.result(for: i) else { continue }
            for k in check.isOff ? [check.a.key] : [check.a.key, check.b.key] {
                if let old = perPin[k] {
                    if rank(r.result) > rank(old.result) || (rank(r.result) == rank(old.result) && (r.ohms ?? 0) > (old.ohms ?? 0)) {
                        perPin[k] = r
                    }
                } else {
                    perPin[k] = r
                }
            }
        }
        guard !perPin.isEmpty else { return [] }

        for ci in harness.connectors.indices {
            let id = harness.connectors[ci].id
            var n = 0
            for ri in harness.connectors[ci].rows.indices {
                for pi in harness.connectors[ci].rows[ri].pins.indices {
                    n += 1
                    guard let r = perPin[PinKey(plug: id, pin: n)] else { continue }
                    var pin = harness.connectors[ci].rows[ri].pins[pi]
                    let prior = pin.test?.priorConfidence
                    var t = PinTest(result: r.result, ohms: r.ohms, date: date, meter: r.metered ? meter : nil, priorConfidence: nil)
                    switch r.result {
                    case .flag, .problem:
                        // Keep the confidence from before the first flag, so a pass can restore it.
                        t.priorConfidence = prior ?? pin.confidence ?? "High"
                        pin.confidence = "Low"
                    case .pass, .part, .off:
                        if let prior { pin.confidence = prior }
                    }
                    pin.test = t
                    harness.connectors[ci].rows[ri].pins[pi] = pin
                }
            }
        }

        var lockedNow: [String] = []
        for ci in harness.connectors.indices where harness.connectors[ci].locked == nil {
            if status(of: harness.connectors[ci]).complete {
                harness.connectors[ci].locked = date
                lockedNow.append(harness.connectors[ci].id)
            }
        }
        return lockedNow
    }

    // MARK: clearing marks when wiring changes

    private struct Sig: Equatable {
        var populated: Bool
        var color: String?
        var netId: String?
        var netType: String?
        var key: String?
        init(_ p: Pin) {
            populated = p.populated
            color = p.color
            netId = p.netId
            netType = p.netType
            key = WirePaths.key(for: p)
        }
    }

    private static func sigs(_ h: Harness) -> [PinKey: Sig] {
        var out: [PinKey: Sig] = [:]
        for c in h.connectors {
            for fp in c.flatPins { out[PinKey(plug: c.id, pin: fp.number)] = Sig(fp.pin) }
        }
        return out
    }

    /// Clears continuity marks on every wire whose pins changed between `old`
    /// and `new` (both ends), unlocks the plugs those pins are on, and drops
    /// parts whose pins are gone.
    static func invalidate(old: AppState, new: AppState) -> AppState {
        var out = new
        for hi in out.harnesses.indices {
            let h = out.harnesses[hi]
            guard let before = old.harnesses.first(where: { $0.id == h.id }) else { continue }
            if before.connectors == h.connectors { continue }
            let a = sigs(before), b = sigs(h)
            var changed: Set<PinKey> = []
            var wires: Set<String> = []
            for k in Set(a.keys).union(b.keys) where a[k] != b[k] {
                changed.insert(k)
                if let w = a[k]?.key { wires.insert(w) }
                if let w = b[k]?.key { wires.insert(w) }
            }
            guard !changed.isEmpty else { continue }

            for ci in out.harnesses[hi].connectors.indices {
                let id = out.harnesses[hi].connectors[ci].id
                var touched = false
                var n = 0
                for ri in out.harnesses[hi].connectors[ci].rows.indices {
                    for pi in out.harnesses[hi].connectors[ci].rows[ri].pins.indices {
                        n += 1
                        var pin = out.harnesses[hi].connectors[ci].rows[ri].pins[pi]
                        let k = PinKey(plug: id, pin: n)
                        let onWire = WirePaths.key(for: pin).map { wires.contains($0) } ?? false
                        let wasOnWire = a[k]?.key.map { wires.contains($0) } ?? false
                        guard changed.contains(k) || onWire || wasOnWire else { continue }
                        touched = true
                        if pin.test != nil {
                            if let prior = pin.test?.priorConfidence, pin.confidence == "Low", !changed.contains(k) {
                                pin.confidence = prior
                            }
                            pin.test = nil
                            out.harnesses[hi].connectors[ci].rows[ri].pins[pi] = pin
                        }
                    }
                }
                if touched { out.harnesses[hi].connectors[ci].locked = nil }
            }

            if let parts = out.harnesses[hi].parts {
                let kept = parts.filter { b[$0.a] != nil && b[$0.b] != nil }
                out.harnesses[hi].parts = kept.isEmpty ? nil : kept
            }
        }
        return out
    }
}

/// Number formatting for meter readings.
enum MeterFormat {
    static func ohms(_ v: Double) -> String {
        if v.isInfinite { return "open" }
        if v >= 1_000_000 { return String(format: "%.2f MΩ", v / 1_000_000) }
        if v >= 1000 { return String(format: "%.2f kΩ", v / 1000) }
        if v >= 10 { return String(format: "%.1f Ω", v) }
        return String(format: "%.2f Ω", v)
    }
}
