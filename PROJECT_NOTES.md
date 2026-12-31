# Harness Builder — Project Notes

Context doc for picking this project back up — whether that's a future
Claude Code session, another chat, or you six months from now. The code
shows *what* exists; this covers *why*, and what's still ahead.

---

## What this is

A tool for visually mapping wiring harnesses and components (starting with
a real B20Z2/P75 Honda swap harness) — connector by connector, pin by pin,
with wire colors and confidence levels — so the pinout is easy to reference
while actually working on the car, and easy to trace across harnesses/ECUs
later.

> **There are now two apps in this repo.** The web app (this file's main
> subject, repo root) is the original. The **native SwiftUI iOS app** under
> `ios/` is now the primary product and is where active work happens. See
> "iOS app" below, and `ios/README.md` for the code layout and setup.

## Current state of the web app (checked against the code, December 2026)

The web app is on hold. No web feature work has been done since the iOS app
became the primary product.

**Built and working:**
- `HarnessCanvas` — renders a harness as a central trunk with connectors
  branching off in sequence, alternating sides, spaced evenly
- Distinct SVG silhouette per connector shape family (`src/components/shapes/`),
  modeled on real Sumitomo/Denso-style Honda connector references where
  verified — see "Shape accuracy" below
- Row/pin layout is data-driven (`rows` array per connector) with one
  inference rule layered on top: certain shape families have a known fixed
  row count for this era of Honda (see `FORCED_ROW_COUNT` in
  `src/lib/geometry.js`) and will re-chunk a flat pin list into the correct
  row layout even if the source data wasn't grouped that way
- Pins are drawn only as populated or empty. Wire color, function,
  confidence and wiring are not rendered in the web app
- Local persistence (`src/lib/projectStore.js`): projects are saved in the
  browser's `localStorage` under `harness-builder-projects`. On first run it
  seeds one project from the sample in `src/data/harness.js`. There is no
  cloud save or account
- Components: a project holds harness and ECU components. The canvas can add
  an ECU or harness, rename or delete a component (not the last one), and add
  a connector before or after an existing one (`src/lib/harnessEditor.js`)
- `ECU_TYPES` in `harnessEditor.js` holds two placeholder ECUs with made-up
  pin lists; an ECU component shows only a title on the canvas
- Nav shell: hamburger → drawer with Projects (Existing / New) and Settings
- `ExistingProjectsView` — lists the projects saved in `localStorage`
- `NewProjectView` — pick Harness or ECU, enter a name, vehicle and connector
  prefix; it creates a one-connector starter harness
  (`src/lib/wizardTemplates.js`). Choosing ECU creates the default sample
  harness, not an ECU
- `SettingsView` — rows exist (dark mode, export prefs, suggestion prefs)
  but none are wired to real behavior yet

**Not built yet:**
- The harness/ECU creation wizard itself (plug shape, rows, pin orientation
  entry; connector-type search/lookup with presets + live search fallback;
  ECU type selection + validation)
- Wire-color-coded pinout hover/click popups
- Cross-connector "trace this wire" highlighting
- Export, backup or import
- Any of the actual auth/database/hosting infrastructure below — only
  *planned*, not implemented

## Architecture decisions (and why)

Decided during planning, not yet built:

- **Frontend:** Vite + React (this codebase). Chosen over Next.js because
  this is a single-canvas tool, not a multi-page site — SSR/routing
  machinery buys nothing here, and Vite output wraps more cleanly in
  Capacitor later.
- **Hosting:** Vercel — static site + one serverless function.
- **Backend/data:** Supabase (Postgres + auth). Chosen over Firebase because
  the data is inherently relational (harnesses → connectors → rows → pins,
  eventually cross-linked into shared "nets"/signals for wire-tracing across
  components) — Postgres joins are a much more natural fit than a NoSQL
  document store for that.
- **Why a real backend at all (vs. local-only storage):** cross-device
  access matters for this use case specifically — the whole point is being
  able to reference a pinout on a phone while standing at the actual
  harness, possibly a different device than whatever built the project.
