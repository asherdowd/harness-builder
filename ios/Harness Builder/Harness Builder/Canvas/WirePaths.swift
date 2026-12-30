//
//  WirePaths.swift
//  Harness Builder
//
//  Works out where linked wires run on one harness drawing, so they can be
//  drawn in their real colors: from each pin, down just under its plug, across
//  to the wire's own lane inside the trunk, and along the trunk to the other
//  pins on the same wire. A wire that continues on another harness runs to the
//  bottom of the trunk and ends in a stub labeled with that harness.
//
//  Only "same wire" links are drawn (same net and same net type, the rule
//  WireTrace uses for "Same wire continues at"). Used by the canvas, the PDF
//  and PNG drawing, and the SVG export.
//

import SwiftUI

/// What the canvas draws.
enum WirePathMode: String, CaseIterable {
    case off, selected, all

    static let storageKey = "wirePathMode"

    var label: String {
        switch self {
        case .off: return "Off"
        case .selected: return "Selected wire"
        case .all: return "All linked wires"
        }
    }
}

struct WireRoute: Identifiable, Equatable {
    /// The wire's key (net and net type).
    var id: String
    var color: String?
    /// Polylines in world coordinates: one leg per pin, and the trunk lane.
    var lines: [[CGPoint]]
    /// Titles of other harnesses the wire continues on (empty when none).
    var elsewhere: [String]
    /// Where the stub ends, when the wire continues elsewhere.
    var stubEnd: CGPoint?
    /// Pins on this harness.
    var pinCount: Int

    var stubLabel: String? {
        elsewhere.isEmpty ? nil : "→ " + elsewhere.joined(separator: ", ")
    }
}

enum WirePaths {
    /// The key that groups pins on one wire, or nil for a pin on no wire.
    static func key(for pin: Pin) -> String? {
        guard pin.populated, let net = pin.netId, !net.isEmpty,
              let type = pin.netType, !type.isEmpty else { return nil }
        return net + "|" + type
    }

    /// Routes for the linked wires on `harness`. With `only`, just that wire.
    static func routes(layout: HarnessLayout, harness: Harness, harnesses: [Harness], only: String? = nil) -> [WireRoute] {
        struct End { var point: CGPoint; var below: CGFloat }
        var ends: [String: [End]] = [:]
        var colors: [String: String] = [:]

        for item in layout.items {
            for dot in item.art.pins {
                guard let k = key(for: dot.pin) else { continue }
                if let only, k != only { continue }
                let p = CGPoint(x: layout.shiftX + item.x + dot.x, y: item.y + dot.y)
                ends[k, default: []].append(End(point: p, below: item.y + item.height / 2))
                if colors[k] == nil, let c = dot.pin.color, !c.isEmpty { colors[k] = c }
            }
        }

        // Other harnesses each wire reaches.
        var elsewhere: [String: [String]] = [:]
        for h in harnesses where h.id != harness.id {
            for c in h.connectors {
                for fp in c.flatPins {
                    guard let k = key(for: fp.pin), ends[k] != nil else { continue }
                    if !(elsewhere[k] ?? []).contains(h.title) { elsewhere[k, default: []].append(h.title) }
                }
            }
        }

        // A wire is drawn when it links two pins here, or one pin here to another harness.
        let keys = ends.keys
            .filter { (ends[$0]?.count ?? 0) >= 2 || !(elsewhere[$0] ?? []).isEmpty }
            .sorted { (ends[$0]?.map(\.point.y).min() ?? 0, $0) < (ends[$1]?.map(\.point.y).min() ?? 0, $1) }

        let n = keys.count
        let half: CGFloat = 11      // inside the trunk's 28-point width
        let trunkBottom = layout.lastY - 8
        var out: [WireRoute] = []

        for (i, k) in keys.enumerated() {
            let laneX = layout.shiftX + (n <= 1 ? 0 : -half + 2 * half * CGFloat(i) / CGFloat(n - 1))
            let drop = 3 + CGFloat(i % 4) * 1.5
            var lines: [[CGPoint]] = []
            var ys: [CGFloat] = []
            for e in ends[k] ?? [] {
                let y = e.below + drop
                lines.append([e.point, CGPoint(x: e.point.x, y: y), CGPoint(x: laneX, y: y)])
                ys.append(y)
            }
            let others = elsewhere[k] ?? []
            var top = ys.min() ?? 0
            var bottom = ys.max() ?? 0
            var stub: CGPoint?
            if !others.isEmpty {
                bottom = max(bottom, trunkBottom)
                stub = CGPoint(x: laneX, y: trunkBottom)
            }
            if ys.count == 1, others.isEmpty { top = bottom }
            if bottom > top { lines.append([CGPoint(x: laneX, y: top), CGPoint(x: laneX, y: bottom)]) }
            out.append(WireRoute(id: k, color: colors[k], lines: lines, elsewhere: others,
                                 stubEnd: stub, pinCount: ends[k]?.count ?? 0))
        }
        return out
    }
}

extension WirePaths {
    /// "→ A, B" for every other harness the routes continue on, or nil.
    static func combinedStubLabel(_ routes: [WireRoute]) -> String? {
        var names: [String] = []
        for r in routes { for t in r.elsewhere where !names.contains(t) { names.append(t) } }
        return names.isEmpty ? nil : "→ " + names.joined(separator: ", ")
    }
}

// MARK: - drawing

/// Draws wire routes over the trunk and under the plugs.
struct WirePathLayer: View {
    let routes: [WireRoute]
    /// The picked wire: drawn thicker, and the others faded.
    let focus: String?
    let size: CGSize

