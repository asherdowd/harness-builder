//
//  DescribePlugSheet.swift
//  Harness Builder
//
//  "Describe it": type what the plug looks like and the assistant fills the
//  wizard. Opened from the shape picker (new plug) or the pin editor (pins
//  only, layout stays). If the answer would replace values already set, they
//  are listed and the user picks "Fill empty only" or "Replace them too".
//  Nothing is saved here; the user still checks the pins and taps Add or Save.
//

import SwiftUI

struct DescribePlugSheet: View {
    @State private var session: PlugDescribeSession
    /// Called with the filled draft and how many pins were filled.
    let onFill: (PlugDraft, Int) -> Void
    let onClose: () -> Void

    @State private var text = ""
    @FocusState private var typing: Bool
    @AppStorage(AssistantPanel.noticeKey) private var noticeAccepted = false
    @State private var showNotice = false

    init(mode: DescribeMode, draft: PlugDraft?, makeClient: @escaping () -> AnthropicClient?,
         onFill: @escaping (PlugDraft, Int) -> Void, onClose: @escaping () -> Void) {
        _session = State(initialValue: PlugDescribeSession(mode: mode, draft: draft, makeClient: makeClient))
        self.onFill = onFill
        self.onClose = onClose
    }

    private var isNew: Bool { session.mode == .newPlug }

    /// A result that would replace values already set, waiting for the user's choice.
    private var pendingReplace: DescribeResult? {
        if case .result(let r)? = session.outcome, !r.replacements.isEmpty { return r }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Cancel") { onClose() }
                    .font(.system(size: 14, weight: .semibold))
                    .tint(Palette.amberInk)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(isNew ? "Describe the plug" : "Describe the pins")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Palette.text)
                    Text(isNew
                         ? "Say the shape, how many pins, and each row's colors left to right with the locking tab toward you. Add where it is, too."
                         : "Say which pins to set. The layout stays as it is. Pins you already set aren't changed without asking.")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.nameText)

                    ForEach(Array(session.history.enumerated()), id: \.offset) { item in
                        bubble(item.element)
                    }

                    if let r = pendingReplace {
                        replaceCard(r)
                    } else {
                        input
                    }

                    if let err = session.errorText {
                        Text(err)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.warnText)
                    }

                    if session.canRetryWithSonnet && !session.busy {
                        Button("Try again with \(AIModels.sonnet.label)") {
                            Task { await session.retryWithSonnet() }
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.amberInk)
                    }

                    Text("What you type\(isNew ? "" : " and this plug's pins") go to Anthropic with your own key. Every pin it fills is marked Guess.")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.nameText)
                        .padding(.top, 4)
                }
                .padding(16)
            }
        }
        .background(Palette.sheetBg)
        .onAppear { typing = true }
        .onChange(of: session.outcome) { _, outcome in
            // Nothing to confirm: fill the wizard straight away.
            if case .result(let r)? = outcome, r.replacements.isEmpty {
                onFill(r.draft, r.filledPins)
            }
        }
        .alert("Send this to Anthropic?", isPresented: $showNotice) {
            Button("Continue") {
                noticeAccepted = true
                submit()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To fill the wizard, the app sends what you type\(isNew ? "" : " and the pins already on this plug") to Anthropic, using your own API key. Nothing else leaves your device, and nothing is saved until you check it and tap Save.")
        }
    }

    // MARK: pieces

    private func bubble(_ m: AIMessage) -> some View {
        let mine = m.role == .user
        return VStack(alignment: .leading, spacing: 2) {
            if !mine {
                Text("The assistant asks")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.amberInk)
            }
            Text(m.text)
                .font(.system(size: 14))
                .foregroundStyle(Palette.text)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(mine ? Palette.field : Palette.selectedFill))
    }

    private var input: some View {
        let blank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            TextField(session.question == nil
                      ? (isNew ? "e.g. Gray square 4-pin by the thermostat. Top row green/white, black…" : "e.g. Pin 3 is blue, pin 4 green")
                      : "Your answer",
                      text: $text, axis: .vertical)
                .lineLimit(3...8)
                .focused($typing)
                .font(.system(size: 15))
                .foregroundStyle(Palette.text)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.field))

            if session.busy {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Thinking…").font(.system(size: 14)).foregroundStyle(Palette.nameText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else {
                Button {
                    if noticeAccepted { submit() } else { showNotice = true }
                } label: {
                    Text(session.question != nil ? "Send answer" : (isNew ? "Fill the wizard" : "Fill the pins"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Palette.amberText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(blank ? Palette.chipFill : Palette.amber))
                }
                .buttonStyle(.plain)
                .disabled(blank)
            }
        }
    }

    private func replaceCard(_ r: DescribeResult) -> some View {
        let n = r.replacements.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.warnStrong)
                Text("This would change \(n) \(n == 1 ? "value" : "values") you already set")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.warnText)
            }
            ForEach(r.replacements) { rep in
                Text(rep.label)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.warnText)
            }
            HStack(spacing: 8) {
                Button("Fill empty only") { onFill(r.emptyOnly, countFilled(r.emptyOnly)) }
                    .buttonStyle(.bordered)
                Button("Replace them too") { onFill(r.draft, r.filledPins) }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.warnStrong)
            }
            .padding(.top, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.warnFill))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.warnStrong, lineWidth: 1.5))
    }

    /// Pins that changed between the wizard's draft and this one.
    private func countFilled(_ d: PlugDraft) -> Int {
        guard let before = session.draft else { return 0 }
        return zip(before.pins, d.pins).filter { $0 != $1 }.count
    }

    private func submit() {
        let sent = text
        text = ""
        Task { await session.send(sent) }
    }
}
