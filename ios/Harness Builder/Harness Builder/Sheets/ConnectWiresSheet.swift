//
//  ConnectWiresSheet.swift
//  Harness Builder
//
//  Connect wires: this plug's wires on the left, another plug's on the right.
//  Tap a wire on the left, then the wire it joins on the right; a line in the
//  wire's color shows each join. Chips switch the other plug (this harness's
//  plugs first). Right wires with the same color or the same job get a tag,
//  but nothing is joined until both pins are tapped. Opened from Connect… in
//  the plug's bar. Changes save as you go; Cancel puts everything back.
//

import SwiftUI

struct ConnectWiresSheet: View {
    let store: HarnessStore
    let plugID: String
    let onClose: () -> Void

    @State private var initial: AppState?
    @State private var otherID: String?
    /// The left pin picked to join (1-based).
    @State private var picked: Int?
    /// A joined right pin tapped on its own, to unlink.
    @State private var rightSel: Int?
    @State private var hint: String?
    @State private var pendingJoin: PendingJoin?
    @State private var confirmedLocked: Set<String> = []
    @State private var confirmCancel = false

    private struct PendingJoin: Identifiable {
        let id = UUID()
        let this: PinKey
        let other: PinKey
        let leftBehind: Int
        let unlocks: String?
    }

    private static let rowHeight: CGFloat = 52
    private static let rowGap: CGFloat = 6
    private static let gutter: CGFloat = 40

