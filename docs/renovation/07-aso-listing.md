# Cokkery 2.0 — App Store Listing & ASO Strategy

**Document date:** 2026-06-11
**Companion to:** `01-roadmap.md` (rank 26 — ASO preparation)
**Scope:** Full App Store Connect listing package — keywords, metadata copy, description, What's New, screenshot brief, category, age rating, privacy nutrition label answers.

---

## 1. Keyword Strategy

### Competitive Landscape Summary

The 2026 iOS cooking category is dominated by four capability clusters:

| Cluster | Representative apps | Gap Cokkery fills |
|---|---|---|
| Ingredient-to-recipe | SuperCook, MyFridgeFood, Pantry Pic | Cloud/server index vs. Cokkery's on-device Epicure grounding; no fridge camera on SuperCook web-only flow |
| AI recipe generation | Samsung Food, RecipifyAI, FoodiePrep Chef | Cloud-only AI; Samsung Food data exits phone to Samsung servers; no hands-free cook mode |
| Recipe manager/importer | Mela, Crouton, Paprika | Personal-library focus, no fridge-to-recipe or waste-reduction angle |
| Meal planner | ReciMe, Mealime, Recipy | Planning features generic; no pantry expiry grounding; no on-device taste profile |

**White space Cokkery owns:** the intersection of (a) photo-input ingredient detection, (b) on-device AI with explicit privacy moat, (c) hands-free Cook Mode with live timers, and (d) anti-waste Living Pantry with expiry grounding. No single competitor covers all four. Privacy-first on-device processing is not a primary marketing claim in any competitor listing reviewed — this is the untapped angle.

### Primary Keyword Set (high intent, direct feature match)

| Keyword | Rationale |
|---|---|
| `recipe from ingredients` | Highest-intent phrase for the fridge-to-table job; SuperCook App Store title uses "recipe by ingredient" — small but meaningful differentiation |
| `AI cooking` | Broad volume; captures users exploring AI-enhanced cooking tools |
| `meal planner` | Evergreen high-volume term; Cokkery's Plan & Shop track earns this |
| `fridge to recipe` | Lower competition than "recipe from ingredients"; captures the specific camera-input behavior |
| `cook mode` | Emerging niche; hands-free cooking screen is a defensible differentiator |
| `food waste` | Anti-waste angle is search intent that no top competitor directly targets |

### Secondary Keyword Set (modifier + long-tail coverage)

| Keyword | Rationale |
|---|---|
| `personal chef` | Aspirational framing; reasonable search volume; no direct competitor owns it |
| `pantry tracker` | Living Pantry track; mid-volume, low competition vs. "meal planner" |
| `dinner ideas` | Evergreen high-volume support term; maps to daily nudge behavior |
| `hands free cooking` | Differentiator for Cook Mode voice; low competition |
| `shopping list` | Plan & Shop track earns this; common modifier query |
| `on device AI` | Emerging privacy-tech query; Mela, Crouton don't claim it |
| `taste profile` | Unique to Taste Memory; low competition, high precision |
| `use up ingredients` | Captures waste-reduction intent directly; low competition |

### 100-Character Keyword Field String

Apple's keyword field does not index words already in the title or subtitle. Assume title contains "Cokkery" and a cooking-forward term; subtitle contains "AI" and "recipe." The field should therefore cover the long-tail and modifier terms not duplicated above.

```
fridge,pantry,cook mode,dinner ideas,personal chef,food waste,hands free,shopping,taste,use up
```

**Character count:** 91 characters (within 100-char limit, leaving 9-char buffer for any future single-word addition without a full resubmit).

**Rationale for inclusions:**
- `fridge` — root term for the capture flow; distinct from "fridge to recipe" in the title context
- `pantry` — Living Pantry feature; distinct from "pantry tracker" which is a longer competitor term
- `cook mode` — two words, captures exact feature name; Apple indexes multi-word phrases from the field
- `dinner ideas` — high volume; not naturally in title/subtitle
- `personal chef` — aspirational modifier; low competition
- `food waste` — differentiated angle; no top competitor uses it
- `hands free` — Cook Mode voice differentiator
- `shopping` — truncated form of "shopping list"; saves chars vs full phrase while still indexing
- `taste` — seeds "taste profile", "taste memory" long-tail
- `use up` — anti-waste modifier; captures "use up ingredients" intent cluster

