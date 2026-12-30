//
//  TestSafetySheet.swift
//  Harness Builder
//
//  The two screens before every test run: the safety warning (with "I
//  understand") and "Is the power off?". Shown inside the test run's full
//  screen; nothing is saved.
//

import SwiftUI

struct TestSafetyWarning: View {
    let onContinue: () -> Void
    let onCancel: () -> Void

    @State private var understood = false

    private let points: [(String, String)] = [
        ("Power off.", "Disconnect the battery, or pull the fuse for the circuit, before checking continuity."),
        ("Never probe airbag wiring", "(SRS, usually yellow connectors). A meter can set an airbag off."),
        ("Never touch high-voltage wiring", "on hybrid or electric vehicles (orange cables)."),
        ("Continuity and resistance only.", "With a Pokit, the app sets the meter itself; keep its switch in the middle. Never leave a meter on current (A): across a live circuit it can blow its fuse or arc."),
        ("Don't bridge pins.", "Touch one pin at a time and keep the probe tip off its neighbors."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Palette.warnStrong)
                    .accessibilityHidden(true)
                Text("Before you test")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("Probing wiring can damage parts of the vehicle or hurt you if it's done on the wrong circuit.")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.chipText)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(points, id: \.0) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("•").foregroundStyle(Palette.nameText)
                            (Text(p.0).bold().foregroundStyle(Palette.text) + Text(" " + p.1).foregroundStyle(Palette.chipText))
                                .font(.system(size: 15))
                        }
                    }
                }
                Text("The app can't see whether a circuit is live. You're responsible for working safely.")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.chipText)
                Toggle(isOn: $understood) {
                    Text("I understand")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.text)
                }
                .tint(Palette.amberInk)
                .padding(.top, 4)
                Button(action: onContinue) {
                    Text("Continue")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(understood ? Palette.amberText : Palette.nameText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(RoundedRectangle(cornerRadius: 14).fill(understood ? Palette.amber : Palette.chipFill))
                }
                .buttonStyle(.plain)
                .disabled(!understood)
                Button("Cancel", action: onCancel)
                    .font(.system(size: 16, weight: .semibold))
                    .tint(Palette.amberInk)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
            .padding(22)
        }
        .background(Palette.sheetBg.ignoresSafeArea())
    }
}

struct TestPowerCheck: View {
    let harnessTitle: String
    let checkCount: Int
    let firstPlug: String?
    let onYes: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            BatteryIcon()
                .frame(width: 64, height: 48)
                .accessibilityLabel("12 volt battery")
            Text("Is the power off?")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Palette.text)
            (Text("Battery disconnected or the circuit's fuse pulled, for ") + Text(harnessTitle).bold() + Text("."))
                .font(.system(size: 15))
                .foregroundStyle(Palette.chipText)
            Text("\(checkCount == 1 ? "1 wire" : "\(checkCount) wires") to check\(firstPlug.map { ", plug \($0) first" } ?? "").")
                .font(.system(size: 15))
                .foregroundStyle(Palette.nameText)
            Spacer()
            Button(action: onYes) {
                Text("Yes, the power is off")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.amberText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.amber))
            }
            .buttonStyle(.plain)
            Button("Cancel", action: onCancel)
                .font(.system(size: 16, weight: .semibold))
                .tint(Palette.amberInk)
                .frame(maxWidth: .infinity)
        }
        .padding(22)
        .background(Palette.sheetBg.ignoresSafeArea())
    }
}

/// A 12 V car battery with + and - terminals.
struct BatteryIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 64, sy = size.height / 48
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * sx, y: y * sy, width: w * sx, height: h * sy)
            }
            ctx.fill(Path(roundedRect: r(11, 4, 10, 7), cornerRadius: 1.5 * sx), with: .color(Color(hex: 0xc9372c)))
            ctx.fill(Path(roundedRect: r(43, 4, 10, 7), cornerRadius: 1.5 * sx), with: .color(Palette.nameText))
            let body = Path(roundedRect: r(3, 10, 58, 34), cornerRadius: 5 * sx)
            ctx.fill(body, with: .color(Palette.chipFill))
            ctx.stroke(body, with: .color(Palette.pinFill), lineWidth: 2)
            var plus = Path()
            plus.move(to: CGPoint(x: 12 * sx, y: 21 * sy)); plus.addLine(to: CGPoint(x: 20 * sx, y: 21 * sy))
            plus.move(to: CGPoint(x: 16 * sx, y: 17 * sy)); plus.addLine(to: CGPoint(x: 16 * sx, y: 25 * sy))
            ctx.stroke(plus, with: .color(Color(hex: 0xc9372c)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            var minus = Path()
            minus.move(to: CGPoint(x: 44 * sx, y: 21 * sy)); minus.addLine(to: CGPoint(x: 52 * sx, y: 21 * sy))
            ctx.stroke(minus, with: .color(Palette.chipText), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            ctx.draw(Text("12V").font(.system(size: 10 * min(sx, sy), weight: .bold)).foregroundStyle(Palette.chipText),
                     at: CGPoint(x: 32 * sx, y: 34 * sy))
        }
    }
}
