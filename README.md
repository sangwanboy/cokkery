# Cokkery

A warm, food-forward iOS cooking assistant. Snap a photo of your ingredients, the AI suggests recipes, and the app walks you through a guided cooking session — auto-timers, photo doneness checks, and a chat sous-chef.

Built end-to-end in native SwiftUI against the Anthropic Claude API.

## What it does

1. **Home** — A big terracotta "snap" button on a warm paper background.
2. **Camera** — AVFoundation viewfinder with corner brackets, flash toggle, library fallback.
3. **Suggestions** — 3–5 AI-suggested recipes ranked by ingredient match, "Best match" highlighted in terracotta.
4. **Cooking Mode** — One step on screen at a time. Steps with cook time auto-start a circular timer that survives backgrounding. Photo-doneness steps prompt a quick visual check.
5. **Doneness check** — Photo → AI verdict in three flavors: green ✓ "Looks perfect", amber clock "Needs a little longer" (auto-extends the timer), red triangle "Looks overcooked" (offers advice + continue anyway).
6. **Completion** — Confetti, plate hero, save / share / done.
7. **Chat drawer** — Pull up at any point to ask "Substitute butter?" or "Why this step?" — replies stream in word-by-word.

## Architecture

- **UI:** SwiftUI (iOS 18.2 deployment, iOS 17+ would also work).
- **State:** `@Observable` macro (Observation framework). No Combine.
- **Persistence:** SwiftData. `@Model` classes for `Recipe`, `CookingStep`, `Ingredient`, `ChatMessage`, `CookingSession`. Codable DTOs cross the API boundary.
- **Networking:** `URLSession.bytes(for:)` for SSE streaming chat; standard `data(for:)` for vision and recipe-suggest.
- **Camera:** `UIViewControllerRepresentable` wrapping `AVCaptureSession` + `AVCapturePhotoOutput`. Images are downscaled to 1024px max on the longer side and JPEG-compressed at 0.8.
- **Timers:** Date-anchored `TimerService` — survives backgrounding by deriving remaining time from a stored `fireDate`. Mirrored as a `UNNotificationRequest` so the timer fires even with the app in the background.
- **AI:** Google Gemini via Vertex AI. Two models on the `global` endpoint:
  - **`gemini-3.1-flash-image-preview`** — recipe-suggestion JSON + Completion-screen hero image generation.
  - **`gemini-3.1-flash-lite`** (GA) — streaming chat replies + ingredient detection from photos + doneness check.
- **Auth:** OAuth 2.0 service-account flow, JWT signed with `SecKeyCreateSignature` (RS256), tokens cached with `expires_in` TTL.

The Xcode target uses a **synchronized root group**, so adding a `.swift` file to `coockery app/` automatically picks it up — no `project.pbxproj` edits needed for new code.

## Project layout

```
coockery app/
├── App/                        AppEnvironment (DI container, SwiftData stack, API client switch)
├── DesignSystem/               Color, Font, Spacing, Radius, Shadow, Motion tokens
├── Models/                     SwiftData @Model + Codable DTOs
├── Views/
│   ├── Home/                   Home screen with radial glow, hero CTA, recent carousel
│   ├── Camera/                 AVFoundation capture + corner brackets + PhotosPicker fallback
│   ├── Recipes/                Suggestions list, RecipeCard
│   ├── Cooking/                CookingModeView, TimerRing, StepCard, ChatDrawer, DonenessCheck, VerdictCard
│   ├── Completion/             Confetti, plate hero, save/share/done
│   ├── Saved/ History/ Profile Tab destinations
│   └── Shared/                 PrimaryButton, SecondaryButton, GhostButton, Pill, Card, MatchPill, ChatBubble, TabBar
├── ViewModels/                 HomeVM, CookingVM, ChatVM
├── Services/                   ClaudeAPIClient (live + mock), TimerService, NotificationService, KeychainService, ConnectivityMonitor
└── Resources/
    ├── Fonts/                  Fraunces (Regular/SemiBold/Bold), Inter (Regular/Medium/SemiBold/Bold)
    └── Mocks/                  3 fully-formed recipes (pasta, omelette, stir-fry)
```

## First-run setup

By default the app runs in **mock mode** — all API calls return canned responses, no key required. This lets you exercise the full UI without burning credits.

To run against real Gemini models via Vertex AI:

1. Create a Google Cloud project with Vertex AI enabled and a service account that has the `Vertex AI User` role. Download the service-account JSON key.
2. Build and launch the app in the Simulator or on device.
3. Tap the **Profile** tab (bottom right).
4. **On the Simulator only**, copy the service-account JSON onto the simulator's clipboard from your terminal:
   ```
   cat /path/to/sa-key.json | xcrun simctl pbcopy booted
   ```
   Then tap **"Paste from clipboard"** in Profile. (On device, paste the JSON manually into the text area.)
