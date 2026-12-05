# Harness Builder

Two apps in one public repo:
- **iOS app (primary)**: SwiftUI, under `ios/`. Version 1.0 is in App Store review.
- **Web app (on hold)**: React + Vite, at the repo root (`src/`).

## Read first

1. `PROJECT_NOTES.md`: current state (built vs. not built), decisions and why, next steps.
2. `harness-data-entry-rules.md`: before writing code that turns a connector description into data, or before "correcting" a shape from outside research. Firsthand description always beats reference photos or lookups.
3. The code you're about to change. The docs describe intent; the code is the source of truth.

## How the owner wants to work (follow exactly)

- Ask before adding any feature or behavior that hasn't been discussed.
- Don't refactor unless it has been discussed.
- Before writing code for a feature, list every place in the project it needs to go and get a yes.
- Show an HTML proof of concept before any significant UX change.
- If the owner says "let's discuss first", discuss before changing code.
- Give step-by-step instructions in the order they'll be done, naming exact menus and buttons.
- Say plainly when code hasn't been built or tested.

## Git and GitHub

- No Claude or session attribution in commits, tags, releases, issues or PRs (`.claude/settings.json` turns off Claude Code's commit and PR lines).
- One branch per feature (e.g. `ios-plug-from-text`). Merge to `main` only when the owner says so; while a version is in App Store review, merge after approval so `main` matches what shipped.
- The repo is public: never commit API keys, personal names or research notes. Example data must not contain internal reference codes.
- Hand-offs between sessions and devices go through git, GitHub issues and `PROJECT_NOTES.md`. Keep those current; chat history doesn't carry over.

## iOS app

- Project: `ios/Harness Builder/Harness Builder.xcodeproj`, scheme `Harness Builder`. iOS 17 minimum, iPhone and iPad. Built with Xcode 27.2.
- Folders use Xcode's synchronized groups: new `.swift` files are picked up automatically; don't edit `project.pbxproj` to add them.
- Build and test: Cmd-U in Xcode. With Xcode's MCP tools available (`xcrun mcpbridge`), use them to build and run tests. From Terminal:
  `xcodebuild test -project "ios/Harness Builder/Harness Builder.xcodeproj" -scheme "Harness Builder" -destination "platform=iOS Simulator,name=<simulator>"` (list simulators with `xcrun simctl list devices available`).
- All tests must pass before a change is called done.
- Swift notes from past build errors:
  - The target uses main-actor isolation by default. Don't pass a main-actor function as a plain function value (`AnthropicClient.fromSettings`); wrap it in a closure (`{ AnthropicClient.fromSettings() }`).
  - Tests use Swift Testing (`@Test`, `#expect`). Pull values out before `#expect` rather than mixing `as?` and `??` inside it.
- When a feature changes, also update: `PROJECT_NOTES.md`, `ios/README.md` (file map), `ios/qa/manual-tests.json` (manual checks) and `ios/qa/README.md` (test list), and `docs/privacy.md` if anything new leaves the device.
- Every value the assistant fills is marked Guess (confidence Low). The assistant never saves without the user reviewing.

## Web app

- `npm install` (not `npm ci`: the lockfile is out of sync), `npm run dev`, `npm test`, `npm run build`.
- Check the implementation under `src/` before editing.