    private var me: Connector? { store.plug(id: plugID)?.connector }
    private var others: [ConnectWires.Other] { ConnectWires.others(for: plugID, in: store.harnesses) }
    private var other: ConnectWires.Other? {
        let list = others
        return list.first { $0.id == otherID } ?? ConnectWires.firstChoice(list)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let me {
                if let other {
                    chips(selected: other.id)
                    columns(me, other.plug)
                    footer(me, other.plug)
                } else {
                    Text("There are no other plugs to connect to yet. Add another plug first.")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.nameText)
                        .padding(20)
                    Spacer()
                }
            } else {
                Spacer()
            }
        }
        .background(Palette.sheetBg)
        .onAppear {
            if initial == nil { initial = store.state }
        }
        .alert(item: $pendingJoin) { j in
            Alert(title: Text(j.unlocks != nil ? "Unlock \(j.unlocks ?? "")?" : "Move this pin to the other wire?"),
                  message: Text(joinWarning(j)),
                  primaryButton: .default(Text("Join")) {
                      if let u = j.unlocks { confirmedLocked.insert(u) }
                      join(j.this, j.other)
                  },
                  secondaryButton: .cancel())
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) {
                if let initial { store.replaceState(initial) }
                onClose()
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("The wires you joined or unlinked here go back to how they were.")
        }
    }

    // MARK: pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button("Cancel") {
                    if let initial, initial != store.state { confirmCancel = true } else { onClose() }
                }
                Spacer()
                Text("Connect wires")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.text)
                Spacer()
                Button("Done", action: onClose)
                    .fontWeight(.bold)
            }
            .font(.system(size: 15, weight: .semibold))
            .tint(Palette.amberInk)
            if let me {
                Text("Tap a wire on \(me.title), then the wire it joins on the other plug.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.nameText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func chips(selected: String) -> some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(others) { o in
                    let on = o.id == selected
                    Button {
                        otherID = o.id
                        rightSel = nil
                        hint = nil
                    } label: {
                        HStack(spacing: 4) {
                            if o.plug.locked != nil {
                                Image(systemName: "lock.fill").font(.system(size: 10))
                            }
                            Text(o.plug.title).lineLimit(1)
                            if !o.sameHarness {
                                Text("· \(o.harnessTitle)").foregroundStyle(Palette.nameText).lineLimit(1)
                            }
                            if o.joined > 0 {
                                Text("\(o.joined)")
                                    .font(.system(size: 11, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Palette.linkOutline.opacity(0.25)))
                            }
                        }
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Palette.amberInk : Palette.chipText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(on ? Palette.selectedFill : Palette.field))
                        .overlay(Capsule().stroke(on ? Palette.amberInk : Palette.cardStroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .id(o.id)
                    .accessibilityLabel("\(o.plug.title)\(o.sameHarness ? "" : ", \(o.harnessTitle)"), \(o.joined) joined")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
    }

    private func columns(_ me: Connector, _ other: Connector) -> some View {
        let pairs = ConnectWires.joinedPairs(me, other)
        let leftJoined = Set(pairs.map(\.left))
        let rightJoined = Set(pairs.map(\.right))
        let pickedPin = picked.flatMap { n in me.flatPins.first { $0.number == n }?.pin }
        let rows = max(me.flatPins.count, other.flatPins.count)
        let pitch = Self.rowHeight + Self.rowGap
        return ScrollView {
            VStack(spacing: 4) {
                HStack {
                    Text(me.title.uppercased()).lineLimit(1)
                    Spacer()
                    Text(other.title.uppercased()).lineLimit(1)
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Palette.captionText)
                HStack(alignment: .top, spacing: 0) {
                    VStack(spacing: Self.rowGap) {
                        ForEach(me.flatPins, id: \.number) { fp in
                            pinRow(fp, right: false,
                                   selected: picked == fp.number,
                                   joined: leftJoined.contains(fp.number),
                                   suggestion: nil)
                                .onTapGesture { tapLeft(fp) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Canvas { ctx, size in
                        for p in pairs {
                            let y1 = CGFloat(p.left - 1) * pitch + Self.rowHeight / 2
                            let y2 = CGFloat(p.right - 1) * pitch + Self.rowHeight / 2
                            var path = Path()
                            path.move(to: CGPoint(x: 0, y: y1))
                            path.addCurve(to: CGPoint(x: size.width, y: y2),
                                          control1: CGPoint(x: size.width * 0.5, y: y1),
                                          control2: CGPoint(x: size.width * 0.5, y: y2))
                            let pin = me.flatPins.first { $0.number == p.left }?.pin
                            let hot = picked == p.left || rightSel == p.right
                            ctx.stroke(path, with: .color(lineColor(pin)), lineWidth: hot ? 5 : 3)
                        }
                    }
                    .frame(width: Self.gutter, height: CGFloat(rows) * pitch)
                    .allowsHitTesting(false)
                    VStack(spacing: Self.rowGap) {
                        ForEach(other.flatPins, id: \.number) { fp in
                            pinRow(fp, right: true,
                                   selected: rightSel == fp.number,
                                   joined: rightJoined.contains(fp.number),
                                   suggestion: pickedPin.flatMap { ConnectWires.suggestion(for: $0, fp.pin) })
                                .onTapGesture { tapRight(fp, me: me, other: other, pairs: pairs) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
    }

    private func pinRow(_ fp: FlatPin, right: Bool, selected: Bool, joined: Bool,
                        suggestion: ConnectWires.Suggestion?) -> some View {
        let p = fp.pin
        let number = HStack(spacing: 2) {
            if joined && right {
                Circle().fill(Palette.linkOutline).frame(width: 6, height: 6)
            }
            Text("\(fp.number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Palette.idText)
            if joined && !right {
                Circle().fill(Palette.linkOutline).frame(width: 6, height: 6)
            }
        }
        .frame(width: 26)
        let text = VStack(alignment: right ? .trailing : .leading, spacing: 1) {
            Text(p.populated ? (p.guess.flatMap { $0.isEmpty ? nil : $0 } ?? "Not labeled") : "Empty")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            if p.populated {
                Text(WireColor.label(p.color))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.nameText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: right ? .trailing : .leading)
        return HStack(spacing: 6) {
            if right {
                text
                if p.populated { ColorSwatch(code: p.color, width: 20, height: 14) }
                number
            } else {
                number
                if p.populated { ColorSwatch(code: p.color, width: 20, height: 14) }
                text
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.rowHeight)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Palette.selectedFill : Palette.field))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(selected ? Palette.amberInk : (suggestion != nil ? Palette.okGreen : Color.clear),
                        style: StrokeStyle(lineWidth: 1.5, dash: suggestion != nil && !selected ? [5, 3] : []))
        )
        .overlay(alignment: right ? .topLeading : .topTrailing) {
            if let s = suggestion {
                Text(s.label)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Palette.okGreen)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Palette.okFill))
                    .offset(x: right ? 8 : -8, y: -7)
            }
        }
        .opacity(p.populated ? 1 : 0.45)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(p.populated ? .isButton : [])
        .accessibilityHint(suggestion.map { "Suggested: \($0.label)" } ?? "")
    }

    private func footer(_ me: Connector, _ other: Connector) -> some View {
        let pairs = ConnectWires.joinedPairs(me, other)
        var text: String
        var unlink: PinKey?
        if let r = rightSel {
            text = "\(other.title) pin \(r) is joined to this plug. Unlink takes it off this wire."
            unlink = PinKey(plug: other.id, pin: r)
        } else if let l = picked {
            let to = pairs.filter { $0.left == l }.map(\.right)
            if to.isEmpty {
                text = "Now tap the wire pin \(l) joins on \(other.title)."
            } else {
                text = "Pin \(l) joins \(other.title) pin \(to.map(String.init).joined(separator: ", ")). Tap another wire to move it, or Unlink."
                unlink = PinKey(plug: me.id, pin: l)
            }
        } else {
            text = pairs.isEmpty ? "No wires joined to \(other.title) yet."
                : (pairs.count == 1 ? "1 wire joined to \(other.title)." : "\(pairs.count) wires joined to \(other.title).")
        }
        if let hint { text = hint }
        return HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Palette.nameText)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let unlink {
                Button("Unlink") {
                    store.unlinkPin(unlink)
                    picked = nil
                    rightSel = nil
                }
                .buttonStyle(ActionBarButtonStyle())
                .frame(width: 96)
            }
        }
        .actionBarBackground()
    }

    /// A join line takes the wire's main color; blue when the color isn't known.
    private func lineColor(_ pin: Pin?) -> Color {
        if let hex = WireColor.parse(pin?.color).first?.hex { return Color(hex: hex) }
        return Palette.linkOutline
    }

    // MARK: actions

    private func tapLeft(_ fp: FlatPin) {
        guard fp.pin.populated else { return }
        hint = nil
        rightSel = nil
        picked = picked == fp.number ? nil : fp.number
    }

    private func tapRight(_ fp: FlatPin, me: Connector, other: Connector, pairs: [(left: Int, right: Int)]) {
        guard fp.pin.populated else { return }
        hint = nil
        guard let l = picked else {
            if pairs.contains(where: { $0.right == fp.number }) {
                rightSel = rightSel == fp.number ? nil : fp.number
            } else {
                rightSel = nil
                hint = "Tap a wire on \(me.title) first."
            }
            return
        }
        if pairs.contains(where: { $0.left == l && $0.right == fp.number }) {
            picked = nil
            return
        }
        let this = PinKey(plug: me.id, pin: l)
        let that = PinKey(plug: other.id, pin: fp.number)
        let behind = ConnectWires.pinsLeftBehind(this: this, other: that, in: store.harnesses)
        let unlocks = other.locked != nil && !confirmedLocked.contains(other.id) ? other.id : nil
        if behind > 0 || unlocks != nil {
            pendingJoin = PendingJoin(this: this, other: that, leftBehind: behind,
                                      unlocks: unlocks.map { _ in other.title })
            return
        }
        join(this, that)
    }

    private func join(_ this: PinKey, _ other: PinKey) {
        store.joinPins(this: this, other: other)
        picked = nil
        rightSel = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func joinWarning(_ j: PendingJoin) -> String {
        var parts: [String] = []
        if let name = j.unlocks, let o = other?.plug {
            parts.append("\(name) passed a full continuity test on \(Continuity.display(o.locked ?? "")). Joining a wire to it unlocks it and clears that wire's continuity marks.")
        }
        if j.leftBehind > 0 {
            parts.append("Pin \(j.this.pin) is on a wire with \(j.leftBehind == 1 ? "1 other pin" : "\(j.leftBehind) other pins"). Joining moves it to this wire; \(j.leftBehind == 1 ? "that pin stays" : "those pins stay") on the old one.")
        }
        return parts.joined(separator: "\n\n")
    }
}
