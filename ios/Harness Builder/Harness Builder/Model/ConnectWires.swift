//
//  ConnectWires.swift
//  Harness Builder
//
//  The logic behind the Connect wires view: which plugs to offer on the
//  right, which wires are already joined, and which ones to suggest. Two pins
//  are joined when they're on the same wire (same netId and netType, as in
//  WirePaths.key). Suggestions are highlights only: nothing is joined until
//  both pins are tapped.
//

import Foundation

enum ConnectWires {
    /// A plug offered on the right, with how many of this plug's wires already join it.
    struct Other: Identifiable, Equatable {
        var harnessID: String
        var harnessTitle: String
        var plug: Connector
        var sameHarness: Bool
        var joined: Int
        var id: String { plug.id }
    }

    enum Suggestion: Equatable {
        case sameColor
        case sameJob

        var label: String {
            switch self {
            case .sameColor: return "Same color"
            case .sameJob: return "Same job"
            }
        }
    }

    /// Every other plug: this harness's first (in plug order), then the other harnesses'.
    static func others(for plugID: String, in harnesses: [Harness]) -> [Other] {
        guard let home = harnesses.first(where: { h in h.connectors.contains { $0.id == plugID } }),
              let me = home.connectors.first(where: { $0.id == plugID }) else { return [] }
        let ordered = [home] + harnesses.filter { $0.id != home.id }
        return ordered.flatMap { h in
            h.connectors.filter { $0.id != plugID }.map { c in
                Other(harnessID: h.id, harnessTitle: h.tabLabel, plug: c,
                      sameHarness: h.id == home.id, joined: joinedPairs(me, c).count)
            }
        }
    }

    /// The plug to show first: the one with the most wires joined, else the first.
    static func firstChoice(_ others: [Other]) -> Other? {
        let best = others.max { $0.joined < $1.joined }
        if let best, best.joined > 0 { return others.first { $0.id == best.id } }
        return others.first
    }

    /// Pins on `left` and `right` that are on the same wire, as (left pin number, right pin number).
    static func joinedPairs(_ left: Connector, _ right: Connector) -> [(left: Int, right: Int)] {
        var byKey: [String: [Int]] = [:]
        for fp in right.flatPins {
            if let k = WirePaths.key(for: fp.pin) { byKey[k, default: []].append(fp.number) }
        }
        var out: [(left: Int, right: Int)] = []
        for fp in left.flatPins {
            guard let k = WirePaths.key(for: fp.pin) else { continue }
            for r in byKey[k] ?? [] { out.append((fp.number, r)) }
        }
        return out
    }

    /// Why a right pin is suggested for the picked left pin, if it is. Pins
    /// already on the same wire and empty pins get no suggestion.
    static func suggestion(for left: Pin, _ right: Pin) -> Suggestion? {
        guard left.populated, right.populated else { return nil }
        if let a = WirePaths.key(for: left), a == WirePaths.key(for: right) { return nil }
        if let a = normalColor(left.color), a == normalColor(right.color) { return .sameColor }
        if let a = normalJob(left.guess), a == normalJob(right.guess) { return .sameJob }
        return nil
    }

    private static func normalColor(_ code: String?) -> String? {
        let segs = WireColor.parse(code)
        guard !segs.isEmpty else { return nil }
        return segs.map { ($0.isLight ? "LT " : "") + $0.token }.joined(separator: "/")
    }

    private static func normalJob(_ text: String?) -> String? {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.isEmpty || t == "not labeled" ? nil : t
    }

    /// The net and type the two pins end up on: the other pin's wire wins,
    /// then this pin's own, then a new wire (the same rule as Connects to).
    static func joinedNet(this: Pin, other: Pin, newNet: () -> String) -> (net: String, type: String) {
        if let n = other.netId, !n.isEmpty { return (n, other.netType ?? "wire") }
        if let n = this.netId, !n.isEmpty { return (n, this.netType ?? "wire") }
        return (newNet(), "wire")
    }

    /// When joining moves `this` off a wire that other pins are on, how many
    /// other pins stay on the old wire. Zero means no warning is needed.
    static func pinsLeftBehind(this: PinKey, other: PinKey, in harnesses: [Harness]) -> Int {
        guard let a = pin(this, in: harnesses), let b = pin(other, in: harnesses),
              let own = WirePaths.key(for: a), let theirs = WirePaths.key(for: b), own != theirs else { return 0 }
        return pinsOnWire(own, in: harnesses).filter { $0 != this }.count
    }

    /// Every pin on a wire (by WirePaths key), on every harness.
    static func pinsOnWire(_ key: String, in harnesses: [Harness]) -> [PinKey] {
        harnesses.flatMap { h in
            h.connectors.flatMap { c in
                c.flatPins.filter { WirePaths.key(for: $0.pin) == key }.map { PinKey(plug: c.id, pin: $0.number) }
            }
        }
    }

    static func pin(_ key: PinKey, in harnesses: [Harness]) -> Pin? {
        for h in harnesses {
            if let c = h.connectors.first(where: { $0.id == key.plug }) {
                return c.flatPins.first { $0.number == key.pin }?.pin
            }
        }
        return nil
    }
}
