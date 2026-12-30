//
//  MeterSession.swift
//  Harness Builder
//
//  Turns the meter's readings into one wire's test:
//  1. Continuity mode, a reading every 50 ms (faster never settles). The probes must read open
//     before a wire starts (so the last wire's contact doesn't count).
//  2. Continuity held for the hold time (0.5 s by default) fills the ring.
//     A contact that keeps dropping in and out shows "Not a steady contact".
//  3. Swap to resistance. The first reading after the swap can be stale, so
//     it's skipped; the median of the next three (or what came in 0.75 s) is
//     the reading. The zeroed leads are taken off.
//  4. Pass if at or under the limit (or within a resistor's expected value),
//     otherwise flag. Back to continuity; after a pass the probes must be
//     lifted, then the run moves on.
//  A wire with a resistor of more than 20 Ω never beeps, so it's tested in
//  resistance mode throughout: a steady reading held for the hold time.
//
//  Times come from the readings, so tests can feed a FakeMeter with their own clock.
//

import Foundation
import Observation

@MainActor
@Observable
final class MeterSession {
    enum Phase: Equatable {
        /// Lift the probes before the next wire.
        case waitLift
        /// Probe both pins.
        case waiting
        /// Continuity held; the fraction of the hold time done.
        case holding(Double)
        /// The contact keeps dropping in and out.
        case notSteady
        /// Swapped to resistance; "Hold still… reading".
        case reading
        /// Passed (ohms after zeroing); waiting for the probes to lift.
        case passed(Double)
        /// Too high, or no continuity (nil); waiting for the user's choice.
        case flagged(Double?)
        /// Passed and lifted: the run moves on.
        case done
    }

    enum ZeroState: Equatable {
        case waiting
        case reading
        case done(Double)
        /// The tips read too high to be touching.
        case tooHigh(Double)
    }

    /// 50 ms: at 20–25 ms continuity never settles and reads "connected" with the probes apart (a nonstop beep).
    static let intervalMs: UInt32 = 50
    static let liftTime = 0.15
    static let swapTimeout = 1.5
    static let highPart = 20.0

    let device: MeterDevice
    var holdTime: Double
    var limit: Double
    /// Ohms of the leads, taken off every reading.
    var leads: Double = 0

    private(set) var phase: Phase = .waiting
    private(set) var zero: ZeroState = .waiting
    private(set) var expected: WirePart?
    private(set) var lastOhms: Double?
    private(set) var link: MeterLink
    private(set) var switchPosition: MeterSwitch?
    private(set) var battery: Double?
    let log: MeterLog

    private var mode: MeterMode = .idle
    private var zeroing = false
    private var contact = false
    private var holdStart: Date?
    private var openSince: Date?
    private var flips: [Date] = []
    private var swapAt: Date?
    private var skipped = 0
    private var samples: [Double] = []
    private var window: [(Date, Double)] = []
    private var timeout: Task<Void, Never>?
    private var watchdog: Timer?
    private var lastReadingAt = Date.distantPast
    private var lastResend = Date.distantPast
    /// The last raw reading, for the test-build readout ("cont 1 · 0.00 · 25 ms ago").
    private(set) var raw = "no readings yet"

    init(device: MeterDevice, holdTime: Double = 0.5, limit: Double = 1.0, log: MeterLog? = nil) {
        self.device = device
        self.holdTime = holdTime
        self.limit = limit
        self.log = log ?? .shared
        link = device.link
        device.onReading = { [weak self] r in self?.handle(r) }
        device.onChange = { [weak self] in self?.refresh() }
    }

    var meterName: String { device.name }
    var isConnected: Bool { link == .connected }
    /// Readings above this are a resistor tested in resistance mode throughout.
    private var resistanceOnly: Bool { (expected?.kind == .resistor) && (expected?.ohms ?? 0) > Self.highPart }

    func connect() {
        device.start()
        startWatchdog()
    }

    func disconnect() {
        timeout?.cancel()
        watchdog?.invalidate()
        watchdog = nil
        device.stop()
    }

