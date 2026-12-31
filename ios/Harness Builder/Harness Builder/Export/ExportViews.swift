//
//  ExportViews.swift
//  Harness Builder
//
//  The pages that get exported: a static drawing of the harness, the wire
//  table, and the PDF pages / PNG sheet built from them.
//

import SwiftUI

// MARK: - the drawing

/// What an export needs to draw linked wires: the harness and all harnesses.
struct WireContext {
    var harness: Harness
    var all: [Harness]
}

/// The whole harness, drawn full size with no pan or zoom.
struct ExportDrawing: View {
    let connectors: [Connector]
    /// When set, linked wires are drawn in their colors (the harness and all harnesses, for stubs).
    var wires: WireContext? = nil

    static func size(for connectors: [Connector]) -> CGSize {
        let l = HarnessLayout(connectors: connectors)
        return CGSize(width: l.worldWidth, height: l.worldHeight)
    }

    var body: some View {
        let layout = HarnessLayout(connectors: connectors)
        ZStack(alignment: .topLeading) {
            TrunkLayer(layout: layout)
            LeadsLayer(layout: layout)
            ForEach(layout.items) { item in
                PlugItemView(item: item, shiftX: layout.shiftX, selected: false, linked: false,
                             showRoles: true, canUp: false, canDown: false, counterScale: 1,
                             onMove: { _ in }, onTap: {}, pinsOnTop: wires != nil)
            }
            // As on the canvas: wires over the plug bodies, pins on top.
            if let wires {
                WirePathLayer(routes: WirePaths.routes(layout: layout, harness: wires.harness, harnesses: wires.all),
                              focus: nil, size: CGSize(width: layout.worldWidth, height: layout.worldHeight))
                ForEach(layout.items) { item in
                    PlugArt(model: item.art, showRoles: true, pinsOnly: true)
                        .position(x: layout.shiftX + item.x, y: item.y)
                }
            }
        }
        .frame(width: layout.worldWidth, height: layout.worldHeight, alignment: .topLeading)
    }
}

/// The drawing scaled by k, taking exactly the scaled size.
struct ScaledExportDrawing: View {
    let connectors: [Connector]
    let k: CGFloat
    var wires: WireContext? = nil

    var body: some View {
        let size = ExportDrawing.size(for: connectors)
        ExportDrawing(connectors: connectors, wires: wires)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: size.width * k, height: size.height * k, alignment: .topLeading)
    }
}

// MARK: - the wire table

private enum Col {
    static let pin: CGFloat = 26
    static let swatch: CGFloat = 26
    static let color: CGFloat = 100
    static let gauge: CGFloat = 40
    static let type: CGFloat = 56
    static let sure: CGFloat = 66
    static let test: CGFloat = 78
}

/// "12 plugs · Continuity tested Dec 29, 2026" or "· Continuity: 10 of 14 pins".
func exportSubtitle(_ harness: Harness) -> String {
    var text = "\(harness.connectors.count) plugs"
    let st = Continuity.status(of: harness)
    if let d = Continuity.testedDate(of: harness) {
        text += " · Continuity tested \(Continuity.display(d)) (results in the continuity table)"
    } else if st.done > 0 {
        text += " · Continuity: \(st.done) of \(st.total) pins (results in the continuity table)"
    }
    return text
}

/// The wire table's continuity column: "✓ 0.30 Ω", "Flag 3.9 Ω", "Off canvas".
func exportTestLabel(_ t: PinTest?) -> String {
    guard let t else { return "" }
    let o = t.ohms.map { MeterFormat.ohms($0) }
    switch t.result {
    case .pass: return "✓ " + (o ?? "OK")
    case .flag: return "Flag " + (o ?? "open")
    case .problem: return "Problem"
    case .part: return "Part"
    case .off: return "Off canvas"
    }
}

private func sureLabel(_ c: String?) -> String {
    switch c {
    case "High": return "Sure"
    case "Med-High": return "Pretty sure"
    case "Med": return "Probably"
    case "Low-Med": return "Unsure"
    case "Low": return "Just a guess"
    default: return ""
    }
}

private func typeLabel(_ role: String?) -> String {
    switch role {
    case "power": return "Hot"
    case "signal": return "Signal"
    case "ground": return "Ground"
    default: return ""
    }
}

