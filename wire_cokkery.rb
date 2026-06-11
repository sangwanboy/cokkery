#!/usr/bin/env ruby
# Generalized pbxproj wiring helper for Cokkery.
# Idempotent: re-running is a no-op (prints "already in" for existing entries).
# WP blocks are appended below, each guarded so re-running is idempotent.
require 'xcodeproj'

PROJECT = '/Users/tushar/CokkeryDev/coockery app.xcodeproj'
APP_DIR = 'coockery app'

proj = Xcodeproj::Project.open(PROJECT)
app  = proj.targets.find { |t| t.name == 'coockery app' }
test = proj.targets.find { |t| t.name == 'coockery appTests' }
abort 'missing app/test target' unless app && test

root_group = proj.main_group[APP_DIR] || proj.main_group
resources  = root_group['Resources']
services   = root_group['Services']
viewmodels = root_group['ViewModels']
tests_grp  = proj.main_group['coockery appTests']

# VERBATIM from wire_epicure.rb — dedups by display_name, adds to the correct
# build phase by kind (:source or :resource), prints "already in" on repeat.
def ensure_file(group, path, target, kind)
  name = File.basename(path)
  existing = group.files.find { |f| f.display_name == name }
  ref = existing || group.new_reference(path)
  already = target.send(kind == :resource ? :resources_build_phase : :source_build_phase)
                  .files_references.include?(ref)
  if already
    puts "  = #{name} (already in #{target.name})"
  else
    if kind == :resource
      target.resources_build_phase.add_file_reference(ref, true)
    else
      target.source_build_phase.add_file_reference(ref, true)
    end
    puts "  + #{name} -> #{target.name}"
  end
  ref
end

# Idempotent PBXGroup creation. 2nd arg is the on-disk path segment, so a bare
# basename passed to ensure_file resolves under the group's directory.
def ensure_group(parent, name)
  parent[name] || parent.new_group(name, name)
end

# Remove a file from a group AND its target build phases (used by WP9 deletions).
def remove_file(group, basename, *targets)
  ref = group.files.find { |f| f.display_name == basename }
  return puts("  ? #{basename} not present") unless ref
  targets.each do |t|
    [t.source_build_phase, t.resources_build_phase].each do |ph|
      ph.remove_file_reference(ref) if ph.files_references.include?(ref)
    end
  end
  ref.remove_from_project
  puts "  - #{basename} removed"
end

# --- WP blocks are appended below, each guarded so re-running is idempotent ---

# WP1 — Real-data test harness: TestSupport helper + food photo fixtures
# TestSupport.swift: the real GeminiClient harness + offline-skip helper + fixture loader.
ensure_file(tests_grp, 'TestSupport.swift', test, :source)

# Test fixture photos — wired as resources so Bundle(for:) can locate them at runtime.
# NOTE: ensure_file uses bare basenames here because the group's real path already
# includes the TestFixtures directory (group path = coockery appTests/TestFixtures/).
fixtures_grp = ensure_group(tests_grp, 'TestFixtures')
%w[vegetables.jpg pasta.jpg eggs_and_veggies.jpg].each do |name|
  ensure_file(fixtures_grp, name, test, :resource)
end

# WP2 — Bundle Fraunces + Inter custom fonts
fonts = ensure_group(resources, 'Fonts')   # creates coockery app/Resources/Fonts/ group
%w[Fraunces72pt-Regular Fraunces72pt-SemiBold Fraunces72pt-Bold
   Inter-Regular Inter-Medium Inter-SemiBold Inter-Bold].each do |n|
  ensure_file(fonts, "#{n}.ttf", app, :resource)   # bare basename resolves under Resources/Fonts/
end

# WP4 — VertexAuthTests: single-flight coalescing + injectable session tests
ensure_file(tests_grp, 'VertexAuthTests.swift', test, :source)

# WP5 — StringSanitizer + credential build guard + StringSanitizerTests
ensure_file(services, 'StringSanitizer.swift', app, :source)
ensure_file(tests_grp, 'StringSanitizerTests.swift', test, :source)

GUARD = 'Fail on bundled service-account'
unless app.build_phases.any? { |p| p.respond_to?(:name) && p.name == GUARD }
  phase = app.new_shell_script_build_phase(GUARD)
  phase.shell_script = 'if find "$BUILT_PRODUCTS_DIR/$PRODUCT_NAME.app" -name "*service-account*" | grep -q .; then echo "error: service-account file found in bundle"; exit 1; fi'
  puts "  + build phase: #{GUARD}"
end

