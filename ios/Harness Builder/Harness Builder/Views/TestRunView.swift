//
//  TestRunView.swift
//  Harness Builder
//
//  The test run, shown full screen so the rest of the app is out of reach:
//  safety warning, "Is the power off?", the meter (connect, switch, zero the
//  leads, or test without one), then one wire at a time. The canvas zooms to
//  the wire and draws it in its color; one box says where the probes go.
//
//  With the meter: hold the probes on both pins, the ring fills, the app reads
//  the resistance and passes or flags the wire; lift to move on. A flag drops
//  the wire's confidence to Low and offers Test again now, Test at the end,
//  There's a part in this wire…, or Problem. Wires that go off canvas get a
//  step of their own to accept. Without the meter: OK / Problem.
//
//  The results are saved to the pins when the run ends (or is exited), and
//  plugs where every wired pin is done lock. The screen stays awake.
//

import AudioToolbox
import SwiftUI
import UIKit

struct TestRunRequest: Identifiable {
    let id = UUID()
    let harnessID: String
    let scope: TestScope
}

struct TestRunFlow: View {
    let store: HarnessStore
    let harnessID: String
    let scope: TestScope
    let onClose: () -> Void

    private enum Phase { case warning, power, meter, testing, retest, done }

    @State private var phase: Phase = .warning
    @State private var run: TestRun
    @State private var session: MeterSession?
    @State private var useMeter = false
    @State private var partFor: PartRequest?
    @State private var lockedNow: [String] = []

    init(store: HarnessStore, harnessID: String, scope: TestScope, onClose: @escaping () -> Void) {
        self.store = store
        self.harnessID = harnessID
        self.scope = scope
        self.onClose = onClose
        let h = store.harness(id: harnessID) ?? store.active
        _run = State(initialValue: TestRun(harness: h, harnesses: store.harnesses, scope: scope))
    }

    private var harness: Harness { store.harness(id: harnessID) ?? store.active }