    var body: some View {
        let outline = Palette.bodyStroke
        let fallback = Palette.linkOutline
        let labelColor = Palette.nameText
        Canvas { ctx, _ in
            for r in routes where r.id != focus { draw(r, in: &ctx, picked: false, dim: focus != nil, outline: outline, fallback: fallback, labelColor: labelColor) }
            for r in routes where r.id == focus { draw(r, in: &ctx, picked: true, dim: false, outline: outline, fallback: fallback, labelColor: labelColor) }
            // With no wire picked, one label under the trunk names every harness the wires continue on.
            if focus == nil, let label = WirePaths.combinedStubLabel(routes),
               let end = routes.compactMap(\.stubEnd).max(by: { $0.y < $1.y }) {
                ctx.draw(Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(labelColor),
                         at: CGPoint(x: end.x, y: end.y + 12), anchor: .top)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func draw(_ r: WireRoute, in ctx: inout GraphicsContext, picked: Bool, dim: Bool,
                      outline: Color, fallback: Color, labelColor: Color) {
        let segs = WireColor.parse(r.color)
        let main = segs.first.flatMap { $0.hex }.map { Color(hex: $0) } ?? fallback
        let stripe = segs.count > 1 ? segs[1].hex.map { Color(hex: $0) } : nil
        let width: CGFloat = picked ? 2.6 : 1.6
        var path = Path()
        for line in r.lines {
            guard let first = line.first else { continue }
            path.move(to: first)
            for p in line.dropFirst() { path.addLine(to: p) }
        }
        var c = ctx
        c.opacity = dim ? 0.15 : 1
        let join = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        if segs.first?.outline == true {
            c.stroke(path, with: .color(outline), style: StrokeStyle(lineWidth: width + 1.6, lineCap: .round, lineJoin: .round))
        }
        c.stroke(path, with: .color(main), style: join)
        if let stripe {
            c.stroke(path, with: .color(stripe), style: StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round, dash: picked ? [3, 7] : [2, 5]))
        }
        if let end = r.stubEnd {
            let arrow = Path { p in
                p.move(to: CGPoint(x: end.x - 3.5, y: end.y - 4))
                p.addLine(to: CGPoint(x: end.x, y: end.y + 1))
                p.addLine(to: CGPoint(x: end.x + 3.5, y: end.y - 4))
            }
            c.stroke(arrow, with: .color(main), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            if picked, let label = r.stubLabel {
                c.draw(Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(labelColor),
                       at: CGPoint(x: end.x, y: end.y + 12), anchor: .top)
            }
        }
    }
}

// MARK: - test run

extension WirePaths {
    /// Where a pin sits on the drawing (world coordinates), or nil when it isn't drawn.
    static func pinPoint(layout: HarnessLayout, plugID: String, number: Int) -> CGPoint? {
        guard let item = layout.items.first(where: { $0.id == plugID }) else { return nil }
        let flat = item.connector.flatPins
        guard number >= 1, number <= flat.count else { return nil }
        let target = flat[number - 1].pin
        // Pins that are exactly alike are matched in order.
        let nth = flat[..<(number - 1)].filter { $0.pin == target }.count
        let dots = item.art.pins.filter { $0.pin == target }
        guard nth < dots.count else { return nil }
        let dot = dots[nth]
        return CGPoint(x: layout.shiftX + item.x + dot.x, y: item.y + dot.y)
    }

    /// The route for one test check: a leg from each of its two pins and the trunk between them.
    static func checkRoute(layout: HarnessLayout, check: TestCheck) -> WireRoute? {
        if let away = check.offTo {
            // One leg to the trunk, then down and off the drawing.
            guard let p = pinPoint(layout: layout, plugID: check.a.plugID, number: check.a.number),
                  let item = layout.items.first(where: { $0.id == check.a.plugID }) else { return nil }
            let y = item.y + item.height / 2 + 4
            let laneX = layout.shiftX
            let end = CGPoint(x: laneX, y: y + 70)
            return WireRoute(id: check.wireKey, color: check.color,
                             lines: [[p, CGPoint(x: p.x, y: y), CGPoint(x: laneX, y: y)], [CGPoint(x: laneX, y: y), end]],
                             elsewhere: away.isEmpty ? ["off canvas"] : away, stubEnd: end, pinCount: 1)
        }
        var lines: [[CGPoint]] = []
        var ys: [CGFloat] = []
        let laneX = layout.shiftX
        for ref in [check.a, check.b] {
            guard let p = pinPoint(layout: layout, plugID: ref.plugID, number: ref.number),
                  let item = layout.items.first(where: { $0.id == ref.plugID }) else { return nil }
            let y = item.y + item.height / 2 + 4
            lines.append([p, CGPoint(x: p.x, y: y), CGPoint(x: laneX, y: y)])
            ys.append(y)
        }
        if let top = ys.min(), let bottom = ys.max(), bottom > top {
            lines.append([CGPoint(x: laneX, y: top), CGPoint(x: laneX, y: bottom)])
        }
        return WireRoute(id: check.wireKey, color: check.color, lines: lines, elsewhere: [], stubEnd: nil, pinCount: 2)
    }
}

extension WireRoute {
    /// The smallest rectangle holding every point of the route.
    var bounds: CGRect {
        let pts = lines.flatMap { $0 }
        guard let first = pts.first else { return .zero }
        var r = CGRect(origin: first, size: .zero)
        for p in pts.dropFirst() { r = r.union(CGRect(origin: p, size: .zero)) }
        return r
    }
}
