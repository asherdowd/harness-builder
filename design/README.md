# Design: proofs of concept and decisions

HTML proofs of concept and the decisions made from them. The pages in `poc/` are standalone: open them in any browser (double-click, or Safari on the iPhone). They are mockups, not app code.

This folder is not under `docs/`, so GitHub Pages does not publish it.

## Proofs of concept

| Page | For | Made | Outcome |
| - | - | - | - |
| [`poc/plug-from-text-wizard.html`](poc/plug-from-text-wizard.html) | #27 plug from text | 2026-12-02 | Approved; built on `ios-plug-from-text` |
| [`poc/wire-paths-small.html`](poc/wire-paths-small.html) | #29 wire paths | 2026-12-02 | Design liked |
| [`poc/wire-paths-busy.html`](poc/wire-paths-busy.html) | #29, 12 plugs, about 24 links | 2026-12-02 | Design liked; fading added for All linked |
| [`poc/wire-paths-maxed.html`](poc/wire-paths-maxed.html) | #29, 444 pins, 222 links | 2026-12-02 | Selected wire holds up; All linked is texture only |
| [`poc/test-run.html`](poc/test-run.html) | #27 test run (later #15, #12) | 2026-12-06 | Approved (12 V battery icon on the power check) |
| [`poc/test-run-meter.html`](poc/test-run-meter.html) | #12 continuity test with the Pokit (phase 1) | 2026-12-29 | Approved; plugs lock at the end of a run; built on `ios-meter` |
| [`poc/layout-and-connect.html`](poc/layout-and-connect.html) | #37 main screen layout, #38 connect wires | 2026-12-30 | Approved direction ("looks cleaner"; connect view "good") |
| [`poc/check-fixes.html`](poc/check-fixes.html) | Check this harness: fix each issue in place | 2026-12-31 | Waiting for the owner |

## Decisions

### #27 Plug from text (built on `ios-plug-from-text`)
Decided:
- Scope now: plug from text only. The pin-by-pin test-run placeholder and retry with Sonnet come later.
- The answer fills the wizard; nothing is saved until the user taps Add or Save.
- Every pin it fills is marked Guess (confidence Low). No change to the confidence format.
- Works for new plugs and when editing. When editing, the layout stays, empty fields fill without asking, and values already set are listed with "Fill empty only" or "Replace them too".
- Notes are kept: location and identifying details go into the plug's Notes (the draft now carries notes).
- The plug is renamed only when the user asks.
- Its own `fill_plug` tool; the chat's `propose_changes` is unchanged.
- The prompt carries the data-entry rules (rows left to right, locking tab toward the viewer, top/bottom as row 1/row 2, explicit rows beat shape defaults, ask when unclear).

Changed from the mockup: the "would change values you already set" warning shows in the describe sheet, not on the editor screen.

### #27 Retry with Sonnet (built on `ios-retry-sonnet`)
Decided (2026-12-05, no mockup):
- After both of Haiku's answers are rejected, a "Try again with Sonnet 5.5" button appears under the failure message, in the chat and in Describe it.
- It sends the same request once with Sonnet. Settings stay on Haiku; the next message uses Haiku.
- No button when Sonnet is already picked, or for network, key or rate-limit errors.
- The button doesn't mention cost.

### #28 Link icon and jump to linked wire (built on `ios-wire-links`)
Decided:
- The icon shows for "same wire" links only (same net and net type), not "same job" matches.
- Plug sheet only; exports unchanged.
- Jumping from "Same wire continues at" opens the other plug with that wire selected, scrolled to the middle, and flashed for about a second. Whole-plug jumps select nothing.

### #29 Wire paths (built on `ios-wire-links`)
Decided:
- Modes: Off, Selected wire, All linked wires, from a menu in the top bar next to Fit all. The choice is remembered.
- In All linked, picking a wire makes it thicker and fades the rest.
- Wires that continue on another harness run to the bottom of the trunk and end in a stub labeled with that harness.
- Exports (PDF, PNG, SVG) draw linked wires, with a switch in the export sheet to leave them out (on by default).
- Real colors; stripes as dashes; black and brown get a light outline.

Made while building (open to change): the selected wire is picked from a plug's wire list, not by tapping pins on the canvas (pins are small on big plugs).

Open:
- Very busy harnesses: widen the trunk with the wire count, bundle wires in the trunk, or cap All linked.
- Performance with a couple of hundred two-tone paths on an older iPhone (QA check K42).
- "Same job" links: not drawn for now.
- Light-appearance colors for the outline.

### #27 Test run (mockup `poc/test-run.html` approved; built on `ios-test-run`)
Decided (2026-12-06):
- Purpose: check continuity as fast as possible while looking at the harness, not the phone.
- Before each run: a safety warning (power off, never probe airbag/SRS wiring, never touch hybrid/EV high-voltage wiring, continuity mode only, don't bridge pins, the app can't see whether a circuit is live) with "I understand", then "Is the power off?".
- Test mode is locked: only a small Exit. The canvas zooms to the wire, draws it in its real color (#29 drawing; others faded) and pulses both pins.
- One small rounded box: "EH-01 · pin 1 → EH-04 · pin 4" and the wire color. A large OK moves to the next wire; small Back and Problem.
- Each linked wire once, in plug order, pin 1 upward; pins with no other end are skipped.
- Nothing is saved in the first version; a summary lists problems at the end. Saving a tested mark per pin comes with #15 and #12.
- Starts from "Test this plug" on the plug sheet and "Test this harness" in the harness menu.
- Decided before building (2026-12-06): a wire joining three or more pins is checked from its first pin to each of the others; wires that continue on another harness are skipped and listed in the summary; the screen stays awake during a run; the warning shows before every run; test mode always draws the current wire whatever the wire-path menu says.

Later, with a meter (#12; first candidate Pokit):
- The app puts the meter in continuity mode itself (never current mode).
- A pin passes when continuity holds steady for 2 s (a setting: 1, 2 or 3 s); a ring fills around the box. Then a sound and a vibration, and the probes must read open (lifted) before the next wire counts. Auto-advance, no tap.
- A failing or open reading doesn't advance. OK stays as a fallback.
- Optional live-circuit check: a quick voltage reading first; above about 0.5 V, stop with "This circuit is live" and don't count the pin.
- Later option: a "check for shorts" pass that expects no continuity to neighboring pins (catches bridged pins and slipped probes).

## Filed as GitHub issues
These were logged in the Claude project's `claude/next-session-reminders.md` and are now issues:
- #30 Crash on launch rejection, 1.0 (1)
- #31 Host the privacy policy on the Sprightwise website
- #32 Bring in the Civic data files and decide what "working" means
- #33 Proposal (not decided): performance tests
- #34 Proposal (not decided): remove the personal name from the repo

Settled facts: Mac (Apple silicon) and Apple Vision Pro availability are off in App Store Connect.
