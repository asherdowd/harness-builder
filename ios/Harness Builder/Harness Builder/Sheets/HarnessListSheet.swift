//
//  HarnessListSheet.swift
//  Harness Builder
//
//  The list of harnesses, opened from the harness name at the top of the main
//  screen. Tap one to open it; search when there are many; Edit to rename and
//  reorder; "＋ New harness" at the bottom.
//

import SwiftUI

struct HarnessListSheet: View {
    let store: HarnessStore
    let onClose: () -> Void
    /// Open the Add a harness sheet.
    let onNew: () -> Void

    @State private var query = ""
    @State private var editing = false
    @State private var renaming: Harness?
    @State private var newName = ""

    /// Harnesses whose name matches the search, in list order. Empty search shows all.
    static func filter(_ harnesses: [Harness], query: String) -> [Harness] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return harnesses }
        return harnesses.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.tabLabel.localizedCaseInsensitiveContains(q)
        }
    }

    /// The line under a harness name: plug count, then component or continuity status.
    static func detail(_ h: Harness) -> String {
        let plugs = h.connectors.count == 1 ? "1 plug" : "\(h.connectors.count) plugs"
        if h.kind == .component { return "\(plugs) · Component" }
        let st = Continuity.status(of: h)
        if let date = Continuity.testedDate(of: h) {
            return "\(plugs) · Continuity tested · \(Continuity.display(date))"
        }
        if st.total > 0, st.done > 0 {
            return "\(plugs) · Continuity: \(st.done) of \(st.total) pins"
        }
        return "\(plugs) · Not tested"
    }

    private var shown: [Harness] {
        editing ? store.harnesses : Self.filter(store.harnesses, query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Harnesses")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.text)
                Spacer()
                if store.harnesses.count > 0, !store.isBlank {
                    Button(editing ? "Done" : "Edit") {
                        withAnimation { editing.toggle() }
                        if editing { query = "" }
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .tint(Palette.amberInk)
                }
                if !editing {
                    Button("Close", action: onClose)
                        .font(.system(size: 15, weight: .semibold))
                        .tint(Palette.amberInk)
                        .padding(.leading, 8)
                }
            }

            if !editing && store.harnesses.count > 1 {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.nameText)
                    TextField("Search harnesses", text: $query)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Palette.text)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.nameText)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Palette.field))
            }

            List {
                ForEach(shown) { h in
                    row(h)
                        .listRowBackground(h.id == store.state.activeID && !editing ? Palette.amber.opacity(0.18) : Color.clear)
                        .listRowSeparatorTint(Palette.divider)
                }
                .onMove(perform: editing ? { store.moveHarnesses(fromOffsets: $0, toOffset: $1) } : nil)
                if shown.isEmpty {
                    Text("No harness matches \"\(query)\".")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.nameText)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(editing ? .active : .inactive))

            if !editing {
                Button(action: onNew) {
                    Text("＋ New harness")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.amberInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(Palette.amberInk.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                }
            }
        }
        .padding(16)
        .background(Palette.sheetBg)
        .alert("Rename harness", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Harness name", text: $newName)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if let h = renaming { store.renameHarness(id: h.id, to: newName) }
                renaming = nil
            }
        }
    }

    private func row(_ h: Harness) -> some View {
        Button {
            if editing {
                newName = h.title
                renaming = h
            } else {
                store.setActive(h.id)
                onClose()
            }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((h.kind == .component ? "◇ " : "") + h.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(Self.detail(h))
                        .font(.system(size: 12))
                        .foregroundStyle(Continuity.testedDate(of: h) != nil && h.kind != .component ? Palette.okGreen : Palette.nameText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if editing {
                    Image(systemName: "pencil")
                        .foregroundStyle(Palette.amberInk)
                        .accessibilityLabel("Rename")
                } else if h.id == store.state.activeID {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.amberInk)
                        .accessibilityLabel("Open now")
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
