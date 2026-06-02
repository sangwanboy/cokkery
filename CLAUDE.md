# Agent instructions for this repo

This is the Cokkery iOS app. Before doing anything else, **read the entire `AGENTS_LOG.md` at the repo root.** It's the shared memory across every Claude Code session that has touched this project.

## What you MUST do every session

1. **At session start — read `AGENTS_LOG.md` top to bottom.** Don't restate its contents in chat; just use them as context. This includes the session log (so you know what was done before), Known errors (so you don't trip on the same issue), and Fixed errors (so you don't re-fix something).

2. **As you work, append to `AGENTS_LOG.md`.** Specifically:
   - Add a new entry under `## Session log` at the top of that section the **first time you make a change** in this session. Format: `### YYYY-MM-DD — <one-line summary>`. Include the model name (e.g. "Claude Opus 4.7, 1M").
   - Under your session entry, keep your **goal**, **what you did** (running list, append as you go — don't batch), and the **final todo list state**.
   - When you discover a bug you can't fix immediately, add it under `## Known errors`.
   - When you fix a bug — whether one from `Known errors` or one you found and fixed inline — **move it** (not copy it) to `## Fixed errors` with `**Fixed:** YYYY-MM-DD` and `**Fix:** ...`.
   - Update this same session entry over time rather than creating multiple entries per day. Multiple sessions on the same day → one entry per session (suffix with " (cont'd)" or a time if it helps).

3. **Don't delete old entries.** This file is durable history.

4. **Dates are absolute.** Convert anything relative the user says ("yesterday", "before the merge") to `YYYY-MM-DD` before writing it down.

5. **Be terse but specific.** Entries should be 2–6 lines, not paragraphs. Include file paths and line numbers where they help.

## Project-specific guardrails

- **iOS 26 ONLY.** This app targets iOS 26+ exclusively — `IPHONEOS_DEPLOYMENT_TARGET = 26.0` for every target (main app, widget extension, tests). User's iPhone runs iOS 26.x; iOS 25 / 18 / 17 are not supported. **Implication:** lean on iOS 26-native APIs freely: system `TabView { Tab(...) }`, `.glassEffect` / `GlassEffectContainer` / `glassEffectID`, `LiveActivityIntent` + `Button(intent:)`, `Gauge`, `.lineLimit(2, reservesSpace: true)`, `Text(timerInterval:countsDown:)`, `.presentationDetents`, `.scrollDismissesKeyboard`, etc. Do **NOT** add `@available(iOS 17, *)` guards or fallback code paths for older OSes — they're noise. When the Xcode wizard creates a new target, **always lower its deployment target to 26.0 immediately** (it defaults to the latest installed SDK, which may be 26.5+ and will refuse to load on a 26.4 device — this exact issue blocked the Live Activity for hours; see Fixed errors).
- **Brand is Cokkery.** Not SnapChef, not "Cookery". The Xcode target retains the original typo'd name "coockery app" — don't rename.
- **Fonts are bundled.** Fraunces + Inter as `.ttf` files in `coockery app/Resources/Fonts/`. PostScript names: `Fraunces72pt-Regular`, `Fraunces72pt-SemiBold`, `Fraunces72pt-Bold`, `Inter-Regular`, `Inter-Medium`, `Inter-SemiBold`, `Inter-Bold`. Use `AppFont.display(_:weight:)` / `AppFont.text(_:weight:)` — never `Font.system(...)` for display elements.
- **One accent only — terracotta `#D9663F`.** No purple, no gradients in chrome, no two-accent layouts. Semantic green/amber/red appear only on doneness verdicts and status pills.
- **This is an XcodeGen project — `project.yml` is the source of truth.** The `.xcodeproj` uses **explicit file references** (NOT a `PBXFileSystemSynchronizedRootGroup` — an older note claiming that was wrong and caused a "cannot find X in scope" build failure on 2026-06-02). A new `.swift` file is NOT auto-added: either run `xcodegen generate` (preferred — but xcodegen isn't installed and Homebrew is broken on this macOS beta, so currently unavailable), or manually add 4 entries to `project.pbxproj` (PBXBuildFile + PBXFileReference + group line + Sources-phase line, matching 24-hex IDs, anchored on a sibling file) AND mirror the file into `project.yml`. Test targets need `GENERATE_INFOPLIST_FILE = YES` to run.
- **No mock API mode.** It was removed entirely in an earlier session. `AppEnvironment` unconditionally uses `LiveClaudeAPIClient`. Live Gemini calls always require a Vertex SA in Keychain (bundled at `coockery app/Resources/Credentials/vertex-service-account.json` and auto-seeded on first launch). Do **NOT** re-introduce mock mode — if a screen needs a stub for tests, inject a fake client via a constructor param.
- **Widget extension target is `CookryExtension`** (folder `Cookry/`), bundle id `Atlas.coockery-app.Cookry`. Two files live in `coockery app/Models/` and are dual-membership into both targets via a `PBXFileSystemSynchronizedBuildFileExceptionSet` in `project.pbxproj`: `CookingTimerAttributes.swift` and `CookingLiveActivityIntents.swift`. Don't move these — the hack is fragile.
- **No third-party dependencies.** Pure Apple frameworks only. If you reach for a SPM package, stop and ask the user first.

## Git & GitHub

- **Remote:** `git@github.com:sangwanboy/cokkery.git` → **https://github.com/sangwanboy/cokkery** (Public). GitHub account is **sangwanboy** (Tushar Sangwan, tusharsangwan83@gmail.com). Repo created + first push on 2026-06-02 (initial commit `1d09ca1`, 105 files).
- **Auth = SSH, dedicated key.** Key at `~/.ssh/id_ed25519_cokkery` (no passphrase). This repo is pinned to it via `git config core.sshCommand "ssh -i ~/.ssh/id_ed25519_cokkery -o IdentitiesOnly=yes"`. There is **no GitHub MCP/API connector** installed (registry is empty) and **no cached HTTPS credential** — SSH is the only working push path. `gh` is not installed (Homebrew broken on this macOS beta).
- **Future pushes are one line, no setup needed:** `cd ~/CokkeryDev && git add -A && git commit -m "..." && git push`
- **Never commit secrets.** `.gitignore` blocks `**/Credentials/`, `*service-account*.json`, `*.pem`, `*.p8`, `*.p12`, `*.mobileprovision`, build artifacts. The Vertex service account lives ONLY in the device Keychain (entered via Settings), never in the repo. Run a secret scan before any first push to a new remote.
- **Adding SSH keys / changing GitHub account security settings is the USER's job** — automation (and the auto-mode classifier) will block the agent from doing it. Generate the key, hand the user the public key + the `settings/ssh/new` URL, let them click "Add SSH key".

## Workflows & subagents

- **Workflow agents must run on Sonnet.** When authoring any `Workflow` script, pass `{ model: 'sonnet' }` to every `agent()` call (and set `model: 'sonnet'` on each `meta.phases` entry that names a model). For named/pre-built workflows you don't author (e.g. `deep-research`), launch them only when the session model is already Sonnet, or skip the run and say so — don't let workflow agents inherit Opus/Haiku. Standing user preference set 2026-06-02 (cost control). This applies to `Workflow` agents; the main conversation model is unaffected.

## When you finish a session

- Confirm the build is green: `xcodebuild -project "coockery app.xcodeproj" -scheme "coockery app" -configuration Debug -destination 'generic/platform=iOS Simulator' build` returns BUILD SUCCEEDED with zero warnings.
- Confirm tests still pass: `xcodebuild test -project "coockery app.xcodeproj" -scheme "coockery app" -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:"coockery appTests/TimerServiceTests" -only-testing:"coockery appTests/RecipeParsingTests"`. (Skip `ChatViewModelTests` — it depends on the removed mock client and will fail without a refactor.)
- Make sure your session entry in `AGENTS_LOG.md` reflects the actual end state, not the plan.