# WP6 — Versioned schema + migration plan + ChatRole relocation + MigrationTests
schema_grp = ensure_group(root_group, 'Schema')
%w[CokkerySchemaV1 CokkerySchemaV2 CokkeryMigrationPlan].each do |n|
  ensure_file(schema_grp, "#{n}.swift", app, :source)
end
ensure_file(root_group['Models'], 'ChatRole.swift', app, :source)
ensure_file(tests_grp, 'MigrationTests.swift', test, :source)

# WP6-fix — remove V1FixtureCaptureTest.swift from pbxproj (one-time capture helper, now deleted)
remove_file(tests_grp, 'V1FixtureCaptureTest.swift', test)

# WP7 — View-model unit tests + skip-mechanism fix + @Suite(.serialized) on VertexAuthTests
# HomeViewModelTests, RecipeChatViewModelTests, CookingViewModelTests: live-API VM tests
# (VertexAuthTests and ChatViewModelTests are already wired; their in-place edits need no new
# pbxproj entry — only the three new files need wiring)
%w[HomeViewModelTests RecipeChatViewModelTests CookingViewModelTests].each do |n|
  ensure_file(tests_grp, "#{n}.swift", test, :source)
end

# WP8 — Core-loop UX triage A (frictions 1–6)
# No new files — all changes are in-place edits to existing files:
# IngredientCaptureView.swift, HomeViewModel.swift, HomeView.swift,
# IngredientVerificationView.swift, ConnectivityMonitor.swift,
# HomeViewModelTests.swift (extended with offline + persistence tests).

# WP9 — Core-loop UX triage B: chat/preview/trust + save() helper + reset banner
# New files wired to app target:
#   PersistenceSave.swift (Services group) — save() helper replacing 14 try? save() sites
#   FlowLayout.swift (DesignSystem group) — consolidated from deleted RecipeSuggestionsView
# Deleted from app target:
#   RecipeSuggestionsView.swift (Views/Recipes group) — superseded by RecipeChatView
# In-place edits (no new pbxproj entries needed):
#   RecipeChatView.swift, RecipeChatViewModel.swift, RecipePreviewView.swift,
#   CookingModeView.swift, CookingSession.swift, HomeView.swift, HistoryView.swift,
#   TimerService.swift, RootTabView.swift, CompletionView.swift,
#   SavedRecipesView.swift, RecipeImageService.swift,
#   RecipeChatViewModelTests.swift, CookingViewModelTests.swift

ensure_file(services, 'PersistenceSave.swift', app, :source)

designsystem = root_group['DesignSystem']
ensure_file(designsystem, 'FlowLayout.swift', app, :source)

views_recipes = root_group['Views']['Recipes']
remove_file(views_recipes, 'RecipeSuggestionsView.swift', app)

# A1
ensure_file(services, 'ContextualChipService.swift', app, :source)
ensure_file(tests_grp, 'CookModeA1Tests.swift', test, :source)

# A2
ensure_file(services, 'TimerParseService.swift', app, :source)
ensure_file(tests_grp, 'TimerParseServiceTests.swift', test, :source)

# ---- A3 ----
app_root_grp = proj.main_group[APP_DIR] || proj.main_group
ent_display = 'coockery app.entitlements'
unless app_root_grp.files.any? { |f| f.display_name == ent_display }
  app_root_grp.new_reference(ent_display)
  puts "  + #{ent_display} -> #{APP_DIR} group"
end
app.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = "#{APP_DIR}/#{ent_display}"
end
puts "  = CODE_SIGN_ENTITLEMENTS set to #{APP_DIR}/#{ent_display}"
ensure_file(services, 'VoiceControlService.swift', app, :source)
ensure_file(tests_grp, 'VoiceControlServiceTests.swift', test, :source)

# ---- B1 ----
history_grp = root_group['Views']['History']
ensure_file(history_grp, 'SessionDetailSheet.swift', app, :source)

# ---- B2 ----
ensure_file(services, 'TasteProfileService.swift', app, :source)
ensure_file(tests_grp, 'TasteProfileServiceTests.swift', test, :source)

# ---- B3 ----
ensure_file(tests_grp, 'HistorySearchTests.swift', test, :source)

# ---- C1: Schema V4, PantryItem, PantryService, Pantry views, PantryServiceTests ----

# C1: Schema V4
schema_grp = root_group['Schema']
ensure_file(schema_grp, 'CokkerySchemaV4.swift', app, :source)

# C1: PantryItem model
models_grp = root_group['Models']
ensure_file(models_grp, 'PantryItem.swift', app, :source)

# C1: PantryService
ensure_file(services, 'PantryService.swift', app, :source)