    var body: some View {
        Group {
            switch phase {
            case .warning:
                TestSafetyWarning(onContinue: { phase = run.checks.isEmpty ? .done : .power }, onCancel: onClose)
            case .power:
                TestPowerCheck(harnessTitle: harness.title, checkCount: run.checks.count,
                               firstPlug: run.checks.first?.a.plugTitle,
                               onYes: startMeter, onCancel: onClose)
            case .meter:
                if let session {
                    MeterConnectFlow(session: session,
                                     onReady: { useMeter = true; startTesting() },
                                     onNoMeter: {
                                         session.disconnect()
                                         self.session = nil
                                         useMeter = false
                                         startTesting()
                                     },
                                     onCancel: { session.disconnect(); onClose() })
                }
            case .testing:
                testScreen
            case .retest:
                retestScreen
            case .done:
                TestRunSummary(run: run, harness: harness, lockedNow: lockedNow, metered: useMeter,
                               leads: session?.leads, limit: session?.limit,
                               onAgain: {
                                   run = TestRun(harness: harness, harnesses: store.harnesses, scope: scope)
                                   lockedNow = []
                                   phase = .warning
                               },
                               onClose: close)
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session?.disconnect()
        }
        .sheet(item: $partFor) { req in
            PartSheet(reading: req.reading, onSave: { savePart($0, for: req) }, onCancel: { partFor = nil })
                .presentationDetents([.medium, .large])
        }
    }

    private func close() {
        session?.disconnect()
        onClose()
    }

    // MARK: flow

    private func startMeter() {
        if session == nil {
            session = MeterSession(device: MeterSettings.makeDevice(), holdTime: MeterSettings.hold, limit: MeterSettings.limit)
        }
        phase = .meter
    }

    private func startTesting() {
        phase = .testing
        beginCurrent()
    }

    private func beginCurrent() {
        guard useMeter, let session, let c = run.current else { return }
        if c.isOff { session.pause(); return }
        session.begin(part: Continuity.part(for: c, in: harness))
    }

    private func next() {
        if run.needsRetestRound {
            session?.pause()
            phase = .retest
        } else if run.isFinished {
            finish()
        } else {
            beginCurrent()
        }
    }

    private func finish() {
        session?.pause()
        lockedNow = store.saveTestRun(run, harnessID: harnessID, meter: useMeter ? session?.meterName : nil)
        phase = .done
    }

    private func record(_ r: PinTest.Result) {
        run.record(CheckResult(result: r, ohms: session?.lastOhms, metered: useMeter && session != nil))
        next()
    }

    private var currentPart: WirePart? {
        run.current.flatMap { Continuity.part(for: $0, in: harness) }
    }

    // MARK: test screen

    private var testScreen: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HarnessCanvasView(harness: harness, selectedID: nil, onSelect: { _ in },
                                  linkedIDs: run.current.map { [$0.a.plugID, $0.b.plugID] } ?? [],
                                  harnesses: store.harnesses, testCheck: run.current)
                VStack(spacing: 10) {
                    topBar
                    if let c = run.current {
                        pinBox(c)
                    }
                    Spacer()
                    if let c = run.current {
                        card(for: c)
                    }
                    #if targetEnvironment(simulator)
                    if useMeter, let fake = session?.device as? FakeMeter {
                        SimulatedProbes(meter: fake)
                    }
                    #endif
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 10)
            }
            bottomBar
        }
        .background(Palette.bg.ignoresSafeArea())
        .onChange(of: session?.phase) { _, p in
            guard let p else { return }
            switch p {
            case .passed:
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                AudioServicesPlaySystemSound(1057)
            case .flagged(let ohms):
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                run.mark(CheckResult(result: .flag, ohms: ohms, metered: true))
            case .done:
                run.record(CheckResult(result: .pass, ohms: session?.lastOhms, metered: true))
                next()
            default:
                break
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                run.stop()
                finish()
            } label: {
                Label("Exit", systemImage: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.chipText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Palette.chipFill.opacity(0.95)))
            }
            Spacer()
            HStack(spacing: 6) {
                if useMeter, let session {
                    Circle().fill(session.isConnected ? Palette.okGreen : Palette.warnStrong).frame(width: 8, height: 8)
                    Text(session.isConnected ? "Meter" : "Meter lost")
                    Text("·")
                }
                Text((run.round == 2 ? "Retest " : "") + "\(min(run.index + 1, run.roundCount)) of \(run.roundCount)")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.captionText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Palette.chipFill.opacity(0.95)))
        }
    }

    private func pinBox(_ c: TestCheck) -> some View {
        let st = status(for: c)
        let lowNow = run.currentIndex.flatMap { run.result(for: $0) }?.result == .flag
        var sub = WireColor.label(c.color)
        if let p = currentPart { sub += " · " + p.summary }
        if lowNow { sub += " · confidence Low" }
        return VStack(spacing: 2) {
            Text(c.isOff
                 ? "\(c.a.plugTitle) · pin \(c.a.number)  →  off canvas"
                 : "\(c.a.plugTitle) · pin \(c.a.number)  →  \(c.b.plugTitle) · pin \(c.b.number)")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(sub)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.captionText)
                .multilineTextAlignment(.center)
            if let st {
                Text(st.text)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(st.color)
                    .padding(.top, 4)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(minWidth: 250)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.sheetBg.opacity(0.95)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.cardStroke, lineWidth: 1))
        .overlay(ring)
        .overlay(alignment: .bottom) {
            // Test builds only: what the meter is sending, to diagnose problems on a real phone.
            if MeterLog.enabled, useMeter, let session {
                Text("meter: \(session.raw)")
                    .font(.system(size: 10).monospaced())
                    .foregroundStyle(Palette.nameText)
                    .offset(y: 16)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var ring: some View {
        let (progress, color): (Double, Color) = {
            guard useMeter, let p = session?.phase else { return (0, .clear) }
            switch p {
            case .holding(let f): return (f, Palette.pinFill)
            case .reading: return (1, Palette.text)
            case .passed, .done: return (1, Palette.okGreen)
            case .flagged: return (1, Palette.pinFill)
            default: return (0, .clear)
            }
        }()
        return RoundedRectangle(cornerRadius: 17)
            .trim(from: 0, to: progress)
            .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .padding(-4)
            .animation(.linear(duration: 0.05), value: progress)
    }

    private func status(for c: TestCheck) -> (text: String, color: Color)? {
        if c.isOff { return ("Doesn't connect to anything in this harness", Palette.amberInk) }
        if let p = currentPart, p.kind == .diode { return ("Diode in this wire: can't test with continuity", Palette.amberInk) }
        guard useMeter, let session else { return nil }
        if !session.isConnected { return ("Meter disconnected · press its button twice", Palette.warnStrong) }
        if let s = session.switchPosition, s != .middle { return ("Move the meter's switch to the middle", Palette.warnStrong) }
        switch session.phase {
        case .waitLift: return ("Lift the probes first", Palette.nameText)
        case .waiting: return ("Probe both pins", Palette.nameText)
        case .holding: return ("Hold…", Palette.amberInk)
        case .notSteady: return ("Not a steady contact · press the tips in firmly", Palette.amberInk)
        case .reading: return ("Hold still… reading", Palette.text)
        case .passed(let ohms):
            if let p = currentPart, p.kind == .resistor, let e = p.ohms {
                return ("\(MeterFormat.ohms(ohms)) ✓ (expected \(MeterFormat.ohms(e))) · lift", Palette.okGreen)
            }
            return ("\(MeterFormat.ohms(ohms)) ✓ · lift the probes", Palette.okGreen)
        case .flagged(let o):
            return (o.map { flagTitle($0) } ?? "No continuity", Palette.warnStrong)
        case .done:
            return nil
        }
    }

    private func flagTitle(_ ohms: Double) -> String {
        if let p = currentPart, p.kind == .resistor, let e = p.ohms {
            return "\(MeterFormat.ohms(ohms)): expected \(MeterFormat.ohms(e)) ± \(Int(((p.tolerance ?? 0.1) * 100).rounded()))%"
        }
        return "\(MeterFormat.ohms(ohms)): higher than \(MeterFormat.ohms(session?.limit ?? 1))"
    }

    // MARK: the card at the bottom

    @ViewBuilder
    private func card(for c: TestCheck) -> some View {
        if c.isOff {
            ChoiceCard(title: "This wire goes off canvas",
                       message: offMessage(c),
                       buttons: [("Accept, goes off canvas", true, { record(.off) }),
                                 ("Problem", false, { record(.problem) })])
        } else if let p = currentPart, p.kind != .resistor, session?.phase.isFlagged != true {
            ChoiceCard(title: p.kind == .diode ? "Diode in this wire" : "Fuse, switch or relay in this wire",
                       message: p.kind == .diode
                           ? "A diode can't be tested with continuity. It counts as checked."
                           : "Fit the fuse or close the switch and probe it, or skip it. Skipping counts as checked.",
                       buttons: [("Skip, counts as checked", true, { record(.part) })])
        } else if useMeter, let session, case .flagged(let ohms) = session.phase {
            ChoiceCard(title: ohms.map { flagTitle($0) } ?? "No continuity",
                       message: "Confidence set to Low. Often it's poor probe contact; otherwise a loose pin, a bad crimp or a broken strand.",
                       buttons: flagButtons)
        } else if useMeter, let session, session.phase == .waiting || session.phase == .notSteady {
            Button("No continuity?") { session.flagOpen() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.chipText)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(Palette.chipFill.opacity(0.95)))
        }
    }

    private var flagButtons: [(String, Bool, () -> Void)] {
        var b: [(String, Bool, () -> Void)] = [("Test again now", false, { session?.retest() })]
        if run.round == 1 {
            b.append(("Test at the end", false, {
                run.testAtTheEnd(ohms: session?.lastOhms)
                next()
            }))
        } else {
            b.append(("Leave flagged", false, {
                run.record(CheckResult(result: .flag, ohms: session?.lastOhms, metered: true))
                next()
            }))
        }
        b.append(("There's a part in this wire…", false, {
            if let c = run.current { partFor = PartRequest(check: c, reading: session?.lastOhms) }
        }))
        b.append(("Problem", true, { record(.problem) }))
        return b
    }

    private func offMessage(_ c: TestCheck) -> String {
        let to = (c.offTo ?? []).joined(separator: ", ")
        return to.isEmpty
            ? "Its other end isn't on this harness, so there's nothing here to test it against. It won't hold up this plug."
            : "It continues on \(to), so there's nothing on this harness to test it against. It won't hold up this plug."
    }

    private func savePart(_ part: WirePart, for req: PartRequest) {
        partFor = nil
        var p = part
        p.a = req.check.a.key
        p.b = req.check.b.key
        store.setPart(p, between: p.a, p.b, harnessID: harnessID)
        guard run.current == req.check else { return }
        switch p.kind {
        case .resistor:
            if let r = req.reading, p.accepts(r) {
                run.record(CheckResult(result: .pass, ohms: r, metered: true))
                next()
            } else {
                session?.begin(part: p)
            }
        case .diode, .fuse:
            record(.part)
        }
    }

    // MARK: bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button("Back") {
                run.back()
                beginCurrent()
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.chipText)
            .frame(minWidth: 72)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
            .opacity(run.canGoBack ? 1 : 0.4)
            .disabled(!run.canGoBack)
            Button {
                run.record(CheckResult(result: .pass))
                next()
            } label: {
                Text(useMeter ? "OK without the meter" : "OK")
                    .font(.system(size: useMeter ? 15 : 22, weight: useMeter ? .semibold : .heavy))
                    .foregroundStyle(useMeter ? Palette.chipText : Palette.amberText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, useMeter ? 16 : 20)
                    .background(RoundedRectangle(cornerRadius: 16).fill(useMeter ? Palette.chipFill : Palette.amber))
            }
            .buttonStyle(.plain)
            .disabled(run.current?.isOff == true)
            .opacity(run.current?.isOff == true ? 0.4 : 1)
            Button("Problem") { record(.problem) }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.chipText)
                .frame(minWidth: 72)
                .padding(.vertical, 16)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(Palette.surface)
    }

    // MARK: retest round

    private var retestScreen: some View {
        let aside = run.setAsideChecks
        return VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(aside.count) wire\(aside.count == 1 ? "" : "s") to test again")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Palette.text)
                    Text("You set these aside during the run. Check the probe contact and test each one again.")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.chipText)
                    ForEach(aside) { c in
                        let o = run.checks.firstIndex(of: c).flatMap { run.result(for: $0) }?.ohms
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(c.a.plugTitle) pin \(c.a.number) → \(c.b.plugTitle) pin \(c.b.number)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.text)
                            Text((o.map { MeterFormat.ohms($0) } ?? "No continuity") + " · confidence Low")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.nameText)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.field))
                    }
                }
            }
            Button {
                run.startRetestRound()
                phase = .testing
                beginCurrent()
            } label: {
                Text("Start")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.amberText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.amber))
            }
            .buttonStyle(.plain)
            Button("Skip, leave them flagged") {
                run.skipRetestRound()
                finish()
            }
            .font(.system(size: 15, weight: .semibold))
            .tint(Palette.amberInk)
            .frame(maxWidth: .infinity)
        }
        .padding(22)
        .background(Palette.sheetBg.ignoresSafeArea())
    }
}