- **The one required serverless piece:** the connector/ECU lookup feature
  (search + suggest, described below) calls Claude with web search enabled.
  That call needs an API key, which can't live in client-side code once this
  is a real hosted app — hence one small `/api/lookup`-style serverless
  function to hold the key server-side.
- **Mobile (superseded):** this section originally planned Capacitor around
  the React app. That was replaced by a native SwiftUI iOS app (see "iOS
  app" below). The web app is secondary for now; the Supabase/Vercel plan
  above has not been built and is on hold.

## Shape accuracy — what's confirmed vs. inferred

A few connector shapes were originally drawn from generic web reference
photos of "common Honda connectors" rather than the actual harness in hand,
and at least one was **wrong** as a result (EH-13 / TPS was drawn as a flat
trapezoid based on a stock photo, when the real connector is round — fixed
after the person clarified against the physical part). Going forward:

- **Firsthand description always outranks outside research.** If a shape
  gets redrawn based on reference photos/lookups, it should be flagged as a
  hypothesis to confirm, never silently substituted for what was actually
  described.
- Full parsing rules for turning a raw spoken-style connector description
  into structured data live in **`harness-data-entry-rules.md`** (same repo
  root) — read that before writing any code that ingests new connector
  descriptions, or before "fixing" a shape based on external research.

## Data model note for later

The current `HARNESS.connectors` shape is fine for a single self-contained
harness, but it doesn't yet have a way to say "this pin on EH-06 and this
pin on the ECU are the same electrical wire." Tracing a wire across
harnesses/ECUs (a stated goal) will need a **net/signal** concept — a table
or field that groups pin IDs across different connector records under a
shared identifier — once we get to real persistence. Don't build this
speculatively; design it deliberately when cross-component wire tracing is
actually being built.

## iOS app

Native SwiftUI app in `ios/Harness Builder/` (Xcode 26, iPhone and iPad,
minimum iOS 17, bundle id `BagelBytez.Harness-Builder`, display name
"Harness Builder", category Utilities). Data is stored on the device only
(`state.json` in Application Support); there is no account or server.

**Built:** harness canvas (trunk, plug silhouettes, pan, pinch zoom, Fit all,
moving grid, tap to select, up/down move buttons on the selected plug);
plug sheet (pinout, wire list, notes, link cards, Edit and Remove, Edit
opens on the selected wire); add/edit plug wizard (shape, rows, up to 60
pins, per-pin color, stripe, function, wire type, gauge, role, confidence,
data-loss warnings); Add a harness (blank or from a template), harness menu
(rename, delete, export), plug-to-plug links for component harnesses; wire
tracing across harnesses with jump and zoom; joining wires with Connect wires (see #38 below; the wizard's "Connects to" is read only); light and dark appearance (System by default) with a Settings sheet; backup and restore through Files; CSV wire list and a print-friendly PDF/PNG; "Check this harness"; optional per-wire gauge (text
only) and role (hot, signal, ground) symbols; export to PDF or PNG with an
optional wire table; light, dark and tinted app icons.

**Build with AI (shipped in 1.0; issue #27 stays open for the parts below):**
an optional assistant that uses the user's own Anthropic key, stored in the
iOS Keychain (`KeychainStore`). Settings has the key, a key test and the
model choice (Haiku 5.5 by default, Sonnet 5.5 optional; `AIModels.swift`).
The assistant panel (`Views/AssistantPanel.swift`) is an edge tab on the main
screen, hidden until a key is added, with a one-time "Send this to
Anthropic?" notice. `AIChatSession` sends the open harness
(`AIContext.snapshot`) and recent messages to the Messages API straight from
the device (`AnthropicClient`, one `propose_changes` tool, not strict mode:
the API refused the schema as too complex).

The AI never edits data. It returns an `AIProposal`, a list of typed changes
(`add_plug`, `set_pin`, `connect`; no deletes). `ProposalEngine.preview`
checks it against the app's own rules (known shapes, colors, roles, gauges,
pin limits), works out the new state without applying it, lists every value
it would replace and every pin it would move off a wire, and adds the
"Check this harness" problems the proposal would introduce. A rejected
proposal goes back to the assistant once with the exact complaint. Pins it
fills are marked Guess (confidence Low). The review screen
(`Sheets/AIReviewSheet.swift`) has a tick-box gate. `HarnessStore.applyAI`
saves an undo snapshot first (`ai-undo.json`) and refuses a stale preview;
`undoAI` is only offered while the data is exactly as the AI left it, and an
Undo banner stays until dismissed.

**Plug from text (on branch `ios-plug-from-text`; builds in Xcode and all
341 unit tests pass as of 2026-12-03; manual checks K27 to K33 and the merge
still to do):** "Describe it instead" on the shape picker and "Describe
it" in the pin editor, shown only with a key. The user types what they see;
the assistant answers with its own `fill_plug` tool (`AI/PlugDescriber.swift`,
separate from the chat's `propose_changes`), and the prompt carries the
data-entry rules. `PlugDescriber.build` checks the answer and fills the
wizard draft; nothing is saved until the user taps Add or Save. Every pin it
fills is marked Guess. On a plug already in the wizard the layout stays, the
name changes only if the user asks, notes go in the plug's Notes, and any
value that would be replaced is listed with "Fill empty only" or "Replace
them too". One retry with the app's complaint, like the chat
(`AI/PlugDescribeSession.swift`, `Wizard/DescribePlugSheet.swift`). The draft
now carries notes (`PlugDraft.notes`).

**Retry with Sonnet (on branch `ios-retry-sonnet`, from `ios-plug-from-text`;
builds and its 12 new unit tests pass as of 2026-12-05; manual checks K43 and
K44 and the merge still to do):** when both of Haiku's answers are rejected
(chat: "couldn't turn that into changes"; Describe it: "didn't fit this
plug"), a "Try again with Sonnet 5.5" button sends the same request once with
Sonnet (`retryWithSonnet` in `AIChatSession` and `PlugDescribeSession`).
Settings don't change. No button on Sonnet, or for network, key or rate-limit
errors. The one failing test on this branch (PNG export of a big harness) is
fixed on `ios-wire-links`.

Still to build (issue #27): the test-run placeholder that steps pin by pin.

**Working rules for this project:** ask before adding any feature that was
not discussed; do not refactor unless discussed; check and report everywhere
a feature needs to go before writing it; show an HTML POC of significant UX
changes before writing Swift. The repo is public: never commit API keys.
Example data shipped in the app must not contain research notes, internal
reference codes or personal names (`ios/tools/clean_examples.py` cleans it).

**Planned after 1.0 (GitHub issues):** cut list and BOM (#13), wire
calculator (#14: AWG, resistance, round-trip voltage drop, thinnest gauge;
should match the look of the main builder and suit advanced hobbyists, not
only electrical engineers), continuity test sheet (#15). The calculator and
BOM need per-wire length and current, which the app doesn't store yet.

**Planned after 1.0:** Bluetooth multimeter support (issue #12): a small
driver layer, a "tested" record on a pin, a test mode that steps through a
plug pin by pin, and AI logging. Not in version 1. Any table built before
it (wire table, CSV, test sheet, BOM, calculator) should leave room for a
measured value: resistance, voltage, and when and how it was measured.
Meter: Pokit Pro, ordered 2026-12-06 (research, licensing and the list of
things to test on it are on #12). The driver is written by us from the protocol facts, with
no dokit code (GPL/LGPL); anything from pokit-watch (MIT) is credited in an
Acknowledgements screen. **Reminder for the owner:** when the meter is
bought, get Pokit's spec PDF (D0005250) and read its terms before building
from it. Test-run design and the later meter flow: `design/README.md`.

**Verification gap:** there is no Swift compiler in the Claude sandbox, so
every iOS change has to be built in Xcode on the Mac before it counts as
working.

**Linked wires (#28, #29; on branch `ios-wire-links`, stacked on
`ios-plug-from-text`; builds with Xcode 27.2 and all 352 unit tests pass as
of 2026-12-05 (Xcode's count; 361 with the test run on `ios-test-run`,
2026-12-06); manual checks and the merge still to do):**
- #28: in the plug sheet's wire list, a wire on the same wire as another pin
  (same net and net type, what "Same wire continues at" lists) shows a link
  icon. Tapping a destination under "Same wire continues at" opens that plug
  with the wire selected, scrolled to the middle and flashed for a second
  (`onJump` now carries the pin; `MainView` sets the selected pin and bumps
  `jumpTick`). Not in exports.
- #29: `Canvas/WirePaths.swift` works out routes (pin, under the plug, across
  to the wire's own lane in the trunk, along to the other pins; a wire that
  continues on another harness ends in a stub labeled with that harness).
  `WirePathLayer` draws them in real colors (stripe as dashes, outline for
  black and brown). A top-bar menu picks Off, Selected wire (the wire picked
  in a plug's wire list) or All linked wires (the picked one thicker, others
  faded); the choice is remembered (`wirePathMode`). Exports (PDF, PNG, SVG)
  draw all linked wires unless "Draw linked wires in their colors" is turned
  off in the export sheet.
- Test run (#27; on branch `ios-test-run`, from `ios-wire-links`; manual
  checks K45 to K51 and the merge still to do): "Test this plug" on the plug
  sheet and "Test this harness" in the harness menu open a full-screen run
  (`Views/TestRunView.swift`): safety warning, "Is the power off?"
  (`Sheets/TestSafetySheet.swift`), then one wire at a time. The canvas zooms
  to the wire, draws it in its color and pulses both pins; a small box names
  the pins; OK, Back, Problem, Exit; a summary at the end. Checks come from
  `Model/TestRun.swift`: each same-wire link once from its first pin, pins
  with no other end skipped, wires that continue on another harness listed.
  The screen stays awake.
- Continuity test with the Pokit Pro (#12 phase 1; branch `ios-meter`, from
  `ios-test-run`; mockup `design/poc/test-run-meter.html` approved
  2026-12-29; manual checks K52 to K66 still to do on a phone). After the
  power check: connect the meter, the switch to the middle (read live), zero
  the leads, or test without a meter. Per wire: continuity held for the hold
  time (0.5 / 1 / 2 s, Settings › Meter) fills a ring, then the app swaps to
  resistance, skips the first reading, takes the median of the next three,
  takes off the leads and passes (at or under the limit, 1 Ω default) or
  flags. Lift to move on. A flag sets the pin's confidence to Low and offers
  Test again now, Test at the end (a retest round after the last wire),
  There's a part in this wire… (resistor with expected Ω ± 10%, diode, or
  fuse/switch/relay; saved on the harness and used by later runs) or Problem.
  A wire with only one pin on this harness is an off-canvas step to accept.
  Results are saved on each pin (`Pin.test`: result, ohms, date, meter, and
  the confidence before a flag); results add up over runs. A plug locks
  (`Connector.locked`) once every wired pin is done; the harness reads
  "Continuity tested" once every plug has. Editing a locked plug asks to
  unlock first; any change to a pin's wiring (by hand or by the assistant)
  clears the marks on that wire at both ends and unlocks its plugs
  (`Model/Continuity.swift`, run from `HarnessStore.commit`). Exports: a
  Continuity column, a continuity table at the end of the PDF, CSV columns.
  Bluetooth: `Meter/PokitMeter.swift`, documented writes only (settings and
  Find); idle on connect and at the end. Readings every 50 ms: at 20–25 ms
  continuity never settles (tips apart read 15–24 with status 1, so the meter
  beeps nonstop and a real touch looks the same); found on the phone
  2026-12-30. The mode is sent again when the switch returns to the middle,
  and if no reading arrives for 1.5 s. Timing log in Settings in TestFlight
  and debug builds. Not built yet: the assistant recognizing parts you
  mention (planned for #36); showing the meter's battery and warning when
  it's low (#39; the connect screen only shows the voltage once).
- TestFlight 1.1 (4), uploaded 2026-12-31: 1.1 (3) plus wires drawn over
  the plugs and the wizard's old Connects to picker removed.
- TestFlight 1.1 (3), uploaded 2026-12-30 from `testflight-1.1`: 1.1 (2) plus
  the main screen layout (#37) and Connect wires (#38). 1.1 (2): 1.1 (1)
  plus the meter continuity test. (A 1.0 (2) upload made by mistake the same
  night should be expired in App Store Connect.)
- Main screen layout (#37; branch `ios-main-layout`, from `testflight-1.1`;
  mockup `design/poc/layout-and-connect.html` approved 2026-12-30). The
  harness tabs, ＋ New and the icon row are gone. Top: the harness name ▾
  with plug count and continuity under it (opens `HarnessListSheet`: search,
  Edit to rename and reorder, ＋ New harness) and Settings. Canvas corner:
  wires and wire types (one menu), Fit all (Fit all keeps plugs clear of the
  buttons). Bottom bar: + Plug · Test harness · ⋯ (the harness menu, which no
  longer has Test this harness). The plug sheet's pinned bar is Edit · Test
  plug · ⋯ (Remove plug…) in the same style, where the main bar sits. The bar
  steps aside while the assistant is open. Not built yet: Connect… (comes
  with #38), duplicating a plug. Manual checks K67 to K74 still to do.
- Connect wires (#38; branch `ios-connect-wires`, from `ios-main-layout`;
  same mockup). Connect… in the plug's bar opens `ConnectWiresSheet`: this
  plug's wires on the left, another plug's on the right (chips: this harness
  first, then others, with join counts; the most-joined plug first). Tap left,
  then right, to join; lines in the wire's color; Same color / Same job tags
  are highlights only. Unlink takes the tapped pin off its wire; the pins it
  was joined to keep theirs. Joining follows the old Connects to rule (the other
  pin's wire wins, then this pin's, then a new one) and warns when a pin
  leaves a wire other pins stay on. Locked plugs ask first; changes clear the
  wire's continuity marks. Changes save as you go; Cancel puts them back.
  Logic in `Model/ConnectWires.swift`, store `joinPins` / `unlinkPin`. The
  wizard's old Connects to picker was removed (owner, 2026-12-31): the pin
  editor lists where a wire goes, read only, and points to Connect….
  Manual checks K75 to K82 still to do.
- Wire paths drawn over the plug bodies (branch `ios-wires-over-plugs`,
  2026-12-31): since #29 the app drew wires under the plugs, so they vanished
  behind the body instead of running into the pin as in the approved mockup.
  Now: plug bodies, then wires, then the pins (and role badges) on top, on the
  canvas, in the test run and in PDF, PNG and SVG exports. Manual check K83.
- Fixed on this branch: PNG export is capped at 8192 pixels tall (was
  10000). `pngData()` returns nil above about 8192, so big harnesses with the
  wire table failed to export as PNG. This bug is also in 1.0 (build 1).

**Business direction (owner, 2026-12-06):** may charge in the future, with a
Pro version (paid features go through Apple's in-app purchase), and possibly
partner with Pokit later. Plan: move the privacy policy off this repo's
GitHub Pages (#31), update the Privacy Policy URL in App Store Connect, then
make the repo private. Once private, the name and commit-history clean-up
(#34) is less pressing; reconsider it before sharing code with a partner.

## Suggested next step

For the iOS app: version 1.0 (build 1) was submitted on 1 December 2026.
App Review asked for more information (guideline 2.1: a screen recording and
answers about purpose, setup and external services); those were added to the
App Review notes and the app was resubmitted the same day. On 4 December it
was rejected for a crash on launch, with no crash log; it doesn't reproduce on
an iPhone 16e (iOS 27.2, TestFlight build) or the iPadOS 27 simulator, and a
reply asking for the log was sent. Investigation notes and the resubmission
steps are in the Claude project doc `claude/app-store-review.md`. After
approval: merge `ios-plug-from-text` and `ios-wire-links` (plug from text,
#28, #29), then the rest of #27.

How work is done: code is built and tested by Claude Code on the Mac with
Xcode's tools (`xcrun mcpbridge`), followed from the iPhone with Remote
Control. Rules for every agent are in `CLAUDE.md`. For the web app: unchanged, and on hold (Supabase save/load was the
prerequisite for its creation wizard).