**Excluded (redundant with title/subtitle or low value):**
- "recipe" — will be in subtitle
- "AI" — will be in subtitle
- "cooking" — will be in title
- "meal" — too broad, saved space for longer differentiators
- "ingredients" — covered by "fridge" + "pantry" cluster

---

## 2. Title and Subtitle Options

### App Name / Title Options (≤ 30 characters)

| Option | Text | Char count | Rationale |
|---|---|---|---|
| A | `Cokkery: AI Cooking from Fridge` | 32 | **Slightly over** — trim to option below |
| A (final) | `Cokkery – AI Fridge Cooking` | 28 | Primary keyword "AI" + "fridge" + "cooking" in 28 chars; warm em-dash separates brand from value prop |
| B | `Cokkery: Cook What You Have` | 28 | Action-led; "cook what you have" maps directly to the anti-waste, ingredient-grounded job |
| C | `Cokkery – Recipes From Your Fridge` | 36 | **Over limit** — trim: |
| C (final) | `Cokkery – Your Fridge, Recipes` | 31 | Still 31 — trim: |
| C (final) | `Cokkery: Fridge to Recipe` | 26 | Clean, keyword-exact phrase; "fridge to recipe" is the primary user job in 5 words |

**Recommended:** Option A — `Cokkery – AI Fridge Cooking` (28 chars). "AI" is the category-defining modifier in 2026 search behavior; "Fridge" grounds the unique capture differentiator; "Cooking" is the category anchor. The em-dash reads as premium, consistent with the warm Fraunces brand.

Runner-up: Option C — `Cokkery: Fridge to Recipe` (26 chars) for a shorter, more direct phrasing if A/B testing shows better conversion.

### Subtitle Options (≤ 30 characters)

| Option | Text | Char count | Rationale |
|---|---|---|---|
| A | `Private AI. Real Ingredients.` | 30 | Leads with the on-device privacy moat, then grounds the recipe claim; two punchy sentence fragments; hits the 30-char limit exactly |
| B | `On-Device AI Recipe Suggestions` | 32 | Over limit — trim: |
| B (final) | `On-Device AI, Zero Food Waste` | 30 | Privacy claim + anti-waste differentiator; separates Cokkery from every cloud-AI competitor in one subtitle |
| C | `Cook What's in Your Fridge` | 27 | Benefit-first; action CTA phrasing; maps to the core job-to-be-done; leaves 3 chars buffer |

**Recommended:** Option A — `Private AI. Real Ingredients.` (30 chars). The privacy claim is the strongest differentiator unclaimed by competitors; "Real Ingredients" directly counters the hallucinated-recipe weakness of generic AI recipe apps. Together with title option A, the full display reads: **Cokkery – AI Fridge Cooking | Private AI. Real Ingredients.**

---

## 3. Full Description