private extension MeterSession.Phase {
    var isFlagged: Bool {
        if case .flagged = self { return true }
        return false
    }
}

struct PartRequest: Identifiable {
    let id = UUID()
    let check: TestCheck
    let reading: Double?
}

/// A card at the bottom of the test screen with a title, a line and buttons.
struct ChoiceCard: View {
    let title: String
    let message: String
    let buttons: [(String, Bool, () -> Void)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.text)
            Text(message).font(.system(size: 14)).foregroundStyle(Palette.chipText)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { _, b in
                    Button(action: b.2) {
                        Text(b.0)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(b.1 ? Palette.amberText : Palette.text)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 6)
                            .background(RoundedRectangle(cornerRadius: 10).fill(b.1 ? Palette.amber : Palette.chipFill))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.sheetBg.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.pinFill, lineWidth: 1.5))
    }
}

/// "What's in this wire?": a resistor (expected ohms ± 10%), a diode, or a fuse, switch or relay.
struct PartSheet: View {
    let reading: Double?
    let onSave: (WirePart) -> Void
    let onCancel: () -> Void

    @State private var kind: WirePart.Kind
    @State private var ohmsText: String

    init(reading: Double?, onSave: @escaping (WirePart) -> Void, onCancel: @escaping () -> Void) {
        self.reading = reading
        self.onSave = onSave
        self.onCancel = onCancel
        _kind = State(initialValue: reading == nil ? .diode : .resistor)
        _ohmsText = State(initialValue: reading.map { String(format: "%.2f", $0) } ?? "")
    }