/// One plug's title and column captions.
struct ExportPlugHeader: View {
    let connector: Connector

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(connector.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Palette.idText)
                Spacer()
                Text(pinCountText(connector.pinCount))
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.nameText)
            }
            HStack(spacing: 8) {
                Text("Pin").frame(width: Col.pin, alignment: .trailing)
                Text("").frame(width: Col.swatch)
                Text("Color").frame(width: Col.color, alignment: .leading)
                Text("Function").frame(maxWidth: .infinity, alignment: .leading)
                Text("AWG").frame(width: Col.gauge, alignment: .leading)
                Text("Type").frame(width: Col.type, alignment: .leading)
                Text("Sure?").frame(width: Col.sure, alignment: .leading)
                Text("Continuity").frame(width: Col.test, alignment: .leading)
            }
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(Palette.nameText)
        }
        .frame(height: HarnessExporter.headH, alignment: .bottom)
    }
}

/// One wire.
struct ExportWireRow: View {
    let fp: FlatPin

    var body: some View {
        let p = fp.pin
        HStack(spacing: 8) {
            Text("\(fp.number)")
                .foregroundStyle(Palette.idText)
                .frame(width: Col.pin, alignment: .trailing)
            if p.populated {
                ColorSwatch(code: p.color, width: Col.swatch, height: 12)
                Text(WireColor.label(p.color)).frame(width: Col.color, alignment: .leading)
                Text(p.guess ?? "").frame(maxWidth: .infinity, alignment: .leading)
                Text(p.gauge.map { "\($0)" } ?? "").frame(width: Col.gauge, alignment: .leading)
                Text(typeLabel(p.role)).frame(width: Col.type, alignment: .leading)
                Text(sureLabel(p.confidence)).frame(width: Col.sure, alignment: .leading)
                Text(exportTestLabel(p.test))
                    .foregroundStyle(p.test.map { $0.isDone ? Palette.okGreen : Palette.warnStrong } ?? Palette.chipText)
                    .frame(width: Col.test, alignment: .leading)
            } else {
                Color.clear.frame(width: Col.swatch, height: 1)
                Text("Empty")
                    .foregroundStyle(Palette.nameText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(Palette.chipText)
        .lineLimit(1)
        .frame(height: HarnessExporter.rowH)
    }
}

// MARK: - PDF pages

/// Page 1 of a harness: its name and the whole drawing, scaled to fit.
struct ExportCoverPage: View {
    let harness: Harness
    var wires: WireContext? = nil

    var body: some View {
        let m = HarnessExporter.margin
        let size = ExportDrawing.size(for: harness.connectors)
        let availW = HarnessExporter.pageW - m * 2
        let availH = HarnessExporter.pageH - m * 2 - 56
        let k = min(availW / size.width, availH / size.height, 1.5)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(harness.title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text(exportSubtitle(harness))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.nameText)
            }
            .frame(height: 44, alignment: .topLeading)
            ScaledExportDrawing(connectors: harness.connectors, k: k, wires: wires)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .padding(m)
        .frame(width: HarnessExporter.pageW, height: HarnessExporter.pageH, alignment: .topLeading)
        .exportBackground()
    }
}

enum ExportTableItem {
    case header(Connector)
    case row(FlatPin)
}

/// One page of the wire table.
struct ExportTablePage: View {
    let title: String
    let items: [ExportTableItem]
    let page: Int
    let pages: Int

    var body: some View {
        let m = HarnessExporter.margin
        VStack(alignment: .leading, spacing: 0) {
            Text("\(title): wires (page \(page) of \(pages))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.nameText)
                .frame(height: HarnessExporter.pageTitleH, alignment: .topLeading)
            ForEach(Array(items.enumerated()), id: \.offset) { item in
                switch item.element {
                case .header(let c): ExportPlugHeader(connector: c)
                case .row(let fp): ExportWireRow(fp: fp)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(m)
        .frame(width: HarnessExporter.pageW, height: HarnessExporter.pageH, alignment: .topLeading)
        .exportBackground()
    }
}

/// One page of the continuity table: every tested pin, its ohms, result and date.
struct ExportContinuityPage: View {
    let title: String
    let rows: [ContinuityExportRow]
    let page: Int
    let pages: Int

    var body: some View {
        let m = HarnessExporter.margin
        VStack(alignment: .leading, spacing: 0) {
            Text("\(title): continuity test (page \(page) of \(pages))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.nameText)
                .frame(height: HarnessExporter.pageTitleH, alignment: .topLeading)
            ContinuityExportHeader()
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in ContinuityExportLine(row: r) }
            Spacer(minLength: 0)
        }
        .padding(m)
        .frame(width: HarnessExporter.pageW, height: HarnessExporter.pageH, alignment: .topLeading)
        .exportBackground()
    }
}

struct ContinuityExportRow: Equatable {
    var plug: String
    var pin: Int
    var color: String?
    var test: PinTest
    var part: String?

    static func rows(_ h: Harness) -> [ContinuityExportRow] {
        h.connectors.flatMap { c in
            c.flatPins.compactMap { fp -> ContinuityExportRow? in
                guard let t = fp.pin.test else { return nil }
                let k = PinKey(plug: c.id, pin: fp.number)
                let part = h.parts?.first { $0.a == k || $0.b == k }?.summary
                return ContinuityExportRow(plug: c.title, pin: fp.number, color: fp.pin.color, test: t, part: part)
            }
        }
    }

    var result: String {
        switch test.result {
        case .pass: return "Passed"
        case .flag: return test.ohms == nil ? "Flagged, no continuity" : "Flagged"
        case .problem: return "Problem"
        case .part: return "Part, not testable"
        case .off: return "Off canvas, accepted"
        }
    }
}

private struct ContinuityExportHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Plug").frame(width: 120, alignment: .leading)
            Text("Pin").frame(width: 26, alignment: .trailing)
            Text("Color").frame(width: 90, alignment: .leading)
            Text("Ohms").frame(width: 60, alignment: .trailing)
            Text("Result").frame(width: 110, alignment: .leading)
            Text("Part").frame(maxWidth: .infinity, alignment: .leading)
            Text("Tested").frame(width: 80, alignment: .leading)
        }
        .font(.system(size: 8, weight: .semibold))
        .foregroundStyle(Palette.nameText)
        .frame(height: HarnessExporter.rowH)
    }
}

private struct ContinuityExportLine: View {
    let row: ContinuityExportRow
    var body: some View {
        HStack(spacing: 8) {
            Text(row.plug).frame(width: 120, alignment: .leading)
            Text("\(row.pin)").foregroundStyle(Palette.idText).frame(width: 26, alignment: .trailing)
            Text(WireColor.label(row.color)).frame(width: 90, alignment: .leading)
            Text(row.test.ohms.map { MeterFormat.ohms($0) } ?? "—").frame(width: 60, alignment: .trailing)
            Text(row.result)
                .foregroundStyle(row.test.isDone ? Palette.okGreen : Palette.warnStrong)
                .frame(width: 110, alignment: .leading)
            Text(row.part ?? "").frame(maxWidth: .infinity, alignment: .leading)
            Text(Continuity.display(row.test.date)).frame(width: 80, alignment: .leading)
        }
        .font(.system(size: 10))
        .foregroundStyle(Palette.chipText)
        .lineLimit(1)
        .frame(height: HarnessExporter.rowH)
    }
}

// MARK: - PNG sheet

/// One tall image: name, drawing, and (optionally) all the wires.
struct ExportImageSheet: View {
    let harness: Harness
    let includeTable: Bool
    var wires: WireContext? = nil

    static let width: CGFloat = 720
    static let pad: CGFloat = 24
    static let titleH: CGFloat = 44

    static func drawingScale(_ connectors: [Connector]) -> CGFloat {
        let size = ExportDrawing.size(for: connectors)
        return min(1.2, (width - pad * 2) / size.width)
    }

    /// Height of the whole sheet, in points (rows have fixed heights).
    static func height(_ harness: Harness, includeTable: Bool) -> CGFloat {
        let size = ExportDrawing.size(for: harness.connectors)
        var h = pad * 2 + titleH + 14 + size.height * drawingScale(harness.connectors)
        if includeTable {
            for c in harness.connectors {
                h += 14 + HarnessExporter.headH + HarnessExporter.rowH * CGFloat(c.flatPins.count)
            }
        }
        return h
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(harness.title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text(exportSubtitle(harness))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.nameText)
            }
            .frame(height: Self.titleH, alignment: .topLeading)

            ScaledExportDrawing(connectors: harness.connectors, k: Self.drawingScale(harness.connectors), wires: wires)

            if includeTable {
                ForEach(harness.connectors) { c in
                    VStack(alignment: .leading, spacing: 0) {
                        ExportPlugHeader(connector: c)
                        ForEach(c.flatPins, id: \.number) { fp in
                            ExportWireRow(fp: fp)
                        }
                    }
                }
            }
        }
        .padding(Self.pad)
        .frame(width: Self.width, alignment: .topLeading)
        .exportBackground()
    }
}
