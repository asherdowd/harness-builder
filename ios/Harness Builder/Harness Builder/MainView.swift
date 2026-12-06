//
//  MainView.swift
//  Harness Builder
//
//  The app's main screen: harness tabs and the canvas.
//  Tapping a plug opens the plug sheet; "+" adds a plug; "＋ New" adds a harness; "⋯" is the harness menu.
//

import SwiftUI

/// What the main screen's one bottom sheet is showing. All cases share an id,
/// so switching between them swaps the content instead of closing the sheet.
private enum ActiveSheet: Identifiable {
    case plug(String)
    case wizard(WizardRequest)
    case addHarness
    case harnessMenu
    case export
    case settings
    case checks
    case linkPicker(String)
    case aiReview(UUID)

    var id: String { "sheet" }
}

/// Sheets opened from the header, the tab row, or a component plug.
private enum Panel {
    case addHarness
    case harnessMenu
    case export
    case settings
    case checks
    case linkPicker(String)
    case aiReview(UUID)
}

private struct WizardRequest {
    var harnessID: String
    var editing: Connector?
    var startPin: Int?
    /// An unsaved draft to pick up where the user left off.
    var resume: SavedPlugDraft?
}

struct MainView: View {
    @State private var store = HarnessStore()
    @State private var selectedID: String?
    @State private var wizard: WizardRequest?
    @State private var panel: Panel?
    @State private var resumeOffer: SavedPlugDraft?
    @State private var showResumeOffer = false
    @State private var showRoles = false
    @State private var chat: AIChatSession?
    @State private var hasKey = false
    @State private var chatOpen = false
    /// Summary of the last applied assistant change; the Undo banner stays until dismissed.
    @State private var undoNote: String?
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @State private var fitTick = 0
    @State private var selectedPin: Int?
    /// Bumped when a jump lands on a wire, so the plug sheet centers and flashes it.
    @State private var jumpTick = 0
    @AppStorage(WirePathMode.storageKey) private var wireModeRaw = WirePathMode.off.rawValue
    @State private var focusID: String?
    @State private var focusTick = 0
    /// The test run on screen, and one waiting for the sheet to close first.
    @State private var testRun: TestRunRequest?
    @State private var pendingTest: TestRunRequest?

    /// Select a plug and bring it into view (above the plug sheet).
    private func select(_ id: String?) {
        if id != selectedID { selectedPin = nil }
        selectedID = id
        if let id {
            focusID = id
            focusTick += 1
        }
    }

    /// Closes the open sheet, then starts the test run full screen.
    private func startTest(_ req: TestRunRequest) {
        pendingTest = req
        panel = nil
        wizard = nil
        selectedID = nil
    }

    private var wireMode: WirePathMode { WirePathMode(rawValue: wireModeRaw) ?? .off }

    /// The selected wire's key, when the selected plug is on the open harness.
    private var wireFocus: String? {
        guard let id = selectedID, let idx = selectedPin, let ref = store.plug(id: id),
              ref.harness.id == store.active.id,
              let fp = ref.connector.flatPins.first(where: { $0.number == idx + 1 }) else { return nil }
        return WirePaths.key(for: fp.pin)
    }

    /// Plugs to outline on the canvas for the selected wire (or same-circuit plugs).
    private var linkedIDs: Set<String> {
        guard let id = selectedID, let ref = store.plug(id: id) else { return [] }
        return WireTrace.highlightIDs(selected: ref.connector, pinIndex: selectedPin,
                                      harnesses: store.harnesses, activeID: store.active.id)
    }

