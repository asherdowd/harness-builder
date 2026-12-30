//
//  PlugSheet.swift
//  Harness Builder
//
//  The bottom sheet for one plug: numbered pinout, wire list, component link
//  cards, and the bar: Edit · Test plug · Connect… · ⋯ (Remove). (Moving a plug along the
//  trunk is on the canvas.)
//  Tapping a wire selects it; Edit then opens the wizard on that pin.
//

import SwiftUI

struct PlugSheet: View {
    let store: HarnessStore
    let plugID: String
    /// The selected wire (0-based), owned by the main screen so the canvas can outline where it goes.
    @Binding var selectedPin: Int?
    /// Changes when a jump lands on a wire in this sheet: center it and flash it.
    var jumpTick: Int = 0
    /// Open another plug (switches to its harness tab and selects it), on a pin (1-based) when given.
    let onJump: (PlugRef, Int?) -> Void
    /// The plug was removed.
    let onRemoved: () -> Void
    /// Open the wizard to edit this plug, on the selected pin (0-based) if there is one.
    let onEdit: (Connector, Int?) -> Void
    /// Open the link picker for this (component) plug.
    let onLink: (Connector) -> Void
    /// Open Connect wires for this plug.
    var onConnect: ((Connector) -> Void)? = nil
    /// Start a test run of this plug's wires.
    var onTest: ((Connector) -> Void)? = nil

    @State private var confirmRemove = false
    @State private var confirmUnlock = false
    /// What to open once a locked plug is unlocked.
    @State private var afterUnlock: AfterUnlock = .edit
    private enum AfterUnlock { case edit, connect }
    @State private var partEdit: PartEdit?

    /// Marking a part between the selected pin and another pin on the same harness.
    private struct PartEdit: Identifiable {
        let id = UUID()
        let harnessID: String
        let a: PinKey
        let b: PinKey
        let current: WirePart?
    }
    @State private var notesOpen = false
    @State private var editingNote = false
    @State private var noteText = ""
    /// The wire (0-based) flashing after a jump.
    @State private var flashPin: Int?

    var body: some View {
        Group {
            if let ref = store.plug(id: plugID) {
                content(ref)
            } else {
                Color.clear
            }
        }
        // Another plug was opened in this same sheet: start fresh. (The main
        // screen clears the selected wire when the plug changes, and sets it
        // again after a jump to a linked wire.)
        .onChange(of: plugID) { _, _ in
            notesOpen = false
            editingNote = false
        }
    }

