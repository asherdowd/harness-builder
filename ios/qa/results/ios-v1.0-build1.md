# Test results: ios-v1.0-build1

- Date: 2026-11-26 to 2026-11-30
- Version / build: 1.0 (1)
- Device: iPhone 13 Pro, plus iPad Pro 13-inch and iOS 17 simulators
- iOS: 26.6 (device)
- Bundle ID: BagelBytez.Harness-Builder
- Branch: ios-ai

## Unit tests

Xcode run of 2026-11-26: **316 tests in 24 suites, 0 failed**. The run was repeated and gave the same result. These runs predate the final iPad sheet-height change (`1201744`), which only changes presentation heights.

## Manual tests

**Result: 130 passed, 0 failed, 0 skipped, 0 not run** (of 130)

Notes:
- J2: sheets opened short on iPad. Fixed in `1201744` (plug sheet starts at 62% on iPad; Export opens full height on iPad) and rechecked.
- E4: repeated templates are always named "distributor". Naming to be discussed separately.
- K10: archive validated with warnings. The only warning was that from April 2027 uploads need the iOS 27 SDK (Xcode 27).
- K26: privacy manifest and encryption flag confirmed in the archive.

## All results

| ID | Test | Result | Note | Issue |
| --- | --- | --- | --- | --- |
| A1 | Fresh install first screen | pass |  |  |
| A2 | Try the example | pass |  |  |
| A3 | Add your first plug | pass |  |  |
| A4 | Saved across relaunch | pass |  |  |
| A5 | Works with no network | pass |  |  |
| B1 | Pan and pinch zoom | pass |  |  |
| B2 | Fit all | pass |  |  |
| B3 | Select a plug | pass |  |  |
| B4 | Canvas stays usable with the sheet open | pass |  |  |
| B5 | Move arrows | pass |  |  |
| B6 | Arrows never clip | pass |  |  |
| B7 | Tap empty canvas | pass | deselects the plug |  |
| B8 | Grid look | pass |  |  |
| B9 | Plug shapes | pass |  |  |
| C1 | Header and pinout | pass |  |  |
| C2 | Wire list rows | pass |  |  |
| C3 | Select a wire | pass |  |  |
| C4 | Edit and Remove stay visible | pass |  |  |
| C5 | Notes collapsed by default | pass |  |  |
| C6 | Add a note | pass |  |  |
| C7 | Edit a note | pass |  |  |
| C8 | Switching plugs starts fresh | pass |  |  |
| C9 | Remove a plug | pass |  |  |
| C10 | Sheet sizes | pass |  |  |
| C11 | Wired and spare counts | pass |  |  |
| D1 | Open the wizard | pass |  |  |
| D2 | Build a plug | pass |  |  |
| D3 | Two-tone wire | pass |  |  |
| D4 | Empty pins | pass |  |  |
| D5 | 60-pin plug | pass |  |  |
| D6 | Size limits | pass |  |  |
| D7 | Edit has the same fields | pass |  |  |
| D8 | Edit opens on the selected wire | pass |  |  |
| D9 | Data-loss warning | pass |  |  |
| D10 | Changing shape keeps pins in order | pass |  |  |
| D11 | Discard confirmation | pass |  |  |
| D12 | Imported layout survives a small edit | pass |  |  |
| D13 | Resume an unsaved plug | pass |  |  |
| E1 | New tab | pass |  |  |
| E2 | Create a blank harness | pass |  |  |
| E3 | Start from a template | pass |  |  |
| E4 | Repeat a template | pass | This passes however it names it distributor every time.  Lets discuss a better way to name this default. Naming of repeated templates to be discussed separately (not a release blocker). |  |
| E5 | Rename a harness | pass |  |  |
| E6 | Delete a harness warning | pass |  |  |
| E7 | Delete the only harness | pass |  |  |
| E8 | Export entry in the menu | pass |  |  |
| E9 | Switching tabs | pass |  |  |
| E10 | Check this harness | pass |  |  |
| E11 | Check finds nothing | pass |  |  |
| E12 | Wire disagreement checks | pass |  |  |
| F1 | Component harness | pass |  |  |
| F2 | Link picker | pass |  |  |
| F3 | Linked state | pass |  |  |
| F4 | Jump both ways | pass |  |  |
| F5 | Change link and Unlink | pass |  |  |
| F6 | No link on normal harnesses | pass |  |  |
| F7 | Delete the link target | pass |  |  |
| G1 | Same wire continues at | pass |  |  |
| G2 | Does the same job in | pass |  |  |
| G3 | Whole-plug match | pass |  |  |
| G4 | Connected plugs outlined | pass |  |  |
| G5 | Jump and zoom | pass |  |  |
| G6 | Wires you build (not connected) | pass |  |  |
| G7 | Empty pin | pass |  |  |
| G8 | Connect two wires you built | pass |  |  |
| G9 | Connection works from the other end | pass |  |  |
| G10 | Connect across harnesses | pass |  |  |
| G11 | Clear a connection | pass |  |  |
| G12 | Connect then cancel | pass |  |  |
| G13 | Moving a pin off its wire | pass |  |  |
| H1 | Set a gauge | pass |  |  |
| H2 | Gauge is optional | pass |  |  |
| H3 | Set a role | pass |  |  |
| H4 | Roles toggle defaults off | pass |  |  |
| H5 | Roles toggle on and off | pass |  |  |
| H6 | Roles are never guessed | pass |  |  |
| H7 | Roles in the export drawing | pass | shows symbols |  |
| I1 | Export sheet | pass |  |  |
| I2 | PDF of this harness | pass |  |  |
| I3 | PDF of all harnesses | pass |  |  |
| I4 | Table content | pass |  |  |
| I5 | PNG export | pass |  |  |
| I6 | Table off | pass |  |  |
| I7 | Large harness | pass |  |  |
| I8 | Print the PDF | pass |  |  |
| I9 | Dark background | pass |  |  |
| I10 | Nothing private in the export | pass |  |  |
| I11 | CSV wire list | pass |  |  |
| I12 | Print-friendly export | pass |  |  |
| I13 | SVG export | pass |  |  |
| J1 | iPad layout | pass |  |  |
| J2 | Sheet on iPad | pass | So when it appears I have to hold my mouse on the expand top portion to stretch it to full view as it appears partially collapsed. Not sure if thats by design. WIll post pic in chat. Sheets opened short on iPad; plug sheet start raised and Export opened full height in 1201744, rechecked: pass. |  |
| J3 | Landscape | pass |  |  |
| J4 | Wizard on iPad | pass |  |  |
| J5 | Export on iPad | pass |  |  |
| K1 | iOS 17 launch and screens | pass |  |  |
| K2 | Sheets on iOS 17 | pass |  |  |
| K3 | iOS 26 look | pass |  |  |
| K4 | Light icon | pass |  |  |
| K5 | Dark icon | pass |  |  |
| K6 | Tinted icon | pass |  |  |
| K7 | App name | pass |  |  |
| K8 | Appearance follows the phone | pass |  |  |
| K9 | Version and build numbers | pass |  |  |
| K10 | Archive and validate | pass | Validated with one warning: iOS 26 SDK notice (iOS 27 SDK required from April 2027) |  |
| K11 | Real device gestures | pass |  |  |
| K12 | Performance | pass |  |  |
| K13 | Settings opens | pass |  |  |
| K14 | Choose Light or Dark | pass |  |  |
| K15 | Light mode, every screen | pass |  |  |
| K16 | Dark mode unchanged | pass |  |  |
| K17 | Exports ignore the appearance | pass |  |  |
| K18 | Anthropic key in Settings | pass |  |  |
| K19 | Assistant tab only with a key | pass |  |  |
| K20 | Assistant collapses and expands | pass |  |  |
| K21 | Review and apply an assistant proposal | pass |  |  |
| K22 | Flagged proposals need a tick | pass |  |  |
| K23 | Undo an assistant change | pass |  |  |
| K24 | Not now and changing harness | pass |  |  |
| K25 | First-use notice before the first message | pass |  |  |
| K26 | Privacy manifest and encryption flag in the build | pass | PrivacyInfo.xcprivacy and encryption flag present in the archive |  |
| L1 | Every change survives relaunch | pass |  |  |
| L2 | Update over an older build | pass |  |  |
| L3 | Empty states | pass |  |  |
| L4 | Rapid taps | pass |  |  |
| L5 | Long names | pass |  |  |
| L6 | Special characters | pass |  |  |
| L7 | Back up | pass |  |  |
| L8 | Restore | pass |  |  |
| L9 | Restore the wrong file | pass |  |  |
