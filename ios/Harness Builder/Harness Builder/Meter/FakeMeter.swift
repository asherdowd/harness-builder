//
//  FakeMeter.swift
//  Harness Builder
//
//  A pretend meter for tests and the Simulator (which has no Bluetooth).
//  Tests call `emit(at:)` with their own clock; in the Simulator a timer
//  sends a reading every 25 ms and the test screen shows a "Simulate
//  probes" button that sets `touching`.
//

import Foundation

@MainActor
final class FakeMeter: MeterDevice {
    private(set) var link: MeterLink = .searching
    let name = "Simulated meter"
    var switchPosition: MeterSwitch? = .middle { didSet { onChange?() } }
    var battery: Double? = 4.1
    var onReading: ((MeterReading) -> Void)?
    var onChange: (() -> Void)?

    /// The probes are on two pins.
    var touching = false
    /// What the wire between them reads (ohms, leads included).
    var ohms = 0.6
    /// Continuity mode beeps below this.
    var continuityBelow = 30.0
    private(set) var mode: MeterMode = .idle
    private(set) var modes: [MeterMode] = []
    private var timer: Timer?
    private let autoRun: Bool

    init(autoRun: Bool = false) {
        self.autoRun = autoRun
    }

    func start() {
        link = .connected
        onChange?()
        guard autoRun, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.025, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.emit(at: Date()) }
        }
    }

    func stop() {
        mode = .idle
        timer?.invalidate()
        timer = nil
        link = .searching
        onChange?()
    }

    func setMode(_ mode: MeterMode, intervalMs: UInt32) {
        self.mode = mode
        modes.append(mode)
    }

    func identify() {}

    /// Sends one reading for the current mode.
    func emit(at time: Date) {
        switch mode {
        case .idle:
            return
        case .continuity:
            let c = touching && ohms < continuityBelow
            onReading?(MeterReading(mode: .continuity, value: c ? 0 : 40.8, continuity: c, time: time))
        case .resistance:
            onReading?(MeterReading(mode: .resistance, value: touching ? ohms : .infinity, continuity: false, time: time))
        }
    }
}
