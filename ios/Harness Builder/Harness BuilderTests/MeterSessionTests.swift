//
//  MeterSessionTests.swift
//  Harness BuilderTests
//
//  One wire's meter test with a fake meter and a fake clock: hold, swap to
//  resistance, skip the first reading, median, leads, pass or flag, lift.
//

import Foundation
import Testing
@testable import Harness_Builder

@MainActor
struct MeterSessionTests {
    /// Feeds readings every 25 ms for `seconds`.
    private func run(_ meter: FakeMeter, _ clock: inout Date, _ seconds: Double) {
        let steps = Int((seconds / 0.025).rounded())
        for _ in 0..<steps {
            clock = clock.addingTimeInterval(0.025)
            meter.emit(at: clock)
        }
    }

    private func make(hold: Double = 0.5, limit: Double = 1) -> (MeterSession, FakeMeter) {
        let meter = FakeMeter()
        let s = MeterSession(device: meter, holdTime: hold, limit: limit, log: MeterLog())
        s.connect()
        return (s, meter)
    }

    @Test func aGoodWirePassesAfterTheHoldAndMovesOnWhenLifted() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.leads = 0.2
        s.begin(part: nil)
        #expect(meter.mode == .continuity)
        #expect(s.phase == .waiting)
        meter.ohms = 0.5
        meter.touching = true
        run(meter, &t, 0.25)
        guard case .holding(let f) = s.phase else { Issue.record("not holding: \(s.phase)"); return }
        #expect(f > 0.3 && f < 0.6)
        run(meter, &t, 0.3)
        #expect(s.phase == .reading)
        #expect(meter.mode == .resistance)
        run(meter, &t, 0.2)
        let ohms = s.lastOhms ?? -1
        #expect(abs(ohms - 0.3) < 0.0001)
        #expect(s.phase == .passed(ohms))
        #expect(meter.mode == .continuity)
        meter.touching = false
        run(meter, &t, 0.2)
        #expect(s.phase == .done)
    }

    @Test func letGoingDuringTheHoldStartsOver() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.begin(part: nil)
        meter.touching = true
        run(meter, &t, 0.3)
        meter.touching = false
        run(meter, &t, 0.05)
        #expect(s.phase == .waiting)
        meter.touching = true
        run(meter, &t, 0.3)
        if case .holding = s.phase {} else { Issue.record("expected holding, got \(s.phase)") }
    }

    @Test func aHighWireIsFlaggedWithItsReading() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.begin(part: nil)
        meter.ohms = 3.9
        meter.touching = true
        run(meter, &t, 0.8)
        #expect(s.phase == .flagged(3.9))
        // A flag waits for the user, whatever the probes do.
        meter.touching = false
        run(meter, &t, 0.3)
        #expect(s.phase == .flagged(3.9))
    }

    @Test func theFirstReadingAfterTheSwapIsSkipped() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.begin(part: nil)
        meter.ohms = 0.4
        meter.touching = true
        // The hold completes on the 21st reading (0.5 s after the first contact).
        run(meter, &t, 0.525)
        #expect(s.phase == .reading)
        // A stale value right after the swap, then three good ones.
        t = t.addingTimeInterval(0.025)
        s.handle(MeterReading(mode: .resistance, value: 145, continuity: false, time: t))
        run(meter, &t, 0.05)
        #expect(s.phase == .reading)
        run(meter, &t, 0.025)
        #expect(s.phase == .passed(0.4))
    }

    @Test func aContactThatKeepsDroppingIsNotSteady() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.begin(part: nil)
        for i in 0..<40 {
            meter.touching = i % 5 == 0
            t = t.addingTimeInterval(0.025)
            meter.emit(at: t)
        }
        #expect(s.phase == .notSteady)
    }

    @Test func probesStillOnFromTheLastWireMustLiftFirst() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.begin(part: nil)
        meter.touching = true
        run(meter, &t, 0.8)
        // Passed; the run moves to the next wire before the probes lift.
        s.begin(part: nil)
        #expect(s.phase == .waitLift)
        run(meter, &t, 1.0)
        #expect(s.phase == .waitLift)
        meter.touching = false
        run(meter, &t, 0.2)
        #expect(s.phase == .waiting)
    }

    @Test func aResistorPassesWithinItsExpectedValue() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        let k = PinKey(plug: "A", pin: 1)
        s.begin(part: WirePart(a: k, b: k, kind: .resistor, ohms: 1.5, tolerance: 0.1))
        meter.ohms = 1.55
        meter.touching = true
        run(meter, &t, 0.8)
        #expect(s.phase == .passed(1.55))
    }

    @Test func aBigResistorIsTestedInResistanceModeThroughout() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        let k = PinKey(plug: "A", pin: 1)
        s.begin(part: WirePart(a: k, b: k, kind: .resistor, ohms: 150, tolerance: 0.1))
        #expect(meter.mode == .resistance)
        meter.ohms = 148
        meter.touching = true
        run(meter, &t, 0.6)
        #expect(s.phase == .passed(148))
    }

    @Test func noContinuityIsFlaggedByTheUser() {
        let (s, _) = make()
        s.begin(part: nil)
        s.flagOpen()
        #expect(s.phase == .flagged(nil))
        #expect(s.lastOhms == nil)
    }

    @Test func zeroingMeasuresTheLeads() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.startZero()
        #expect(meter.mode == .resistance)
        run(meter, &t, 0.2)
        #expect(s.zero == .waiting)
        meter.ohms = 0.22
        meter.touching = true
        run(meter, &t, 0.6)
        #expect(s.zero == .done(0.22))
        #expect(s.leads == 0.22)
    }

    @Test func tipsThatReadTooHighAreNotLeads() {
        let (s, meter) = make()
        var t = Date(timeIntervalSince1970: 0)
        s.startZero()
        meter.ohms = 40
        meter.touching = true
        run(meter, &t, 0.6)
        #expect(s.zero == .tooHigh(40))
        #expect(s.leads == 0)
    }

    @Test func medianOfAnEvenCountAverages() {
        #expect(MeterSession.median([3, 1, 2, 4]) == 2.5)
        #expect(MeterSession.median([]).isInfinite)
    }
}