    private var ohms: Double? { Double(ohmsText.replacingOccurrences(of: ",", with: ".")) }
    private var canSave: Bool { kind != .resistor || (ohms ?? 0) > 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("What's in this wire?")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.text)
                ForEach(WirePart.Kind.allCases, id: \.self) { k in
                    Button { kind = k } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: kind == k ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(Palette.amberInk)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(k.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                                Text(PartSheet.note(k)).font(.system(size: 13)).foregroundStyle(Palette.nameText)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.field))
                    }
                    .buttonStyle(.plain)
                    if k == .resistor, kind == .resistor {
                        HStack {
                            Text("Expected").foregroundStyle(Palette.chipText)
                            TextField("ohms", text: $ohmsText)
                                .keyboardType(.decimalPad)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 100)
                            Text("Ω ± 10%").foregroundStyle(Palette.chipText)
                        }
                        .font(.system(size: 15))
                        .padding(.leading, 34)
                    }
                }
                Text("Only choose this if there's really a part here. Otherwise a bad wire would pass every test from now on.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.amberInk)
                Button {
                    let k = PinKey(plug: "", pin: 0)
                    onSave(WirePart(a: k, b: k, kind: kind, ohms: kind == .resistor ? ohms : nil,
                                    tolerance: kind == .resistor ? 0.1 : nil, guess: nil))
                } label: {
                    Text("Save to this wire")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(canSave ? Palette.amberText : Palette.nameText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(RoundedRectangle(cornerRadius: 14).fill(canSave ? Palette.amber : Palette.chipFill))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                Button("Cancel", action: onCancel)
                    .font(.system(size: 15, weight: .semibold))
                    .tint(Palette.amberInk)
                    .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
        .background(Palette.sheetBg)
    }

    static func note(_ k: WirePart.Kind) -> String {
        switch k {
        case .resistor: return "For example a ballast resistor or an injector resistor pack. Later tests expect this value."
        case .diode: return "Can't be tested with continuity. Counts as checked."
        case .fuse: return "Fit the fuse or close the switch to test it, or skip it."
        }
    }
}

#if targetEnvironment(simulator)
/// Simulator only: stands in for the probes, since the Simulator has no Bluetooth.
struct SimulatedProbes: View {
    let meter: FakeMeter
    @State private var down = false
    @State private var ohms = 0.6

    var body: some View {
        HStack(spacing: 8) {
            Menu(MeterFormat.ohms(ohms)) {
                ForEach([0.6, 4.1, 1.7, 150, Double.infinity], id: \.self) { v in
                    Button(MeterFormat.ohms(v)) { ohms = v; meter.ohms = v }
                }
            }
            .font(.system(size: 13, weight: .semibold))
            Text(down ? "Probes on" : "Hold: simulate probes")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.blue.opacity(down ? 0.7 : 1)))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !down { down = true; meter.touching = true } }
                    .onEnded { _ in down = false; meter.touching = false })
        }
    }
}
#endif