    /// If the meter stops sending readings (it can, after the switch moves),
    /// set its mode again.
    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkReadings() }
        }
    }

    private func checkReadings() {
        guard mode != .idle, link == .connected, switchPosition == nil || switchPosition == .middle else { return }
        let now = Date()
        guard now.timeIntervalSince(lastReadingAt) > 1.5, now.timeIntervalSince(lastResend) > 1.5 else { return }
        lastResend = now
        log.add("no readings for 1.5 s; setting the mode again")
        device.setMode(mode, intervalMs: Self.intervalMs)
    }

    func identify() { device.identify() }

    private func refresh() {
        let before = switchPosition
        link = device.link
        switchPosition = device.switchPosition
        battery = device.battery
        if switchPosition != before {
            log.add("switch \(switchPosition?.label ?? "unknown")")
            // Moving the switch can stop the measurement: start it again back in the middle.
            if switchPosition == .middle, mode != .idle {
                device.setMode(mode, intervalMs: Self.intervalMs)
            }
        }
    }

    private func set(_ m: MeterMode) {
        mode = m
        device.setMode(m, intervalMs: Self.intervalMs)
    }

    // MARK: zeroing the leads

    func startZero() {
        zeroing = true
        zero = .waiting
        window = []
        set(.resistance)
    }

    func skipZero() {
        zeroing = false
        leads = 0
    }

    private func zeroReading(_ r: MeterReading) {
        guard r.mode == .resistance else { return }
        guard r.value.isFinite, r.value < 1_000 else {
            window = []
            if case .done = zero { return }
            zero = .waiting
            return
        }
        if case .done = zero { return }
        window.append((r.time, r.value))
        window.removeAll { r.time.timeIntervalSince($0.0) > 0.5 }
        guard let first = window.first, r.time.timeIntervalSince(first.0) >= 0.45, window.count >= 4 else {
            zero = .reading
            return
        }
        let m = Self.median(window.map(\.1))
        if m > 5 {
            zero = .tooHigh(m)
        } else {
            leads = m
            zero = .done(m)
            zeroing = false
            log.add("zero: leads \(MeterFormat.ohms(m))")
        }
    }

    // MARK: one wire

    /// Starts a wire. `part` is the part on this connection, if any.
    func begin(part: WirePart?) {
        timeout?.cancel()
        zeroing = false
        expected = part?.kind == .resistor ? part : nil
        lastOhms = nil
        holdStart = nil
        openSince = nil
        flips = []
        window = []
        phase = contact ? .waitLift : .waiting
        set(resistanceOnly ? .resistance : .continuity)
    }

    /// Test the same wire again (after a flag).
    func retest() { begin(part: expected) }

    /// The user says there's no continuity on this wire.
    func flagOpen() {
        timeout?.cancel()
        lastOhms = nil
        phase = .flagged(nil)
        if mode != .continuity, !resistanceOnly { set(.continuity) }
    }

    /// Stops reading (end of the run). The meter goes idle.
    func pause() {
        timeout?.cancel()
        set(.idle)
    }

    func handle(_ r: MeterReading) {
        lastReadingAt = Date()
        if MeterLog.enabled {
            let m = "mode \(r.rawMode) status \(r.status)"
            raw = "\(m) · \(r.value.isFinite ? String(format: "%.2f", r.value) : "open") · sent \(mode == .continuity ? "cont" : mode == .resistance ? "ohm" : "idle")"
        }
        if zeroing { zeroReading(r); return }
        if phase == .reading {
            guard r.mode == .resistance else { return }
            if skipped < 1 { skipped += 1; return }
            samples.append(r.value)
            let waited = swapAt.map { r.time.timeIntervalSince($0) } ?? 0
            if samples.count >= 3 || waited >= 0.75 {
                finish(Self.median(samples), at: r.time)
            }
            return
        }
        guard r.mode == mode else { return } // a stale reading from before a mode change

        let c: Bool
        if mode == .resistance {
            c = r.value.isFinite && r.value < 10_000_000
        } else {
            c = r.continuity
        }
        if c != contact {
            flips.append(r.time)
        }
        flips.removeAll { r.time.timeIntervalSince($0) > 2.5 }
        contact = c
        let shaky = flips.count >= 6

        switch phase {
        case .waitLift, .passed:
            if c {
                openSince = nil
            } else {
                if openSince == nil { openSince = r.time }
                if let o = openSince, r.time.timeIntervalSince(o) >= Self.liftTime {
                    openSince = nil
                    if case .passed = phase { phase = .done } else { phase = .waiting }
                }
            }
        case .waiting, .notSteady:
            if c {
                holdStart = r.time
                window = mode == .resistance ? [(r.time, r.value)] : []
                phase = .holding(0)
            } else if shaky {
                phase = .notSteady
            }
        case .holding:
            guard c, let start = holdStart else {
                holdStart = nil
                phase = shaky ? .notSteady : .waiting
                return
            }
            if mode == .resistance {
                // A resistor: the reading must hold steady too (within 10%).
                window.append((r.time, r.value))
                let m = Self.median(window.map(\.1))
                if abs(r.value - m) > max(m * 0.1, 0.5) {
                    holdStart = r.time
                    window = [(r.time, r.value)]
                    phase = .holding(0)
                    return
                }
            }
            let p = r.time.timeIntervalSince(start) / max(holdTime, 0.05)
            if p >= 1 - 1e-6 {
                if resistanceOnly {
                    log.add("hold \(ms(r.time.timeIntervalSince(start))) (resistance)")
                    finish(Self.median(window.suffix(5).map(\.1)), at: r.time)
                } else {
                    startReading(at: r.time, held: r.time.timeIntervalSince(start))
                }
            } else {
                phase = .holding(p)
            }
        case .reading, .flagged, .done:
            break
        }
    }

    private func startReading(at t: Date, held: TimeInterval) {
        phase = .reading
        swapAt = t
        skipped = 0
        samples = []
        log.add("hold \(ms(held))")
        set(.resistance)
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.swapTimeout * 1_000_000_000))
            guard let self, !Task.isCancelled, self.phase == .reading else { return }
            self.log.add("no resistance reading in \(ms(Self.swapTimeout)); trying again")
            self.set(.continuity)
            self.contact = true
            self.phase = .waitLift
        }
    }

    private func finish(_ raw: Double, at t: Date) {
        timeout?.cancel()
        let ohms = raw.isFinite ? max(0, raw - leads) : raw
        lastOhms = ohms.isFinite ? ohms : nil
        let ok: Bool
        if let e = expected, e.kind == .resistor {
            ok = ohms.isFinite && e.accepts(ohms)
        } else {
            ok = ohms.isFinite && ohms <= limit
        }
        if let s = swapAt, !resistanceOnly {
            log.add("reading \(ms(t.timeIntervalSince(s))) after swap: \(MeterFormat.ohms(ohms)) \(ok ? "pass" : "flag") (samples \(samples.map { MeterFormat.ohms($0) }.joined(separator: ", ")))")
        } else {
            log.add("reading \(MeterFormat.ohms(ohms)) \(ok ? "pass" : "flag")")
        }
        contact = true
        openSince = nil
        phase = ok ? .passed(ohms) : .flagged(ohms.isFinite ? ohms : nil)
        if !resistanceOnly { set(.continuity) }
    }

    private func ms(_ s: TimeInterval) -> String { "\(Int((s * 1000).rounded())) ms" }

    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return .infinity }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

/// A short timing log of meter tests, shown in Settings in TestFlight and
/// debug builds so real-phone speed can be checked. Kept in memory only.
@MainActor
@Observable
final class MeterLog {
    static let shared = MeterLog()
    private(set) var lines: [String] = []
    private var last: Date?

    /// TestFlight and debug builds only.
    static var enabled: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }

    func add(_ text: String, at date: Date = Date()) {
        let gap = last.map { String(format: "+%.0f ms", date.timeIntervalSince($0) * 1000) } ?? ""
        last = date
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        lines.append("\(f.string(from: date)) \(gap)  \(text)")
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
    }

    func clear() {
        lines = []
        last = nil
    }
}