# C1: Pantry views
pantry_views = ensure_group(root_group['Views'], 'Pantry')
%w[PantryView PantryAddItemSheet PantryRowView].each do |name|
  ensure_file(pantry_views, "#{name}.swift", app, :source)
end

# C1: PantryServiceTests (new)
ensure_file(tests_grp, 'PantryServiceTests.swift', test, :source)

# ---- C3: PromptContext, PantryDepletionView, PantryContextTests ----

# C3: PromptContext service
ensure_file(services, 'PromptContext.swift', app, :source)

# C3: PantryDepletionView
ensure_file(pantry_views, 'PantryDepletionView.swift', app, :source)

# C3: PantryContextTests
ensure_file(tests_grp, 'PantryContextTests.swift', test, :source)

# ---- D1: Shopping List ----
ensure_file(services, 'ShoppingStore.swift', app, :source)

pantry_grp = root_group['Views']['Pantry']
ensure_file(pantry_grp, 'ShoppingListView.swift', app, :source)

ensure_file(tests_grp, 'ShoppingStoreTests.swift', test, :source)

# ---- D2: Dinner Planning ----
ensure_file(services, 'DinnerPlanStore.swift', app, :source)
ensure_file(services, 'CalendarService.swift', app, :source)
ensure_file(viewmodels, 'DinnerPlanningViewModel.swift', app, :source)

home_grp = root_group['Views']['Home']
ensure_file(home_grp, 'DinnerPlanningView.swift', app, :source)

ensure_file(tests_grp, 'DinnerPlanStoreTests.swift', test, :source)
ensure_file(tests_grp, 'DinnerPlanningViewModelTests.swift', test, :source)

# ---- H1: RecipeImageServiceTests (Phase 5 hardening) ----
ensure_file(tests_grp, 'RecipeImageServiceTests.swift', test, :source)

# ---- H2: PromptBuilder extraction (Phase 5 hardening) ----
ensure_file(services, 'PromptBuilder.swift', app, :source)
ensure_file(tests_grp, 'PromptBuilderTests.swift', test, :source)

# ---- H3: Share dish + trust layer + parked dark-mode fixes ----
shared_views = root_group['Views']['Shared']
ensure_file(shared_views, 'ShareSheet.swift', app, :source)
ensure_file(shared_views, 'OnDeviceBadge.swift', app, :source)
ensure_file(shared_views, 'PrivacyExplainerSheet.swift', app, :source)
ensure_file(tests_grp, 'TrustLayerTests.swift', test, :source)

# ---- H4: Persist in-cooking chat (V4→V5 schema migration) ----
# Schema V5
ensure_file(schema_grp, 'CokkerySchemaV5.swift', app, :source)

# StoredChatMessage model
models_grp = root_group['Models']
ensure_file(models_grp, 'StoredChatMessage.swift', app, :source)

# ---- LA1: Live Activity / Dynamic Island polish ----
ensure_file(tests_grp, 'LiveActivityLA1Tests.swift', test, :source)

proj.save
puts 'Saved.'

# ---- CP1: Visible Culinary Profile ----
models_grp  = root_group['Models']
services    = root_group['Services']
profile_views = ensure_group(root_group['Views'], 'Profile')

ensure_file(models_grp,    'CulinaryProfile.swift',        app,  :source)
ensure_file(services,      'CulinaryProfileService.swift', app,  :source)
ensure_file(services,      'CulinaryProseService.swift',   app,  :source)
ensure_file(profile_views, 'CulinaryProfileView.swift',    app,  :source)
ensure_file(tests_grp,     'CulinaryProfileServiceTests.swift', test, :source)

proj.save
puts 'CP1 saved.'

# ---- WP-DEAD1: Remove adversarially-verified dead files (2026-06-11) ----
# ChatMessage.swift — comment-only tombstone; live type is CokkerySchemaV1.ChatMessage
models_grp_dead = root_group['Models']
remove_file(models_grp_dead, 'ChatMessage.swift', app)
# LoadingShimmer.swift — zero callers outside the file itself
shared_views_dead = root_group['Views']['Shared']
remove_file(shared_views_dead, 'LoadingShimmer.swift', app)

proj.save
puts 'WP-DEAD1 saved.'

# ---- PA1: Pantry photo add ----
viewmodels_grp = root_group['ViewModels']
ensure_file(viewmodels_grp, 'PantryPhotoViewModel.swift', app, :source)

pantry_grp = root_group['Views']['Pantry']
ensure_file(pantry_grp, 'PantryDraftReviewSheet.swift', app, :source)

ensure_file(tests_grp, 'PantryPhotoTests.swift', test, :source)

proj.save
puts 'PA1 saved.'