    private var activeSheet: Binding<ActiveSheet?> {
        Binding(
            get: {
                if let p = panel {
                    switch p {
                    case .addHarness: return .addHarness
                    case .harnessMenu: return .harnessMenu
                    case .export: return .export
                    case .settings: return .settings
                    case .checks: return .checks
                    case .linkPicker(let id): return .linkPicker(id)
                    case .aiReview(let id): return .aiReview(id)
                    }
                }
                if let w = wizard { return .wizard(w) }
                if let id = selectedID, store.plug(id: id) != nil { return .plug(id) }
                return nil
            },
            set: { newValue in
                guard newValue == nil else { return }
                if panel != nil { panel = nil }
                else if wizard != nil { wizard = nil }
                else { selectedID = nil }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                tabRow
                Divider().overlay(Palette.divider)
                header
            }
            .background(Palette.surface)
            Divider().overlay(Palette.divider)
            ZStack(alignment: .bottom) {
                HarnessCanvasView(harness: store.active, selectedID: selectedID,
                                  onSelect: { select($0) }, showRoles: showRoles,
                                  linkedIDs: linkedIDs, focusID: focusID, focusTick: focusTick,
                                  onMove: { id, delta in store.movePlug(id: id, by: delta) },
                                  fitTick: fitTick,
                                  wireMode: wireMode, wireFocus: wireFocus, harnesses: store.harnesses)
                if store.isBlank {
                    firstOpenCard
                }
                if let note = undoNote {
                    VStack {
                        undoBanner(note)
                        Spacer()
                    }
                }
                if hasKey, let chat {
                    AssistantPanel(session: chat, expanded: $chatOpen,
                                   onReview: { id in
                                       selectedID = nil
                                       panel = .aiReview(id)
                                   })
                }
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .preferredColorScheme(AppearanceMode.from(appearanceRaw).scheme)
        .task {
            refreshAssistant()
            if let draft = store.savedDraft() {
                resumeOffer = draft
                showResumeOffer = true
            }
        }
        .onChange(of: panel == nil) { _, closed in
            if closed { refreshAssistant() }
        }
        .onChange(of: activeSheet.wrappedValue != nil) { _, open in
            // Opening a plug, the wizard or any sheet puts the chat out of the way.
            if open { chatOpen = false }
        }
        .onChange(of: store.state.activeID) { _, id in
            // A proposal made for another harness no longer applies.
            chat?.harnessID = id
            chat?.dismissAllProposals()
        }
        .onChange(of: store.state.harnesses) { _, _ in
            if undoNote != nil, store.aiUndoRecord() == nil { undoNote = nil }
        }
        .alert("Resume your unsaved plug?", isPresented: $showResumeOffer) {
            Button("Resume") {
                guard let r = resumeOffer else { return }
                store.setActive(r.harnessID)
                selectedID = nil
                wizard = WizardRequest(harnessID: r.harnessID,
                                       editing: r.editingID.flatMap { store.plug(id: $0)?.connector },
                                       startPin: nil, resume: r)
            }
            Button("Discard", role: .destructive) { store.clearDraft() }
        } message: {
            let name = resumeOffer?.draft.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Text("You were in the middle of \(name.isEmpty ? "a plug" : "\"\(name)\""). Pick up where you left off, or discard it.")
        }
        .fullScreenCover(item: $testRun) { req in
            if let h = store.harnesses.first(where: { $0.id == req.harnessID }) {
                TestRunFlow(harness: h, harnesses: store.harnesses, scope: req.scope, onClose: { testRun = nil })
                    .preferredColorScheme(AppearanceMode.from(appearanceRaw).scheme)
            }
        }
        .sheet(item: activeSheet, onDismiss: {
            // A test run asked for from a sheet starts once the sheet is gone.
            if let req = pendingTest {
                pendingTest = nil
                testRun = req
            }
        }) { kind in
            switch kind {
            case .plug(let id):
                PlugSheet(store: store, plugID: id, selectedPin: $selectedPin, jumpTick: jumpTick,
                          onJump: { ref, pin in
                              store.setActive(ref.harness.id)
                              select(ref.connector.id)
                              // Land on the linked wire: selected, centered and flashed in the sheet.
                              if let pin {
                                  selectedPin = pin - 1
                                  jumpTick += 1
                              }
                          },
                          onRemoved: { selectedID = nil },
                          onEdit: { plug, pin in
                              wizard = WizardRequest(harnessID: store.active.id, editing: plug, startPin: pin)
                          },
                          onLink: { plug in panel = .linkPicker(plug.id) },
                          onTest: { plug in
                              guard let ref = store.plug(id: plug.id) else { return }
                              startTest(TestRunRequest(harnessID: ref.harness.id, scope: .plug(plug.id)))
                          })
                    .presentationDetents([.fraction(SheetHeight.plugStart), .large])
                    .presentationBackgroundInteraction(.enabled(upThrough: .fraction(SheetHeight.plugStart)))
                    .presentationBackground(Palette.sheetBg)
            case .wizard(let req):
                PlugWizard(store: store, harnessID: req.harnessID, editing: req.editing, startPin: req.startPin,
                           resumed: req.resume,
                           makeClient: hasKey ? Optional({ AnthropicClient.fromSettings() }) : nil,
                           onClose: { wizard = nil },
                           onSaved: { id in
                               selectedID = id
                               wizard = nil
                           })
                    .presentationDetents([.large])
                    .presentationBackground(Palette.sheetBg)
                    .pageSizedSheet()
            case .addHarness:
                AddHarnessSheet(store: store, onClose: {
                    selectedID = nil
                    panel = nil
                })
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Palette.sheetBg)
            case .harnessMenu:
                HarnessMenuSheet(store: store, harnessID: store.active.id, onClose: {
                    selectedID = nil
                    panel = nil
                }, onExport: { panel = .export }, onChecks: { panel = .checks },
                   onTest: { startTest(TestRunRequest(harnessID: store.active.id, scope: .harness)) })
                    .presentationDetents([.medium])
                    .presentationBackground(Palette.sheetBg)
            case .export:
                ExportSheet(store: store, onClose: { panel = nil })
                    .presentationDetents(SheetHeight.isPad ? [.large] : [.medium, .large])
                    .presentationBackground(Palette.sheetBg)
            case .checks:
                ChecksSheet(store: store,
                            onJump: { id in
                                panel = nil
                                select(id)
                            },
                            onClose: { panel = nil })
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Palette.sheetBg)
            case .settings:
                SettingsSheet(store: store, onClose: { panel = nil })
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Palette.sheetBg)
            case .linkPicker(let id):
                LinkPickerSheet(store: store, plugID: id, onClose: { panel = nil })
                    .presentationDetents([.large])
                    .presentationBackground(Palette.sheetBg)
            case .aiReview(let id):
                if let chat {
                    AIReviewSheet(store: store, session: chat, messageID: id,
                                  onClose: { panel = nil },
                                  onApplied: { undoNote = $0.isEmpty ? "Assistant changes applied" : $0 })
                        .presentationDetents([.medium, .large])
                        .presentationBackground(Palette.sheetBg)
                }
            }
        }
    }

    /// Shows or hides the assistant depending on whether a key is saved.
    private func refreshAssistant() {
        hasKey = KeychainStore().hasKey
        guard hasKey else {
            chat = nil
            chatOpen = false
            return
        }
        if chat == nil {
            chat = AIChatSession(store: store, harnessID: store.active.id, makeClient: {
                guard let key = KeychainStore().read() else { return nil }
                let model = AIModels.resolve(UserDefaults.standard.string(forKey: AIModels.storageKey) ?? AIModels.defaultID)
                return AnthropicClient(key: key, model: model)
            })
        }
    }

    private func undoBanner(_ note: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.amberInk)
            Text(note)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
            Spacer(minLength: 6)
            Button("Undo") {
                _ = store.undoAI()
                undoNote = nil
            }
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Palette.amberInk)
            Button {
                undoNote = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.nameText)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.sheetBg))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.cardStroke, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(store.active.title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            Spacer()
            Button {
                showRoles.toggle()
            } label: {
                Image(systemName: "plusminus.circle")
                    .foregroundStyle(showRoles ? Palette.amberText : Palette.chipText)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(showRoles ? Palette.amber : Palette.chipFill))
            }
            .accessibilityLabel("Show wire types")
            Menu {
                Picker("Wire paths", selection: $wireModeRaw) {
                    ForEach(WirePathMode.allCases, id: \.rawValue) { m in
                        Text(m.label).tag(m.rawValue)
                    }
                }
            } label: {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .foregroundStyle(wireMode == .off ? Palette.chipText : Palette.amberText)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(wireMode == .off ? Palette.chipFill : Palette.amber))
            }
            .accessibilityLabel("Wire paths")
            Button {
                fitTick += 1
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .foregroundStyle(Palette.chipText)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(Palette.chipFill))
            }
            .accessibilityLabel("Fit all")
            Button {
                selectedID = nil
                wizard = WizardRequest(harnessID: store.active.id, editing: nil, startPin: nil)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Palette.amberText)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(Palette.amber))
            }
            Button {
                selectedID = nil
                panel = .harnessMenu
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Palette.chipText)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(Palette.chipFill))
            }
            .accessibilityLabel("Harness menu")
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var tabRow: some View {
        // "＋ New" stays pinned at the right edge; only the harness tabs scroll.
        HStack(spacing: 8) {
            Button {
                selectedID = nil
                panel = .settings
            } label: {
                Image(systemName: "gearshape")
                    .foregroundStyle(Palette.chipText)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(Palette.chipFill))
            }
            .accessibilityLabel("Settings")
            .padding(.leading, 14)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.harnesses) { h in
                        let on = h.id == store.state.activeID
                        Button {
                            selectedID = nil
                            store.setActive(h.id)
                        } label: {
                            Text((h.kind == .component ? "◇ " : "") + h.tabLabel)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(on ? Palette.amberText : Palette.chipText)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(on ? Palette.amber : Palette.chipFill))
                        }
                    }
                }
            }
            Button {
                selectedID = nil
                panel = .addHarness
            } label: {
                Text("＋ New")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.amberInk)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .overlay(Capsule().stroke(Palette.amberInk.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            .padding(.trailing, 14)
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var firstOpenCard: some View {
        VStack {
            VStack(spacing: 10) {
                Text("Build a harness")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("Start with an example to see how a harness looks, then make it your own.")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.nameText)
                    .multilineTextAlignment(.center)
                Button {
                    wizard = WizardRequest(harnessID: store.active.id, editing: nil, startPin: nil)
                } label: {
                    Text("Add your first plug")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Palette.amberText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.amber))
                }
                .padding(.top, 6)
                Button {
                    selectedID = nil
                    store.loadExample()
                } label: {
                    Text("Try the example")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.chipText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.chipFill))
                }
            }
            .padding(22)
            .background(RoundedRectangle(cornerRadius: 20).fill(Palette.sheetBg))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Palette.cardStroke, lineWidth: 1))
            .padding(.horizontal, 24)
            .padding(.top, 70)
            Spacer()
        }
    }
}

#Preview {
    MainView()
}