// MARK: - summary

struct TestRunSummary: View {
    let run: TestRun
    let harness: Harness
    let lockedNow: [String]
    let metered: Bool
    let leads: Double?
    let limit: Double?
    let onAgain: () -> Void
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(run.checks.isEmpty ? "Nothing to check" : (run.notCheckedCount > 0 ? "Stopped" : "Done"))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.text)
                if run.checks.isEmpty {
                    Text(run.scope == .harness
                         ? "No pin on this harness is on a wire, so there's nothing to check for continuity."
                         : "No pin on this plug is on a wire, so there's nothing to check.")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.chipText)
                } else {
                    ContinuityStatusBox(harness: harness)
                    HStack(spacing: 10) {
                        tile(run.okCount, "Passed")
                        tile(run.flagCount, "Flagged")
                        tile(run.problemCount, "Problem")
                    }
                    if run.notCheckedCount > 0 {
                        Text("\(run.notCheckedCount) not tested. Results so far are saved; finish them in a later run.")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.nameText)
                    }
                    plugList
                    ContinuityTable(rows: rows)
                    if !run.elsewhere.isEmpty {
                        Text("Continues on another harness")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Palette.nameText)
                        ForEach(run.elsewhere, id: \.self) { e in
                            Text("\(e.pin.plugTitle) pin \(e.pin.number) → \(e.harnesses.joined(separator: ", "))")
                                .font(.system(size: 14))
                                .foregroundStyle(Palette.chipText)
                        }
                    }
                }
                Text(footer)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.nameText)
                if !run.checks.isEmpty {
                    Button(action: onClose) {
                        Text("Back to the harness")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Palette.amberText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.amber))
                    }
                    .buttonStyle(.plain)
                    Button("Test again", action: onAgain)
                        .font(.system(size: 16, weight: .semibold))
                        .tint(Palette.amberInk)
                        .frame(maxWidth: .infinity)
                } else {
                    Button("Close", action: onClose)
                        .font(.system(size: 16, weight: .semibold))
                        .tint(Palette.amberInk)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(22)
        }
        .background(Palette.sheetBg.ignoresSafeArea())
    }

    private var footer: String {
        var parts: [String] = []
        if metered {
            if let leads, leads > 0 { parts.append("Leads zeroed at \(MeterFormat.ohms(leads)).") } else { parts.append("Leads not zeroed.") }
            if let limit { parts.append("Plain-wire limit \(MeterFormat.ohms(limit)).") }
        }
        if !run.checks.isEmpty {
            parts.append("Saved to each pin: ohms, result and date. Shows on the plug sheet and in exports.")
        }
        return parts.joined(separator: " ")
    }

    private var plugList: some View {
        let ids = Set(run.checks.flatMap { [$0.a.plugID, $0.b.plugID] })
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(harness.connectors.filter { ids.contains($0.id) }) { c in
                let s = Continuity.status(of: c)
                HStack(spacing: 10) {
                    Image(systemName: c.locked != nil ? "lock.fill" : "lock.open")
                        .foregroundStyle(c.locked != nil ? Palette.okGreen : Palette.nameText)
                        .frame(width: 18)
                    Text(c.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                    Spacer()
                    Text(c.locked != nil ? (lockedNow.contains(c.id) ? "Locked now" : "Locked")
                         : "\(s.left) of \(s.total) pins left")
                        .font(.system(size: 13)).foregroundStyle(Palette.nameText)
                }
                .padding(.vertical, 8)
                Divider()
            }
        }
    }

    private var rows: [ContinuityRow] {
        run.checks.enumerated().map { i, c in
            ContinuityRow(check: c, result: run.result(for: i), part: Continuity.part(for: c, in: harness))
        }
    }

    private func tile(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.system(size: 26, weight: .bold)).foregroundStyle(Palette.text)
            Text(label).font(.system(size: 13)).foregroundStyle(Palette.nameText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.field))
    }
}

