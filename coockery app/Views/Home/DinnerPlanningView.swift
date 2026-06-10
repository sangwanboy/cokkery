import SwiftUI
import SwiftData

struct DinnerPlanningView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Recipe> { $0.isSaved == true }, sort: \Recipe.createdAt, order: .reverse)
    private var savedRecipes: [Recipe]
    @Query(sort: \CookingSession.startedAt, order: .reverse)
    private var recentSessions: [CookingSession]

    @State private var vm = DinnerPlanningViewModel()
    @State private var selectedDate: Date? = nil
    @State private var showRecipePicker: Bool = false

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMM d"
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                calendarAccessBanner
                ForEach(vm.activeDates, id: \.self) { date in
                    dayRow(date: date)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Plan dinners")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showRecipePicker) {
            if let date = selectedDate {
                RecipePickerSheet(
                    date: date,
                    savedRecipes: savedRecipes,
                    recentSessions: recentSessions,
                    onSelect: { recipe in
                        showRecipePicker = false
                        Task { await vm.plan(recipe: recipe, for: date) }
                    },
                    onCancel: { showRecipePicker = false }
                )
                .presentationDetents([.medium, .large])
            }
        }
        .task {
            // Silently request access; the banner explains if denied.
            await vm.requestCalendarAccess()
        }
    }

    // MARK: - Day row

    @ViewBuilder
    private func dayRow(date: Date) -> some View {
        let plan = vm.plan(for: date)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateFormatter.string(from: date))
                    .font(AppFont.text(14, weight: Calendar.current.isDateInToday(date) ? .semibold : .medium))
                    .foregroundStyle(AppColor.textPrimary)
                if let p = plan {
                    Text(p.recipeName)
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.accent)
                        .lineLimit(1)
                } else {
                    Text("No dinner planned")
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            Spacer()
            if plan != nil {
                Button(role: .destructive) {
                    Task { await vm.removePlan(for: date) }
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(AppColor.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove dinner plan for \(dateFormatter.string(from: date))")
            } else {
                Button {
                    selectedDate = date
                    showRecipePicker = true
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(AppColor.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add dinner plan for \(dateFormatter.string(from: date))")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if plan == nil {
                selectedDate = date
                showRecipePicker = true
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Calendar access banner

    @ViewBuilder
    private var calendarAccessBanner: some View {
        if vm.calendarAccessDenied {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .foregroundStyle(AppColor.textMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calendar access denied")
                        .font(AppFont.text(13, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Plans are saved in Cokkery. Enable Calendar access in Settings to also add reminders.")
                        .font(AppFont.text(12, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowBackground(AppColor.backgroundElevated)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Simple recipe picker: shows saved recipes + recent unique-recipe sessions.
/// No new Gemini call — uses what the user already has.
struct RecipePickerSheet: View {
    let date: Date
    let savedRecipes: [Recipe]
    let recentSessions: [CookingSession]
    let onSelect: (RecipeDTO) -> Void
    let onCancel: () -> Void

    private var savedDTOs: [RecipeDTO] {
        savedRecipes.map { RecipeDTO(from: $0) }
    }

    private var recentDTOs: [RecipeDTO] {
        // Dedupe by recipeID, keep most recent per recipe, exclude already-in-saved
        let savedIDs = Set(savedRecipes.map(\.id))
        var seen = Set<UUID>()
        return recentSessions
            .filter { !savedIDs.contains($0.recipeID) }
            .compactMap { session -> RecipeDTO? in
                guard !seen.contains(session.recipeID) else { return nil }
                seen.insert(session.recipeID)
                // Reconstruct a minimal RecipeDTO from session metadata.
                // Full recipe data is not guaranteed (Recipe may be deleted). Use
                // recipeName for display and recipeID for linkage.
                return RecipeDTO(
                    id: session.recipeID,
                    name: session.recipeName,
                    summary: "",
                    totalMinutes: 30,    // fallback
                    difficulty: .easy,
                    matchedIngredients: [],
                    missingIngredients: []
                )
            }
    }

    var body: some View {
        NavigationStack {
            List {
                if !savedDTOs.isEmpty {
                    Section("Favorites") {
                        ForEach(savedDTOs) { recipe in
                            Button { onSelect(recipe) } label: {
                                HStack {
                                    Text(recipe.name)
                                        .font(AppFont.text(14, weight: .medium))
                                        .foregroundStyle(AppColor.textPrimary)
                                    Spacer()
                                    Text("\(recipe.totalMinutes) min")
                                        .font(AppFont.text(12, weight: .regular))
                                        .foregroundStyle(AppColor.textMuted)
                                }
                            }
                            .accessibilityLabel("Plan \(recipe.name) for dinner")
                        }
                    }
                }
                if !recentDTOs.isEmpty {
                    Section("Recently cooked") {
                        ForEach(recentDTOs) { recipe in
                            Button { onSelect(recipe) } label: {
                                Text(recipe.name)
                                    .font(AppFont.text(14, weight: .medium))
                                    .foregroundStyle(AppColor.textPrimary)
                            }
                            .accessibilityLabel("Plan \(recipe.name) for dinner")
                        }
                    }
                }
                if savedDTOs.isEmpty && recentDTOs.isEmpty {
                    Text("Cook and save some recipes first to plan dinners here.")
                        .font(AppFont.subheadline)
                        .foregroundStyle(AppColor.textMuted)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Pick a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel", action: onCancel)
                        .foregroundStyle(AppColor.accent)
                }
            }
        }
    }
}