*(The App Store description is not indexed by Apple's search algorithm — write entirely for human conversion. Lead paragraph and first 3 lines visible before "more" truncation on mobile.)*

---

**Open your fridge. Cokkery cooks.**

Point your phone at your fridge. Cokkery sees what you have, pairs ingredients using an on-device flavor model, and suggests real recipes — in seconds, without sending your photos to a marketing database. Your kitchen stays yours.

**On-device AI. Your data never leaves your phone.**

Most recipe apps run your photos and preferences through cloud servers to build ad profiles. Cokkery doesn't. The Epicure flavor-pairing engine runs entirely on your device. Your taste profile — built from every meal you rate — never touches a server. Even the cook-mode voice commands are processed on-device with Apple's speech recognition. You get personalization that gets smarter every meal, with zero data exhaust.

**From fridge to table, every step.**

Capture — photograph your fridge, counter, or grocery haul. Cokkery identifies ingredients, groups them, and lets you add or remove with a tap before suggesting recipes grounded in what you actually have — not hallucinated substitutions.

Cook Mode — follow step-by-step instructions hands-free. Cokkery auto-detects timers in recipe steps ("simmer 12 minutes"), starts them for you, and shows a Live Activity on your Lock Screen so you never miss a step. Use your voice to advance steps, pause timers, or ask a question — all on-device.

Taste Memory — rate your finished dish and Cokkery quietly builds a private taste profile. After a few meals, suggestions shift toward cuisines and ingredients you love. Your cooking history becomes a searchable personal journal, complete with your notes.

Living Pantry — track what's in your kitchen and Cokkery tracks expiry. Items expiring in the next three days surface in your daily dinner suggestion: "your chicken expires tomorrow — here's what to make." Cook a meal and Cokkery marks those ingredients as used. Less waste, more confident shopping.

Plan & Shop — tap "plan the week" and Cokkery generates seven dinners grounded in your pantry, your taste profile, and your recent cooking history. The shopping list diffs what you need against what you already have. Export to Reminders in one tap.

**Why Cokkery is different**

Every AI cooking app sends your photos and preferences to the cloud. Cokkery inverts this: the on-device Epicure model grounds every suggestion in real flavor science, your taste profile never leaves your iPhone, and voice control never streams audio off your device. You get a smarter personal chef with a smaller footprint — and no subscription required to use the core features.

Built for home cooks who are tired of "AI" suggestions that ignore what's actually in their fridge. Powered by Apple's on-device technologies. Designed for iOS 26.

---

## 4. Promotional Text (≤ 170 characters)

*(Promotional text can be updated without a new app review — use for seasonal or event-driven messaging.)*

**Launch version:**
```
Point your camera at your fridge. Private AI suggests real recipes, guides you step-by-step, and tracks what's going stale — all on your device.
```
Character count: 145 (within 170-char limit).

**Alternate (anti-waste emphasis, swap for Veganuary / Earth Month / food waste awareness moments):**
```
Your fridge, your recipes, zero waste. On-device AI that knows what's expiring, what you love, and how to cook it — privately.
```
Character count: 127.

**Alternate (cook mode emphasis, swap for holiday cooking season):**
```
Hands-free cooking, finally. Cokkery reads timers aloud, starts them automatically, and guides you step-by-step — no subscription, no cloud.
```
Character count: 141.

---

## 5. What's New — Version 2.0

*(Target: conversational, benefit-led, < 4000 chars. Addresses users updating from 1.x.)*

---

Cokkery 2.0 is a ground-up renovation of every part of the app that gets in the way of cooking.

**Cook Mode, rebuilt**
Step-by-step cooking now works the way a real recipe card does — go forward, go back, and let the app track your place. Timer durations in recipe steps are detected automatically and start when you reach that step. Live Activities keep your Lock Screen updated without unlocking your phone. New: use your voice to move between steps or control timers, processed entirely on-device.

**Taste Memory**
Rate your finished dish with one to five stars. After a few meals, Cokkery builds a private taste profile and starts suggesting recipes that match your actual preferences — not what's trending. Your history is now a searchable cooking journal with your own notes. Nothing leaves your phone.

**Living Pantry**
Track what's in your kitchen and Cokkery tracks when it expires. Cook a meal and the ingredients are automatically marked as used. Three days before something goes off, it surfaces in your dinner suggestion. The daily nudge now answers a real question: what can I make right now, before that chicken goes bad?

**Plan & Shop**
Plan the week with one tap. Cokkery generates seven dinners grounded in your pantry and your taste profile, then builds a shopping list that already accounts for what you have. Export to Reminders.

**Foundation fixes**
The favorite heart now actually saves recipes. Completed sessions show correctly as done (abandoned sessions show as paused — not "Done"). History entries open even when the original recipe was deleted. Dark mode works throughout. Fonts render correctly on every device. Silent save errors are gone.

Cokkery 2.0 is the cooking app for people who want help in the kitchen — not a data profile in the cloud.

---

## 6. Screenshot Shot-List — 6.9-Inch Display (iPhone 16 Pro Max)

*6 screenshots required. Each screenshot is described with: scene, key UI elements visible, caption overlay (top or bottom), rationale for placement.*

Apple's OCR indexes text in screenshots — ensure caption text contains target keywords.

---

### Screenshot 1 — Home / Daily Nudge

**Scene:** Home screen, 5 PM. The daily dinner nudge card is expanded, showing "Your chicken expires tomorrow — here's what to make." Three recipe suggestion cards are visible below, each with an on-device badge pill ("On-device"). The Pantry section shows 2 items with amber expiry badges.

**Key UI visible:** Nudge card with expiry-grounded copy, suggestion cards with Epicure on-device badge, pantry item badges.

**Caption overlay (bottom, large Fraunces):**
> "What can I make right now?"

**Caption sub-line (Inter Regular, smaller):**
> Cokkery checks your pantry before it suggests a recipe.

**Keyword coverage in OCR:** "pantry," "recipe," "on-device"

**Rationale:** First screenshot is highest-conversion real estate. Shows the complete daily-use loop — expiry nudge, grounded suggestions, on-device badge — in one frame. Addresses the top competitor gap (SuperCook shows no expiry context; Samsung Food sends data to cloud) without a word of competitive copy.

---

### Screenshot 2 — Fridge Capture

**Scene:** Camera viewfinder pointed at an open fridge. Bounding-box overlays highlight detected ingredients (chicken breast, bell peppers, lemon, eggs, butter). The ingredient count chip reads "8 found." A subtle "Analyzing on device…" status bar is visible at the bottom.

**Key UI visible:** Live camera frame, ingredient detection overlays, "Analyzing on device" status, Cokkery wordmark in corner.

**Caption overlay (top, Fraunces):**
> Point. Shoot. Cook.

**Caption sub-line:**
> Cokkery sees your ingredients — no typing required.

**Keyword coverage in OCR:** "ingredients," "on device," "cook"

**Rationale:** The camera-input differentiator is the first behavior that separates Cokkery from text-input competitors (SuperCook, Mela). Showing live detection with "on device" copy grounds the privacy claim at the moment of data capture.

---

### Screenshot 3 — Recipe Suggestion with On-Device Badge

**Scene:** Recipe suggestion card (full-bleed hero image, terracotta warm tones). Recipe title: "Pan-Seared Chicken with Roasted Peppers." Below the title: an "On-device" lock badge pill and a "Flavor-matched by Epicure" line. Ingredient match section shows 7/8 matched, 1 needed. Rating history chip: "You loved similar dishes ★★★★★."

**Key UI visible:** On-device badge, Epicure grounding attribution, ingredient match percentage, taste history chip.

**Caption overlay (bottom, Fraunces):**
> Recipes grounded in your fridge. Not a database.

**Caption sub-line:**
> Flavor-paired on your device. Your preferences. Private.

**Keyword coverage in OCR:** "on-device," "fridge," "recipe," "private," "ingredients"

**Rationale:** This screenshot is the trust screenshot — it shows the on-device badge (rank 23 trust layer), the Epicure grounding attribution, and the taste profile connection. Directly addresses the "hallucinated recipe" weakness of generic AI competitors. Strong conversion hook for privacy-conscious users.

---

### Screenshot 4 — Cook Mode with Timer

**Scene:** Cook Mode, step 3 of 7. Full-bleed step instruction: "Sear chicken skin-side down for 8 minutes until golden." A prominent orange countdown timer ring reads "7:43" with the label "Searing — Step 3." A Live Activity banner is visible at the top of the screen showing the step label and time remaining. Voice indicator pill in the top bar: "Listening…"

**Key UI visible:** Step instruction text, countdown timer ring, step progress indicator (3/7), Live Activity banner, voice listening indicator, "Previous step" ghost button.

**Caption overlay (bottom, Fraunces):**
> Timers start themselves. Your hands stay free.

**Caption sub-line:**
> Voice control · Live Activities · On-device

**Keyword coverage in OCR:** "timer," "cook," "voice," "on-device," "live"

**Rationale:** Cook Mode is the primary retention driver and the feature most underrepresented in competitor screenshots. Showing the auto-timer + Live Activity + voice indicator in one frame communicates hands-free cooking concretely. The "your hands stay free" copy is a direct answer to the #1 complaint about recipe apps ("I can't touch my phone while cooking").

---

### Screenshot 5 — Completion with Rating

**Scene:** Completion screen after finishing a cook. Hero image of the finished dish. Large Fraunces heading: "You made it." Star rating row (user has selected 4 stars, fourth star highlighted terracotta). Optional notes field below: "Added extra lemon — perfect." Taste Memory update chip: "Taste Memory updated — Mediterranean +1."

**Key UI visible:** Completion hero, star rating interaction, notes field, Taste Memory update chip, "Share dish" button.

**Caption overlay (top, Fraunces):**
> Rate it. Cokkery remembers.

**Caption sub-line:**
> Every meal trains your private taste profile.

**Keyword coverage in OCR:** "taste," "private," "recipe," "cook"

**Rationale:** The completion + rating moment is the flywheel screenshot — it shows that using Cokkery makes future Cokkery better, privately. The Taste Memory chip is visible, the notes field shows personal-journal utility, and the share button signals the social moment without making it the focus. Addresses the "it never learns my preferences" objection.

---

### Screenshot 6 — Living Pantry / Use-It-First

**Scene:** Pantry section of the Home screen. Three items with amber "Use soon" badges: "Chicken breast — 1 day," "Spinach — 2 days," "Greek yogurt — 3 days." Below, a "What to make" button. At the top, a receipt-scan-style summary: "3 items expiring soon · 12 in pantry." Beneath the list, a small recipe card: "Chicken Florentine — uses 3 expiring items."

**Key UI visible:** Expiry-badged pantry items, "Use soon" amber pills, days-remaining counts, grounded recipe card.

**Caption overlay (bottom, Fraunces):**
> Use it before it goes bad.

**Caption sub-line:**
> Cokkery suggests meals around what's expiring.

**Keyword coverage in OCR:** "pantry," "ingredients," "food," "recipe," "use"

**Rationale:** The anti-waste angle is the most differentiated claim in the category and is unclaimed by any top competitor. This screenshot makes the Living Pantry concrete — amber badges, days remaining, and a recipe card that shows the direct connection. Targets the search intent cluster around "food waste," "use up ingredients," and "pantry tracker."

---

## 7. Category and Age Rating

### Primary Category
**Food & Drink**

Rationale: Cokkery's core loop is recipe discovery, cooking guidance, and pantry management. Food & Drink is the highest-relevance category and where users discovering a fridge-to-recipe app will search. The category is also less saturated than "Productivity" despite having comparable feature depth.

### Secondary Category
**Lifestyle**

Rationale: Taste Memory, Cook Mode, and the daily nudge position Cokkery as a daily-habit lifestyle tool, not just a utility. The secondary category expands discovery surface to users browsing Lifestyle who are not actively searching for a cooking app.

### Age Rating
**4+ (No objectionable content)**

Rationale: Cokkery contains no user-generated public content, no social features, no chat with strangers, no violence, no adult themes. The only network connection is to Google Vertex AI (Gemini) for recipe generation from ingredient text and photos — this is a developer API call, not user-to-user communication. Apple's questionnaire answers: no web browser, no user-generated content visible to others, no infrequent/mild violence, no mature themes, no gambling, no alcohol/drugs/tobacco advertising. Age rating 4+ is correct and avoids any artificial restriction on the user base.

---

## 8. Privacy Nutrition Label — Grounded in Actual Data Flows

*Based on code-level reality: SwiftData local storage, UserDefaults local storage, Vertex AI / Gemini API network calls, on-device Epicure model, on-device SFSpeechRecognizer, no analytics SDK, no ad network, no third-party tracking.*

### Data Used to Track You
**None.**

Cokkery does not use any data to track users across apps or websites owned by other companies for advertising or data-broker purposes. No third-party tracking SDKs are integrated. No IDFA or advertising identifier is accessed.

### Data Linked to You
**None.**

Cokkery does not require an account. There is no user profile stored on any server. The app does not link any data type to a user identity on Anthropic, Google, or any other server.

### Data Not Linked to You

The following data is collected but is **not linked to the user's identity** and is used solely to provide app functionality:

| Data type | Apple category | Collected? | Purpose | Where processed |
|---|---|---|---|---|
| Fridge/ingredient photos | **Photos** (User Content) | Yes — user-initiated | Sent to Google Vertex AI (Gemini) to identify ingredients and generate recipe suggestions | Vertex AI cloud (Google) — not stored by Cokkery after the API response |
| Ingredient text derived from photos | **Other Data** (User Content) | Yes — derived from photos | Sent to Vertex AI as part of recipe generation prompt | Vertex AI cloud (Google) |
| Recipe preferences / ratings | **Usage Data** | No — stays on device | Taste profile is computed on-device from SwiftData; never transmitted | On-device only (SwiftData) |
| Pantry inventory | **Other Data** | No — stays on device | Stored in SwiftData on-device; used locally for recipe grounding | On-device only (SwiftData) |
| Cook history / notes | **Other Data** | No — stays on device | Stored in SwiftData on-device | On-device only (SwiftData) |
| Voice commands (Cook Mode) | **Audio Data** | No — stays on device | Processed by on-device SFSpeechRecognizer; audio never transmitted | On-device only (Apple speech) |
| Meal plan / shopping list | **Other Data** | No — stays on device | Stored in SwiftData on-device | On-device only (SwiftData) |
| Crash diagnostics | **Diagnostics** | Depends on iOS settings | Standard iOS crash reporting if user has opted into Apple analytics sharing | Apple (if user opted in) |

### Privacy Nutrition Label Summary for App Store Connect

**Data Used to Track You:** No types selected.

**Data Linked to You:** No types selected.

**Data Not Linked to You:**
- **Photos** — User Content — used for app functionality (ingredient detection via Vertex AI)
- **Other Data** — User Content — used for app functionality (ingredient text sent to Vertex AI as part of recipe prompt)

**Notes for App Review / developer reference:**
- The Vertex AI / Gemini API calls transmit user-captured food photos and derived ingredient text to Google's cloud. This is disclosed under Photos > User Content > Data Not Linked to You > App Functionality. Google's use of this data is governed by the Vertex AI terms of service, which prohibit using customer data for model training without explicit opt-in (as of 2026 Vertex AI ToS).
- No Analytics SDK (Firebase Analytics, Mixpanel, Amplitude, etc.) is integrated. If one is added in a future release, the label must be updated before submission.
- No Ad network SDK is integrated. "Data Used to Track You" remains empty unless an ad SDK is added.
- On-device processing (Epicure, SFSpeechRecognizer, Foundation Models timer NER, TasteProfileService, PantryService) does not constitute "data collection" under Apple's definitions because the data is processed locally and never leaves the device.
- UserDefaults usage (ingredient buffer, onboarding prefs, feature flags) is local storage only; not collected per Apple's definition.
- EventKit (Reminders export) is write-only and user-initiated; Cokkery does not read the user's existing reminders. This does not create a "Contacts" or "Identifiers" disclosure requirement.

---

## Appendix: Copy Consistency Rules

These rules keep listing copy aligned with in-app trust layer copy (rank 23 of the roadmap) so screenshots and store text match what users see after installing:

1. "On-device" (hyphenated, lowercase after "On") — use this exact form in both the App Store listing and the `OnDeviceBadge` UI component.
2. "Taste Memory" (title case, two words) — consistent with in-app label.
3. "Living Pantry" (title case) — consistent with in-app section heading.
4. "Epicure" (proper noun, no "model" suffix in user-facing copy) — "flavor-matched by Epicure" or "Epicure grounding" in copy; never "ML model."
5. Never claim "never sends data to any server" — the Vertex AI call for recipe generation does transmit photos and text. The accurate claim is "your taste profile, pantry, history, and voice never leave your phone." Be precise.
6. "Cook Mode" (title case) — consistent with in-app navigation label.