/// "Continuity tested · date", or how many wired pins are left.
struct ContinuityStatusBox: View {
    let harness: Harness

    var body: some View {
        let s = Continuity.status(of: harness)
        let date = Continuity.testedDate(of: harness)
        VStack(alignment: .leading, spacing: 3) {
            if let date {
                Text("Continuity tested · \(Continuity.display(date))")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.okGreen)
                Text("Every wired pin passed, has a marked part, or goes off canvas.")
                    .font(.system(size: 13)).foregroundStyle(Palette.nameText)
            } else {
                Text("Not continuity tested")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("\(s.left) of \(s.total) wired pins on \(harness.title) still to pass.")
                    .font(.system(size: 13)).foregroundStyle(Palette.nameText)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.field))
    }
}

struct ContinuityRow: Identifiable {
    var id: String { check.id }
    let check: TestCheck
    let result: CheckResult?
    let part: WirePart?

    var wire: String {
        check.isOff
            ? "\(check.a.plugTitle) \(check.a.number) → off canvas"
            : "\(check.a.plugTitle) \(check.a.number) → \(check.b.plugTitle) \(check.b.number)"
    }

    var ohms: String { result?.ohms.map { MeterFormat.ohms($0) } ?? "—" }

    var label: String {
        guard let r = result else { return "Not tested" }
        switch r.result {
        case .pass: return part.map { "Passed · \($0.summary)" } ?? "Passed"
        case .flag: return "Flagged · Low"
        case .problem: return "Problem"
        case .part: return part.map { "\($0.kind.label) · not testable" } ?? "Part · not testable"
        case .off: return "Off canvas · accepted"
        }
    }
}

struct ContinuityTable: View {
    let rows: [ContinuityRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { r in
                HStack(alignment: .firstTextBaseline) {
                    Text(r.wire).font(.system(size: 14)).foregroundStyle(Palette.text)
                    Spacer()
                    Text(r.ohms).font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(Palette.text)
                    Text(r.label)
                        .font(.system(size: 13))
                        .foregroundStyle(r.result?.result == .flag || r.result?.result == .problem ? Palette.warnStrong : Palette.nameText)
                        .frame(width: 130, alignment: .trailing)
                }
                .padding(.vertical, 7)
                Divider()
            }
        }
    }
}
