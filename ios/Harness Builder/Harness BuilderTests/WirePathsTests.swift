//
//  WirePathsTests.swift
//  Harness BuilderTests
//
//  Wire paths (#29): which wires are drawn, where they run, stubs for wires
//  that continue on another harness, and the export option. Also the
//  "same wire" rule behind the plug sheet's link icon (#28).
//

import Foundation
import Testing
@testable import Harness_Builder

@MainActor
struct WirePathsTests {
    /// H1: A pin 1 and B pin 2 on wire W1 (green); A pin 2 on W2, which continues on H2; B pin 1 on no wire.
    private func harnesses() -> [Harness] {
        let a = Fixture.connector("A", name: "Alpha", pins: [
            Fixture.pin(1, color: "GRN", netId: "W1", netType: "wire"),
            Fixture.pin(2, color: "RED/WHT", netId: "W2", netType: "wire"),
        ])
        let b = Fixture.connector("B", name: "Bravo", pins: [
            Fixture.pin(1, color: "BLK"),
            Fixture.pin(2, color: "GRN", netId: "W1", netType: "wire"),
        ])
        let c = Fixture.connector("C", name: "Charlie", pins: [Fixture.pin(1, color: "RED/WHT", netId: "W2", netType: "wire")])
        return [Fixture.harness("H1", title: "Engine", plugs: [a, b]), Fixture.harness("H2", title: "Firewall", plugs: [c])]
    }

    private func routes(only: String? = nil) -> [WireRoute] {
        let hs = harnesses()
        return WirePaths.routes(layout: HarnessLayout(connectors: hs[0].connectors), harness: hs[0], harnesses: hs, only: only)
    }

    @Test func keyNeedsANetAndAType() {
        #expect(WirePaths.key(for: Fixture.pin(1, netId: "W1", netType: "wire")) == "W1|wire")
        #expect(WirePaths.key(for: Fixture.pin(1, netId: "W1", netType: nil)) == nil)
        #expect(WirePaths.key(for: Fixture.pin(1, netId: nil, netType: "wire")) == nil)
        #expect(WirePaths.key(for: Fixture.pin(1, netId: "W1", netType: "wire", populated: false)) == nil)
    }

    @Test func linkedWiresGetRoutesInTheirColors() {
        let r = routes()
        #expect(r.map(\.id).sorted() == ["W1|wire", "W2|wire"])
        let w1 = r.first { $0.id == "W1|wire" }
        #expect(w1?.color == "GRN")
        #expect(w1?.pinCount == 2)
        #expect(w1?.elsewhere.isEmpty == true)
        #expect(w1?.stubEnd == nil)
        // One leg per pin, plus the lane along the trunk.
        #expect(w1?.lines.count == 3)
    }

    @Test func aWireThatContinuesElsewhereEndsInALabeledStub() {
        let w2 = routes().first { $0.id == "W2|wire" }
        #expect(w2?.pinCount == 1)
        #expect(w2?.elsewhere == ["Firewall"])
        #expect(w2?.stubLabel == "→ Firewall")
        #expect(w2?.stubEnd != nil)
        #expect(WirePaths.combinedStubLabel(routes()) == "→ Firewall")
    }

    @Test func lanesStayInsideTheTrunk() {
        let hs = harnesses()
        let layout = HarnessLayout(connectors: hs[0].connectors)
        for r in routes() {
            let lane = r.lines.last!
            for p in lane { #expect(abs(p.x - layout.shiftX) <= 12) }
        }
        let xs = Set(routes().map { $0.lines.last!.first!.x })
        #expect(xs.count == 2)   // each wire has its own lane
    }

    @Test func legsStartAtThePins() {
        let hs = harnesses()
        let layout = HarnessLayout(connectors: hs[0].connectors)
        let a = layout.items[0]
        let pin1 = CGPoint(x: layout.shiftX + a.x + a.art.pins[0].x, y: a.y + a.art.pins[0].y)
        let w1 = routes().first { $0.id == "W1|wire" }!
        #expect(w1.lines.contains { $0.first == pin1 })
    }

    @Test func onlyDrawsTheChosenWire() {
        #expect(routes(only: "W1|wire").map(\.id) == ["W1|wire"])
        #expect(routes(only: "nope").isEmpty)
    }

    @Test func aPinAloneOnItsWireIsNotDrawn() {
        let lone = Fixture.connector("L", pins: [Fixture.pin(1, netId: "W9", netType: "wire")])
        let h = Fixture.harness("H1", plugs: [lone])
        #expect(WirePaths.routes(layout: HarnessLayout(connectors: [lone]), harness: h, harnesses: [h]).isEmpty)
    }

    @Test func modesHaveLabelsAndAStorageKey() {
        #expect(WirePathMode.allCases == [.off, .selected, .all])
        #expect(WirePathMode(rawValue: "all") == .all)
        #expect(!WirePathMode.storageKey.isEmpty)
    }

    // MARK: exports

    @Test func svgDrawsWiresOnlyWhenAsked() {
        let hs = harnesses()
        let green = "#3c9548"
        let without = HarnessSVG.svg(for: hs[0])
        let with = HarnessSVG.svg(for: hs[0], wires: WireContext(harness: hs[0], all: hs))
        #expect(!without.contains("stroke=\"\(green)\""))
        #expect(with.contains("stroke=\"\(green)\""))
        #expect(with.contains("→ Firewall"))
    }

    @Test func pdfAndPngExportWithWirePaths() throws {
        let hs = harnesses()
        let pdf = try HarnessExporter.export([hs[0]], includeTable: false, format: .pdf, allHarnesses: hs, wirePaths: true)
        let png = try HarnessExporter.export([hs[0]], includeTable: false, format: .png, allHarnesses: hs, wirePaths: true)
        #expect(pdf.count == 1 && png.count == 1)
        for url in pdf + png {
            let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            #expect(size > 0)
        }
    }

    // MARK: #28 link icon rule

    @Test func sameWireLinksAreTheOnesTheIconShows() {
        let hs = harnesses()
        let a = hs[0].connectors[0]
        let b = hs[0].connectors[1]
        let aPin1 = a.flatPins[0], bPin1 = b.flatPins[0]
        #expect(WireTrace.links(for: aPin1, in: a, harnesses: hs).contains { $0.precise && $0.same })
        #expect(!WireTrace.links(for: bPin1, in: b, harnesses: hs).contains { $0.precise && $0.same })
        // A pin on the same net but a different net type is "same job", not "same wire".
        let job = Fixture.connector("J", pins: [Fixture.pin(1, netId: "W1", netType: "signal")])
        let hs2 = [Fixture.harness("H1", plugs: [a, job])]
        let links = WireTrace.links(for: job.flatPins[0], in: job, harnesses: hs2)
        #expect(!links.isEmpty)
        #expect(!links.contains { $0.same })
    }
}