    private func content(_ ref: PlugRef) -> some View {
        let c = ref.connector
        let target = store.linkTarget(of: c)
        let linkedFrom = store.linkedComponents(to: c.id)

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(c)

                    notesSection(c)

                    if ref.harness.kind == .component {
                        linkSection(c, target: target)
                    }
                    ForEach(linkedFrom) { other in
                        linkCard(label: "Linked component", ref: other, onJump: { onJump($0, nil) })
                    }

                    PinoutView(connector: c)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.bg))

                    wireList(c, target: target?.connector)

                    if let idx = selectedPin, let fp = c.flatPins.first(where: { $0.number == idx + 1 }) {
                        traceSection(c, fp)
                    }
                }
                .padding(16)
            }
            .onChange(of: jumpTick) { _, _ in
                guard let idx = selectedPin else { return }
                Task {
                    // Let the new plug's rows lay out before scrolling to one.
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.rowID(idx), anchor: .center) }
                    withAnimation(.easeOut(duration: 0.2)) { flashPin = idx }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    withAnimation(.easeOut(duration: 0.4)) { if flashPin == idx { flashPin = nil } }
                }
            }
        }
        // Edit · Test plug · ⋯ stay pinned at the bottom so a long wire list never hides them.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actions(c)
                .actionBarBackground()
        }
        .background(Palette.sheetBg)
        .confirmationDialog("Remove this plug?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                store.removePlug(id: c.id)
                onRemoved()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $partEdit) { e in
            VStack(spacing: 0) {
                PartSheet(reading: e.current?.ohms, onSave: { p in
                    var part = p
                    part.a = e.a
                    part.b = e.b
                    store.setPart(part, between: e.a, e.b, harnessID: e.harnessID)
                    partEdit = nil
                }, onCancel: { partEdit = nil })
                if e.current != nil {
                    Button("Remove the part", role: .destructive) {
                        store.setPart(nil, between: e.a, e.b, harnessID: e.harnessID)
                        partEdit = nil
                    }
                    .padding(.bottom, 16)
                }
            }
            .presentationDetents([.large])
        }
        .alert("Unlock \(c.title)?", isPresented: $confirmUnlock) {
            Button("Cancel", role: .cancel) {}
            Button(afterUnlock == .connect ? "Unlock and connect" : "Unlock and edit") {
                store.unlockPlug(id: c.id)
                if afterUnlock == .connect { onConnect?(c) } else { onEdit(c, selectedPin) }
            }
        } message: {
            Text("\(c.title) passed a full continuity test on \(Continuity.display(c.locked ?? "")). You can still make changes. Any wire you change loses its continuity mark at both ends, and the plug locks again when it passes a new test.")
        }
    }

    // MARK: pieces

    private func header(_ c: Connector) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(c.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.text)
                Spacer()
            }
            Text("\(pinCountText(c.pinCount)) · \(c.wiredCount) wired · \(c.spareCount) spare")
                .font(.system(size: 13))
                .foregroundStyle(Palette.nameText)
            continuityLine(c)
        }
    }

    /// "Continuity tested · date" with a lock, or how many wired pins are left.
    @ViewBuilder
    private func continuityLine(_ c: Connector) -> some View {
        let st = Continuity.status(of: c)
        if let locked = c.locked {
            Button {
                afterUnlock = .edit
                confirmUnlock = true
            } label: {
                Label("Continuity tested · \(Continuity.display(locked))", systemImage: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.okGreen)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Unlocks the plug for editing")
        } else if st.total > 0, st.done > 0 {
            Label("Continuity: \(st.done) of \(st.total) pins", systemImage: "lock.open")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.chipText)
        }
    }

    /// Component plugs: shows what the plug is linked to and lets you change it.
    private func linkSection(_ c: Connector, target: PlugRef?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let target {
                linkCard(label: "Linked to", ref: target, onJump: { onJump($0, nil) })
            } else {
                Text("Not linked yet. Link it to the plug on another harness that it connects to.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.nameText)
            }
            HStack(spacing: 8) {
                Button(target == nil ? "Link to a plug" : "Change link") { onLink(c) }
                if target != nil {
                    Button("Unlink") { store.setLink(from: c.id, to: nil) }
                }
            }
            .buttonStyle(.bordered)
            .tint(Palette.amberInk)
        }
    }

    /// Notes: collapsed by default; always there so a first note can be added.
    private func notesSection(_ c: Connector) -> some View {
        let text = c.description ?? ""
        let firstLine = text.split(separator: "\n").first.map(String.init) ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { notesOpen.toggle() }
                if !notesOpen { editingNote = false }
            } label: {
                HStack(spacing: 8) {
                    Text("Notes")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.chipText)
                    if !notesOpen, !firstLine.isEmpty {
                        Text(firstLine)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.nameText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: notesOpen ? "chevron.up" : "chevron.down")
                        .foregroundStyle(Palette.nameText)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if notesOpen {
                VStack(alignment: .leading, spacing: 10) {
                    if editingNote {
                        TextEditor(text: $noteText)
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(Palette.text)
                            .frame(minHeight: 120)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.field))
                        HStack {
                            Button("Cancel") { editingNote = false }
                            Spacer()
                            Button("Save") {
                                let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                                store.updatePlug(id: c.id) { $0.description = trimmed.isEmpty ? nil : trimmed }
                                editingNote = false
                            }
                            .fontWeight(.bold)
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.amberInk)
                    } else {
                        if text.isEmpty {
                            Text("No notes yet.")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.nameText)
                        } else {
                            Text(text)
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.chipText)
                                .textSelection(.enabled)
                        }
                        Button(text.isEmpty ? "Add a note" : "Edit note") {
                            noteText = text
                            editingNote = true
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.amberInk)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
    }

    /// Where the selected wire goes: same wire, same job, or the whole plug.
    private func traceSection(_ c: Connector, _ fp: FlatPin) -> some View {
        let links = WireTrace.links(for: fp, in: c, harnesses: store.harnesses)
        let same = links.filter { $0.precise && $0.same }
        let job = links.filter { $0.precise && !$0.same }
        let whole = links.filter { !$0.precise }
        return VStack(alignment: .leading, spacing: 10) {
            if c.custom == true && (fp.pin.netId ?? "").isEmpty {
                hint("This wire isn't connected to another plug yet. Tap Connect… below to join it.")
            }
            traceGroup("Same wire continues at", same, sub: "same wire")
            partRows(c, fp, same)
            traceGroup("Does the same job in", job, sub: "same job, other harness")
            traceGroup("This plug as a whole matches", whole, sub: "pins not mapped yet")
            if c.custom != true && links.isEmpty {
                hint("Nothing mapped for this wire yet.")
            }
        }
    }

    /// A resistor, diode or fuse between the selected pin and each other end on this harness.
    @ViewBuilder
    private func partRows(_ c: Connector, _ fp: FlatPin, _ same: [TraceLink]) -> some View {
        if let ref = store.plug(id: c.id) {
            let here = same.filter { $0.harnessID == ref.harness.id && $0.pinNumber != nil }
            ForEach(here) { l in
                let a = PinKey(plug: c.id, pin: fp.number), b = PinKey(plug: l.plugID, pin: l.pinNumber ?? 0)
                let part = ref.harness.parts?.first { $0.joins(a, b) }
                Button {
                    partEdit = PartEdit(harnessID: ref.harness.id, a: a, b: b, current: part)
                } label: {
                    Label(part.map { "\($0.summary) to \(l.plugTitle) pin \(l.pinNumber ?? 0)\($0.guess == true ? " · Guess" : "") · Change" }
                          ?? "Mark a part in the wire to \(l.plugTitle) pin \(l.pinNumber ?? 0)…",
                          systemImage: part == nil ? "plus.circle" : "bolt.horizontal")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.amberInk)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Palette.nameText)
    }

    @ViewBuilder
    private func traceGroup(_ title: String, _ items: [TraceLink], sub: String) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.amberInk)
                ForEach(items) { l in
                    Button {
                        if let ref = store.plug(id: l.plugID) { onJump(ref, l.pinNumber) }
                    } label: {
                        HStack(spacing: 10) {
                            if l.color != nil { ColorSwatch(code: l.color, width: 26, height: 20) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.plugTitle + (l.pinNumber.map { " · pin \($0)" } ?? ""))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Palette.text)
                                Text("\(l.harnessTitle), \(sub)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.nameText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.nameText)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func linkCard(label: String, ref: PlugRef, onJump: @escaping (PlugRef) -> Void) -> some View {
        Button {
            onJump(ref)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.amberInk)
                    Text(ref.connector.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    Text(ref.harness.tabLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.nameText)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.nameText)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
        }
        .buttonStyle(.plain)
    }

    private func wireList(_ c: Connector, target: Connector?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("WIRES")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Palette.nameText)
                .padding(.bottom, 6)
            ForEach(c.flatPins, id: \.number) { fp in
                wireRow(fp, target: target, linked: sameWireLinked(fp, in: c))
                    .contentShape(Rectangle())
                    .background(flashPin == fp.number - 1 ? Palette.amberInk.opacity(0.4)
                                : selectedPin == fp.number - 1 ? Palette.amberInk.opacity(0.14) : Color.clear)
                    .id(Self.rowID(fp.number - 1))
                    .onTapGesture {
                        guard fp.pin.populated else { return }
                        selectedPin = selectedPin == fp.number - 1 ? nil : fp.number - 1
                    }
                Divider().overlay(Palette.rowDivider)
            }
        }
    }

    static func rowID(_ index: Int) -> String { "wire-\(index)" }

    /// True when another pin is on the same wire as this one (what "Same wire continues at" lists).
    private func sameWireLinked(_ fp: FlatPin, in c: Connector) -> Bool {
        guard fp.pin.populated else { return false }
        return WireTrace.links(for: fp, in: c, harnesses: store.harnesses).contains { $0.precise && $0.same }
    }

    private func wireRow(_ fp: FlatPin, target: Connector?, linked: Bool) -> some View {
        let p = fp.pin
        return HStack(spacing: 10) {
            Text("\(fp.number)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.idText)
                .frame(width: 22, alignment: .leading)
            if p.populated {
                ColorSwatch(code: p.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.guess ?? "Not labeled")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.text)
                    Text(WireColor.label(p.color) + (p.gauge.map { " · \($0) AWG" } ?? "") + (p.confidence.map { " · \($0)" } ?? ""))
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.nameText)
                    if let t = p.test {
                        Text(Self.testLabel(t))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(t.isDone ? Palette.okGreen : Palette.warnStrong)
                    }
                }
                Spacer()
                if let target, let n = Self.matchPin(for: p, in: target) {
                    Text("goes to pin \(n)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.amberInk)
                }
                if linked {
                    Image(systemName: "link")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.linkOutline)
                        .accessibilityLabel("Linked to another pin")
                }
                if let role = WireRole(rawValue: p.role ?? "") {
                    RoleBadge(role: role, size: 20)
                }
            } else {
                Text("Empty")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.nameText)
                Spacer()
            }
        }
        .padding(.vertical, 9)
    }

    /// The plug's bar, where the main screen's bar sits: Edit · Test plug · Connect… · ⋯ (Remove).
    private func actions(_ c: Connector) -> some View {
        HStack(spacing: 8) {
            Button {
                afterUnlock = .edit
                if c.locked != nil { confirmUnlock = true } else { onEdit(c, selectedPin) }
            } label: {
                if c.locked != nil { Label("Edit", systemImage: "lock.fill") } else { Text("Edit") }
            }
            .buttonStyle(ActionBarButtonStyle(primary: true))
            if let onTest {
                Button("Test plug") { onTest(c) }
                    .buttonStyle(ActionBarButtonStyle())
            }
            if let onConnect {
                Button("Connect…") {
                    afterUnlock = .connect
                    if c.locked != nil { confirmUnlock = true } else { onConnect(c) }
                }
                .buttonStyle(ActionBarButtonStyle())
            }
            Menu {
                Button("Remove plug…", role: .destructive) {
                    confirmRemove = true
                }
            } label: {
                ActionBarMoreLabel()
            }
            .accessibilityLabel("More for this plug")
        }
    }

    /// "Continuity ✓ 0.30 Ω · Dec 29, 2026" and the like.
    static func testLabel(_ t: PinTest) -> String {
        let date = Continuity.display(t.date)
        let ohms = t.ohms.map { " " + MeterFormat.ohms($0) } ?? ""
        switch t.result {
        case .pass: return "Continuity ✓\(ohms) · \(date)"
        case .flag: return "Continuity flagged\(ohms.isEmpty ? " (no continuity)" : ohms) · \(date)"
        case .problem: return "Continuity problem\(ohms) · \(date)"
        case .part: return "Part in the wire, not testable · \(date)"
        case .off: return "Goes off canvas, accepted · \(date)"
        }
    }

    /// Placeholder rule for "goes to pin N": same netId, else same function text.
    static func matchPin(for pin: Pin, in target: Connector) -> Int? {
        if let net = pin.netId, !net.isEmpty,
           let m = target.flatPins.first(where: { $0.pin.populated && $0.pin.netId == net }) {
            return m.number
        }
        if let g = pin.guess, !g.isEmpty,
           let m = target.flatPins.first(where: { $0.pin.populated && $0.pin.guess == g }) {
            return m.number
        }
        return nil
    }
}
