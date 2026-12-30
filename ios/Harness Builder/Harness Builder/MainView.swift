//
//  MainView.swift
//  Harness Builder
//
//  The app's main screen: the harness name (tap it for the harness list), the
//  canvas with its view buttons in the corner, and the bottom action bar
//  (+ Plug · Test harness · ⋯). Tapping a plug opens the plug sheet, whose own
//  bar has Edit · Test plug · Connect… · ⋯.
//

import SwiftUI

/// What the main screen's one bottom sheet is showing. All cases share an id,
/// so switching between them swaps the content instead of closing the sheet.
private enum ActiveSheet: Identifiable {
    case plug(String)
    case wizard(WizardRequest)
    case addHarness
    case harnessList
    case harnessMenu
    case export
    case settings
    case checks
    case linkPicker(String)
    case connect(String)
    case aiReview(UUID)

    var id: String { "sheet" }
}

/// Sheets opened from the top bar, the bottom bar, or a component plug.
private enum Panel {
    case addHarness
    case harnessList
    case harnessMenu
    case export
    case settings
    case checks
    case linkPicker(String)
    case connect(String)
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

    /// Closes the open sheet, then starts the test run full screen
    /// (straight away from the bottom bar, when no sheet is open).
    private func startTest(_ req: TestRunRequest) {
        guard activeSheet.wrappedValue != nil else {
            testRun = req
            return
        }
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
                    case .harnessList: return .harnessList
                    case .harnessMenu: return .harnessMenu
                    case .export: return .export
                    case .settings: return .settings
                    case .checks: return .checks
                    case .linkPicker(let id): return .linkPicker(id)
                    case .connect(let id): return .connect(id)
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
            topBar
                .background(Palette.surface)
            Divider().overlay(Palette.divider)
            ZStack(alignment: .bottom) {
                HarnessCanvasView(harness: store.active, selectedID: selectedID,
                                  onSelect: { select($0) }, showRoles: showRoles,
                                  linkedIDs: linkedIDs, focusID: focusID, focusTick: focusTick,
                                  onMove: { id, delta in store.movePlug(id: id, by: delta) },
                                  fitTick: fitTick, rightInset: 56,
                                  wireMode: wireMode, wireFocus: wireFocus, harnesses: store.harnesses)
                if store.isBlank {
                    firstOpenCard
                }
                canvasControls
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
            // The open chat takes the bottom of the screen, so the bar steps aside.
            if !chatOpen {
                bottomBar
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
            if store.harnesses.contains(where: { $0.id == req.harnessID }) {
                TestRunFlow(store: store, harnessID: req.harnessID, scope: req.scope, onClose: { testRun = nil })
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
                          onConnect: { plug in panel = .connect(plug.id) },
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
            case .harnessList:
                HarnessListSheet(store: store, onClose: { panel = nil }, onNew: { panel = .addHarness })
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Palette.sheetBg)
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
                }, onExport: { panel = .export }, onChecks: { panel = .checks })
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
            case .connect(let id):
                ConnectWiresSheet(store: store, plugID: id, onClose: { panel = nil })
                    .presentationDetents([.large])
                    .presentationBackground(Palette.sheetBg)
                    .interactiveDismissDisabled()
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

    /// The harness name (opens the harness list), its plug count and continuity, and Settings.
    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                selectedID = nil
                panel = .harnessList
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text((store.active.kind == .component ? "◇ " : "") + store.active.title)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Palette.amberInk)
                    }
                    Text(HarnessListSheet.detail(store.active))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.nameText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(store.active.title), harness list")
            Button {
                selectedID = nil
                panel = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.chipText)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
            }
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    /// The canvas corner: what you see only (wires and wire types, fit all).
    private var canvasControls: some View {
        let viewOn = wireMode != .off || showRoles
        return VStack(spacing: 6) {
            Menu {
                Picker("Wires", selection: $wireModeRaw) {
                    ForEach(WirePathMode.allCases, id: \.rawValue) { m in
                        Text(m.label).tag(m.rawValue)
                    }
                }
                Section("Show") {
                    Toggle("Wire types (hot, signal, ground)", isOn: $showRoles)
                }
            } label: {
                canvasButton("point.topleft.down.to.point.bottomright.curvepath", on: viewOn)
            }
            .accessibilityLabel("Wires and wire types")
            Button {
                fitTick += 1
            } label: {
                canvasButton("arrow.up.left.and.arrow.down.right", on: false)
            }
            .accessibilityLabel("Fit all")
        }
        .padding(.trailing, 10)
        .padding(.top, undoNote == nil ? 10 : 66)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private func canvasButton(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16))
            .foregroundStyle(on ? Palette.amberInk : Palette.chipText)
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.sheetBg.opacity(0.95)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Palette.amberInk : Palette.cardStroke, lineWidth: 1))
    }

    /// With nothing selected: + Plug · Test harness · ⋯ (the harness menu).
    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button {
                selectedID = nil
                wizard = WizardRequest(harnessID: store.active.id, editing: nil, startPin: nil)
            } label: {
                Label("Plug", systemImage: "plus")
            }
            .buttonStyle(ActionBarButtonStyle(primary: true))
            .accessibilityLabel("Add a plug")
            Button("Test harness") {
                startTest(TestRunRequest(harnessID: store.active.id, scope: .harness))
            }
            .buttonStyle(ActionBarButtonStyle())
            .disabled(store.active.connectors.isEmpty)
            Button {
                selectedID = nil
                panel = .harnessMenu
            } label: {
                ActionBarMoreLabel()
            }
            .accessibilityLabel("Harness menu")
        }
        .actionBarBackground()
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