5. Tap **Save**. The JSON is stored in the iOS Keychain (never in plain text, never in source).
6. Flip the **"Use mock responses"** toggle to OFF.
7. Take a photo of your ingredients from the Home screen — or use the dev "Use mock ingredients" link to skip the camera.

Want to fully disable mock mode at compile time? Remove `USE_MOCK_API` from `SWIFT_ACTIVE_COMPILATION_CONDITIONS` in the Debug build settings.

### Personal-device install (no paste step)

For testing on your own iPhone where you don't want to paste credentials on every install, drop the service-account JSON into the app bundle once:

```bash
mkdir -p "/Users/tushar/Desktop/coockery app/coockery app/Resources/Credentials"
cp "/path/to/your-service-account.json" \
   "/Users/tushar/Desktop/coockery app/coockery app/Resources/Credentials/vertex-service-account.json"
```

On first launch, `AppEnvironment.applyBundleSeedIfNeeded` reads the file out of `Bundle.main`, writes it to the iOS Keychain, and defaults the app to live mode. After the first launch the bundled file is no longer consulted — credentials live in Keychain like normal.

⚠️ Anyone with the `.ipa` can extract the bundled JSON. Keep this build off TestFlight, App Store, and any shared distribution.

### Security note — production deployment

Bundling a service-account JSON in the app binary is *not safe* for App Store distribution. Anyone with the `.ipa` can extract the key. For production:
- Run a thin server-side proxy that holds the SA and forwards Gemini calls
- Have the iOS app authenticate to the proxy with a per-user token (Firebase Auth, Sign in with Apple, etc.)
- Or use Workload Identity Federation if you're on a managed Google identity

## A typical session (60 seconds)

1. Open the app — Home screen with "Cook" title and a big terracotta camera button.
2. Tap the camera button. Grant camera permission. Lay out a few ingredients.
3. Tap the shutter. ~2 seconds later, 3 recipes appear ranked by match.
4. Tap "Lemon garlic pasta" — Cooking Mode opens at step 1.
5. Tap "Done with this step →" to advance. When you hit a step with a timer (e.g. step 4, "cook pasta"), it auto-starts.
6. When the timer fires, the doneness sheet opens. Snap a photo of your pasta. AI returns "Looks perfect" or "Needs about 30 more minutes". Auto-extends if needed.
7. Continue through the steps. Last step → completion screen with confetti.
8. Tap "Save recipe" to add it to the Saved tab.

## Running tests

```
xcodebuild test \
  -project "coockery app.xcodeproj" \
  -scheme "coockery app" \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

Test coverage:
- `TimerServiceTests` — start, pause/resume, extend, reset, finish callback, M:SS formatter.
- `RecipeParsingTests` — valid JSON, partial JSON with fallbacks, malformed JSON, JSON extracted from prose, doneness verdict normalization, SSE event parsing.
- `ChatViewModelTests` — user/assistant ordering, streamed content concatenation, empty-message guarding, clear, current-step updates.

## Fonts

Fraunces (display) and Inter (text) are bundled as static `.ttf` files under `coockery app/Resources/Fonts/`. They register at app launch via `UIAppFonts` in `Info.plist`. All call sites use `Font.custom("...", size:, relativeTo:)`, which means Dynamic Type still scales the entire app — including timer numerals.

PostScript names:
- `Fraunces72pt-Regular`, `Fraunces72pt-SemiBold`, `Fraunces72pt-Bold`
- `Inter-Regular`, `Inter-Medium`, `Inter-SemiBold`, `Inter-Bold`

## Known limitations

- Camera capture in the iOS Simulator returns black frames (Apple limitation). The PhotosPicker fallback works fine in the Simulator — pick any image from the library and the analyze flow runs through.
- Background timer notifications need a real device to actually fire from the background (Simulator doesn't deliver in-process while suspended).
- The `claude-opus-4-7` vision model is used for doneness checks. If you run a high volume, expect non-trivial cost — keep mock mode on for UI work.
- The current "share dish" button in `CompletionView` is a stub; wire it to `UIActivityViewController` when you want real sharing.

## Brand

This app is **Cokkery** — a warm sous-chef, not a chatty influencer. Terracotta `#D9663F` is the single accent. Fraunces carries the display warmth. No emoji in product UI. Voice and copy details live in the design system at `/Users/tushar/Downloads/Cokkery Design System-handoff.zip`.
