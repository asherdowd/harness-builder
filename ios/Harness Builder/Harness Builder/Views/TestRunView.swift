//
//  TestRunView.swift
//  Harness Builder
//
//  The test run, shown full screen so the rest of the app is out of reach:
//  safety warning, "Is the power off?", then one wire at a time. The canvas
//  zooms to the wire and draws it in its color; one small box says where the
//  probes go; OK moves on. Ends with a summary. Nothing is saved. The screen
//  stays awake while it's open.
//

import SwiftUI
import UIKit

struct TestRunRequest: Identifiable {
    let id = UUID()
    let harnessID: String
    let scope: TestScope
}

struct TestRunFlow: View {
    let harness: Harness
    let harnesses: [Harness]
    let scope: TestScope
    let onClose: () -> Void

    private enum Phase { case warning, power, testing, done }

    @State private var phase: Phase = .warning
    @State private var run: TestRun

    init(harness: Harness, harnesses: [Harness], scope: TestScope, onClose: @escaping () -> Void) {
        self.harness = harness
        self.harnesses = harnesses
        self.scope = scope
        self.onClose = onClose
        _run = State(initialValue: TestRun(harness: harness, harnesses: harnesses, scope: scope))
    }

    var body: some View {
        Group {
            switch phase {
            case .warning:
                TestSafetyWarning(onContinue: { phase = run.checks.isEmpty ? .done : .power }, onCancel: onClose)
            case .power:
                TestPowerCheck(harnessTitle: harness.title, checkCount: run.checks.count,
                               firstPlug: run.checks.first?.a.plugTitle,
                               onYes: { phase = .testing }, onCancel: onClose)
            case .testing:
                testScreen
            case .done:
                TestRunSummary(run: run, onAgain: {
                    run = TestRun(harness: harness, harnesses: harnesses, scope: scope)
                    phase = .warning
                }, onClose: onClose)
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: test screen

    private var testScreen: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HarnessCanvasView(harness: harness, selectedID: nil, onSelect: { _ in },
                                  linkedIDs: run.current.map { [$0.a.plugID, $0.b.plugID] } ?? [],
                                  harnesses: harnesses, testCheck: run.current)
                VStack(spacing: 10) {
                    HStack {
                        Button {
                            run.stop()
                            phase = .done
                        } label: {
                            Label("Exit", systemImage: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Palette.chipText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Palette.chipFill.opacity(0.95)))
                        }
                        Spacer()
                        Text("\(min(run.index + 1, run.checks.count)) of \(run.checks.count)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.captionText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Palette.chipFill.opacity(0.95)))
                    }
                    if let c = run.current {
                        pinBox(c)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            bottomBar
        }
        .background(Palette.bg.ignoresSafeArea())
    }

    private func pinBox(_ c: TestCheck) -> some View {
        VStack(spacing: 2) {
            Text("\(c.a.plugTitle) · pin \(c.a.number)  →  \(c.b.plugTitle) · pin \(c.b.number)")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(WireColor.label(c.color))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.captionText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.sheetBg.opacity(0.95)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.cardStroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button("Back") { run.back() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.chipText)
                .frame(minWidth: 72)
                .padding(.vertical, 16)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
                .opacity(run.canGoBack ? 1 : 0.4)
                .disabled(!run.canGoBack)
            Button {
                record(.ok)
            } label: {
                Text("OK")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(Palette.amberText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Palette.amber))
            }
            .buttonStyle(.plain)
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

    private func record(_ r: TestResult) {
        run.record(r)
        if run.isFinished { phase = .done }
    }
}

// MARK: - summary

struct TestRunSummary: View {
    let run: TestRun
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
                         ? "No two pins on this harness share a wire, so there's nothing to check for continuity."
                         : "No pin on this plug shares a wire with another pin on this harness.")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.chipText)
                } else {
                    HStack(spacing: 10) {
                        tile(run.okCount, "OK")
                        tile(run.problemCount, "Problem")
                        tile(run.notCheckedCount, "Not checked")
                    }
                }
                if !run.problems.isEmpty {
                    Text("Problems")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.nameText)
                    ForEach(run.problems) { c in
                        Text("\(c.a.plugTitle) pin \(c.a.number) → \(c.b.plugTitle) pin \(c.b.number)")
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.text)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(Palette.warnStrong).frame(width: 3)
                            }
                    }
                }
                if !run.elsewhere.isEmpty {
                    Text("Continues on another harness, not checked")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.nameText)
                    ForEach(run.elsewhere, id: \.self) { e in
                        Text("\(e.pin.plugTitle) pin \(e.pin.number) → \(e.harnesses.joined(separator: ", "))")
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.chipText)
                    }
                }
                Text("Nothing is saved yet. Saving a tested mark on each pin comes later.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.nameText)
                if !run.checks.isEmpty {
                    Button(action: onAgain) {
                        Text("Test again")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Palette.amberText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.amber))
                    }
                    .buttonStyle(.plain)
                }
                Button("Close", action: onClose)
                    .font(.system(size: 16, weight: .semibold))
                    .tint(Palette.amberInk)
                    .frame(maxWidth: .infinity)
            }
            .padding(22)
        }
        .background(Palette.sheetBg.ignoresSafeArea())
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
