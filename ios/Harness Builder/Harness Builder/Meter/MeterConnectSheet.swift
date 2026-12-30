//
//  MeterConnectSheet.swift
//  Harness Builder
//
//  The meter screens before a test run: connect the meter, move its switch
//  to the middle (the app watches the switch live), and zero the leads.
//  "Test without a meter" goes straight to the plain OK / Problem run.
//

import SwiftUI

enum MeterSettings {
    static let holdKey = "meterHold"
    static let limitKey = "meterLimit"
    static let holds: [Double] = [0.5, 1, 2]
    static let limits: [Double] = [0.5, 1, 2, 5]

    static var hold: Double {
        let v = UserDefaults.standard.double(forKey: holdKey)
        return v > 0 ? v : 0.5
    }

    static var limit: Double {
        let v = UserDefaults.standard.double(forKey: limitKey)
        return v > 0 ? v : 1
    }

    /// The real Pokit on a phone; a pretend meter in the Simulator.
    static func makeDevice() -> MeterDevice {
        #if targetEnvironment(simulator)
        return FakeMeter(autoRun: true)
        #else
        return PokitMeter()
        #endif
    }
}

struct MeterConnectFlow: View {
    let session: MeterSession
    let onReady: () -> Void
    let onNoMeter: () -> Void
    let onCancel: () -> Void

    private enum Step { case connect, switchPos, zero }
    @State private var step: Step = .connect
    @State private var searchingLong = false

    var body: some View {
        Group {
            switch step {
            case .connect: connectScreen
            case .switchPos: switchScreen
            case .zero: zeroScreen
            }
        }
        .background(Palette.sheetBg.ignoresSafeArea())
        .onAppear { session.connect() }
        .task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            searchingLong = true
        }
    }

    // MARK: connect

    private var connectScreen: some View {
        screen(title: "Connect your meter") {
            stateRow(color: session.isConnected ? Palette.okGreen : Palette.pinFill,
                     title: connectTitle, sub: connectSub)
            if case .unavailable = session.link {
                EmptyView()
            } else if !session.isConnected {
                tip("**Press the meter's button twice** to wake it.")
                if searchingLong {
                    tip("Still not found? **Close the Pokit app**, or turn off Bluetooth on other devices. The meter connects to one app at a time.")
                }
            }
        } buttons: {
            primary("Continue", enabled: session.isConnected) { step = session.switchPosition == .middle ? .zero : .switchPos }
            if session.isConnected {
                Button("Find my meter (flash and beep)") { session.identify() }
                    .font(.system(size: 15, weight: .semibold))
                    .tint(Palette.amberInk)
                    .frame(maxWidth: .infinity)
            }
            secondary("Test without a meter (tap OK for each wire)", action: onNoMeter)
            secondary("Cancel", action: onCancel)
        }
    }

    private var connectTitle: String {
        switch session.link {
        case .unavailable: return "Bluetooth unavailable"
        case .searching: return "Looking for your meter…"
        case .connecting: return "Connecting…"
        case .connected: return "Connected: \(session.meterName)"
        }
    }

    private var connectSub: String {
        switch session.link {
        case .unavailable(let why): return why
        case .searching, .connecting: return "Pokit Pro"
        case .connected:
            if let b = session.battery { return String(format: "Battery %.1f V", b) }
            return "Ready"
        }
    }

    // MARK: switch

    private var switchScreen: some View {
        let ok = session.switchPosition == .middle
        return screen(title: ok ? "Switch set" : "Move the switch to the middle") {
            Text("The middle position (Ω mA) is for continuity and resistance. The app is watching the switch.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.chipText)
            SwitchPicture(position: session.switchPosition)
                .frame(height: 70)
            stateRow(color: ok ? Palette.okGreen : Palette.pinFill,
                     title: ok ? "Switch is in the middle" : "Switch reads: \(session.switchPosition?.label ?? "unknown")",
                     sub: ok ? "Ready for continuity and resistance" : "Waiting for the middle position")
            if !ok {
                tip("The app shows the wrong position? **Slide the switch to each end and back** to the middle.")
            }
            if !session.isConnected {
                tip("The meter disconnected. Press its button twice; the app reconnects on its own.")
            }
        } buttons: {
            primary("Continue", enabled: ok && session.isConnected) { step = .zero }
            secondary("Cancel", action: onCancel)
        }
    }

    // MARK: zero

    private var zeroScreen: some View {
        screen(title: "Zero the leads") {
            Text("Touch the probe tips together and hold. The app measures the leads and takes that off every reading.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.chipText)
            Text(zeroValue)
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
            Text(zeroSub)
                .font(.system(size: 14))
                .foregroundStyle(Palette.nameText)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            if session.switchPosition != nil, session.switchPosition != .middle {
                tip("The switch moved off the middle. **Move it back to the middle.**")
            }
        } buttons: {
            primary("Start testing", enabled: isZeroed, action: onReady)
            secondary("Skip (readings include the leads)") {
                session.skipZero()
                onReady()
            }
        }
        .onAppear { session.startZero() }
    }

    private var isZeroed: Bool {
        if case .done = session.zero { return true }
        return false
    }

    private var zeroValue: String {
        if case .done(let v) = session.zero { return MeterFormat.ohms(v) }
        return "—"
    }

    private var zeroSub: String {
        switch session.zero {
        case .waiting: return "Waiting for the tips to touch"
        case .reading: return "Hold still… reading"
        case .done: return "Leads measured. This is taken off every reading."
        case .tooHigh(let v): return "\(MeterFormat.ohms(v)) is too high for the leads. Press the tips together firmly."
        }
    }

    // MARK: pieces

    private func screen<C: View, B: View>(title: String, @ViewBuilder content: () -> C, @ViewBuilder buttons: () -> B) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Palette.text)
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 8) { buttons() }
        }
        .padding(22)
    }

    private func stateRow(color: Color, title: String, sub: String) -> some View {
        HStack(spacing: 12) {
            Circle().fill(color).frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.text)
                Text(sub).font(.system(size: 13)).foregroundStyle(Palette.nameText)
            }
            Spacer()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.field))
        .accessibilityElement(children: .combine)
    }

    private func tip(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Palette.chipText)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.field))
            .overlay(alignment: .leading) { Rectangle().fill(Palette.pinFill).frame(width: 3) }
    }

    private func primary(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(enabled ? Palette.amberText : Palette.nameText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(RoundedRectangle(cornerRadius: 14).fill(enabled ? Palette.amber : Palette.chipFill))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 15, weight: .semibold))
            .tint(Palette.amberInk)
            .frame(maxWidth: .infinity)
    }
}

/// The meter's slide switch: V, middle (Ω mA), A, with the knob where the meter says it is.
struct SwitchPicture: View {
    let position: MeterSwitch?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let xs: [CGFloat] = [0.1, 0.5, 0.9].map { $0 * w }
            ZStack(alignment: .topLeading) {
                HStack {
                    ForEach(["V", "Ω mA ·))", "A"], id: \.self) { t in
                        Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.nameText)
                            .frame(maxWidth: .infinity)
                    }
                }
                Capsule().fill(Palette.chipFill).frame(height: 10).offset(y: 36)
                if let p = position {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Palette.bg)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(p == .middle ? Palette.okGreen : Palette.nameText, lineWidth: 2))
                        .frame(width: 44, height: 26)
                        .offset(x: xs[Int(p.rawValue)] - 22, y: 28)
                        .animation(.easeOut(duration: 0.3), value: p)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Meter switch: \(position?.label ?? "unknown")")
    }
}
