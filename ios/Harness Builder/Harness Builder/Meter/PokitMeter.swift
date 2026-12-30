//
//  PokitMeter.swift
//  Harness Builder
//
//  The Pokit Pro multimeter over Bluetooth. Only documented characteristics
//  are written: the multimeter settings (mode, range, interval) and the Find
//  command on the color characteristic. Everything else is read or notified.
//  The meter is set to idle on connect and before disconnecting.
//
//  Byte layouts (Pokit Pro firmware 2.0.8, tested on hardware; see #12):
//  - settings, write, 6 bytes: mode, range (255 = auto), interval ms (uint32 LE)
//  - reading, notify, 7 bytes: status, value (float32 LE), mode, range.
//    In continuity mode status 1 = connected (the meter beeps), 0 = open.
//    In resistance mode the value is ohms, +infinity when open.
//  - status, read/notify, 8 bytes: device status, battery V (float32 LE),
//    battery status, switch (0 V, 1 middle, 2 A), charging.
//  - color, write, 4 bytes: 00 00 00 01 = Find (flashes and beeps 3 times).
//

import CoreBluetooth
import Foundation

@MainActor
final class PokitMeter: NSObject, MeterDevice {
    private static let statusService = CBUUID(string: "57D3A771-267C-4394-8872-78223E92AEC5")
    private static let meterService = CBUUID(string: "E7481D2F-5781-442E-BB9A-FD4E3441DADC")
    private static let statusChar = CBUUID(string: "3DBA36E1-6120-4706-8DFD-ED9C16E569B6")
    private static let settingsChar = CBUUID(string: "53DC9A7A-BC19-4280-B76B-002D0E23B078")
    private static let readingChar = CBUUID(string: "047D3559-8BEE-423A-B229-4417FA603B90")
    private static let colorChar = CBUUID(string: "EC9BB1F3-05A9-4277-8DD0-60A7896F0D6E")

    private(set) var link: MeterLink = .searching
    private(set) var name = "Pokit Pro"
    private(set) var switchPosition: MeterSwitch?
    private(set) var battery: Double?
    var onReading: ((MeterReading) -> Void)?
    var onChange: (() -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var settings: CBCharacteristic?
    private var color: CBCharacteristic?
    private var wanted: (MeterMode, UInt32) = (.idle, 1000)
    private var running = false

    func start() {
        running = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else {
            scan()
        }
    }

    func stop() {
        running = false
        setMode(.idle, intervalMs: 1000)
        let p = peripheral
        // Give the idle write a moment to go out before disconnecting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, !self.running else { return }
            self.central?.stopScan()
            if let p { self.central?.cancelPeripheralConnection(p) }
            self.peripheral = nil
            self.settings = nil
            self.color = nil
        }
    }

    func setMode(_ mode: MeterMode, intervalMs: UInt32) {
        wanted = (mode, intervalMs)
        guard let p = peripheral, let c = settings else { return }
        var bytes: [UInt8] = [mode.rawValue, 255]
        withUnsafeBytes(of: intervalMs.littleEndian) { bytes.append(contentsOf: $0) }
        p.writeValue(Data(bytes), for: c, type: c.properties.contains(.write) ? .withResponse : .withoutResponse)
    }

    func identify() {
        guard let p = peripheral, let c = color else { return }
        p.writeValue(Data([0, 0, 0, 1]), for: c, type: .withResponse)
    }

    // MARK: internals

    private func update(_ change: () -> Void) {
        change()
        onChange?()
    }

    private func scan() {
        guard running, let central, central.state == .poweredOn, peripheral == nil else { return }
        update { link = .searching }
        central.scanForPeripherals(withServices: [Self.statusService], options: nil)
    }

    private static func float(_ d: Data, at i: Int) -> Float? {
        guard d.count >= i + 4 else { return nil }
        let bits = UInt32(d[d.startIndex + i]) | UInt32(d[d.startIndex + i + 1]) << 8
            | UInt32(d[d.startIndex + i + 2]) << 16 | UInt32(d[d.startIndex + i + 3]) << 24
        return Float(bitPattern: bits)
    }

    private func handle(_ c: CBCharacteristic, _ d: Data) {
        if c.uuid == Self.readingChar, d.count >= 7, let v = Self.float(d, at: 1) {
            let status = d[d.startIndex]
            let mode = MeterMode(rawValue: d[d.startIndex + 5]) ?? .idle
            onReading?(MeterReading(mode: mode, value: Double(v), continuity: mode == .continuity && status == 1,
                                    time: Date(), status: status, rawMode: d[d.startIndex + 5]))
        } else if c.uuid == Self.statusChar, d.count >= 7 {
            update {
                battery = Self.float(d, at: 1).map(Double.init)
                switchPosition = MeterSwitch(rawValue: d[d.startIndex + 6])
            }
        }
    }
}

extension PokitMeter: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            switch state {
            case .poweredOn:
                scan()
            case .unauthorized:
                update { link = .unavailable("Bluetooth isn't allowed. Turn it on in Settings › Harness Builder.") }
            case .poweredOff:
                update { link = .unavailable("Bluetooth is off. Turn it on in Control Center or Settings.") }
            case .unsupported:
                update { link = .unavailable("This device has no Bluetooth.") }
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let found = peripheral.name
        MainActor.assumeIsolated {
            guard running, self.peripheral == nil else { return }
            central.stopScan()
            self.peripheral = peripheral
            if let found, !found.isEmpty { name = found == "PokitPro" ? "Pokit Pro" : found }
            peripheral.delegate = self
            update { link = .connecting }
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.discoverServices([Self.statusService, Self.meterService])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            self.peripheral = nil
            scan()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            self.peripheral = nil
            settings = nil
            color = nil
            update { switchPosition = nil }
            // Dropped out of range or the meter slept: look for it again.
            scan()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in peripheral.services ?? [] {
                peripheral.discoverCharacteristics(nil, for: s)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                switch c.uuid {
                case Self.statusChar:
                    peripheral.readValue(for: c)
                    peripheral.setNotifyValue(true, for: c)
                case Self.readingChar:
                    peripheral.setNotifyValue(true, for: c)
                case Self.settingsChar:
                    settings = c
                    // Always start from idle (the meter once kept beeping after a session).
                    let w = wanted
                    setMode(.idle, intervalMs: 1000)
                    if w.0 != .idle { setMode(w.0, intervalMs: w.1) }
                case Self.colorChar:
                    color = c
                default:
                    break
                }
            }
            if settings != nil { update { link = .connected } }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let value = characteristic.value
        MainActor.assumeIsolated {
            guard let value else { return }
            handle(characteristic, value)
        }
    }
}
