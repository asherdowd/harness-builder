//
//  MeterDevice.swift
//  Harness Builder
//
//  What the test run needs from a multimeter, so the real Pokit (PokitMeter)
//  and a pretend one for tests and the Simulator (FakeMeter) are swappable.
//

import Foundation

enum MeterMode: UInt8 {
    case idle = 0
    case resistance = 5
    case continuity = 7
}

/// The meter's slide switch, as it reports it.
enum MeterSwitch: UInt8 {
    case voltage = 0
    case middle = 1
    case current = 2

    var label: String {
        switch self {
        case .voltage: return "V"
        case .middle: return "Middle (Ω mA)"
        case .current: return "A"
        }
    }
}

enum MeterLink: Equatable {
    /// Bluetooth is off, or the app isn't allowed to use it.
    case unavailable(String)
    case searching
    case connecting
    case connected
}

struct MeterReading: Equatable {
    var mode: MeterMode
    /// Ohms in resistance mode (infinite when open); continuity mode reports
    /// a value that isn't real ohms, so only `continuity` matters there.
    var value: Double
    /// Continuity mode: the meter sees a connection (and beeps).
    var continuity: Bool
    var time: Date
    /// The meter's status byte and mode byte as sent (for the test-build readout).
    var status: UInt8 = 0
    var rawMode: UInt8 = 0
}

@MainActor
protocol MeterDevice: AnyObject {
    var link: MeterLink { get }
    var name: String { get }
    var switchPosition: MeterSwitch? { get }
    var battery: Double? { get }
    /// Called on every reading while a mode other than idle is set.
    var onReading: ((MeterReading) -> Void)? { get set }
    /// Called whenever link, switch or battery change.
    var onChange: (() -> Void)? { get set }

    func start()
    /// Sets the meter to idle and disconnects.
    func stop()
    func setMode(_ mode: MeterMode, intervalMs: UInt32)
    /// Flashes and beeps the meter so the user can find it.
    func identify()
}
