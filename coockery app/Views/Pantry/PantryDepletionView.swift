import SwiftUI
import SwiftData

/// Compact post-cook checklist shown after CompletionView's rating gesture.
/// Lets the user mark which pantry items were used in one tap.
/// Depleted-with-restock items set restockRequested = true to seed the shopping list.
struct PantryDepletionView: View {
    let recipe: RecipeDTO
    let matchedItems: [PantryItem]   // pre-computed by PantryService.matchedPantryItems
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var checkedIDs: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("You used these from your pantry. Tap to mark them as used up.")
                        .font(AppFont.subheadline)
                        .foregroundStyle(AppColor.textMuted)
                        .listRowBackground(Color.clear)
                }
                Section("Used in \(recipe.name)") {
                    ForEach(matchedItems) { item in
                        HStack {
                            Image(systemName: checkedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(checkedIDs.contains(item.id) ? AppColor.accent : AppColor.textMuted)
                                .font(.system(size: 20))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(AppFont.text(14, weight: .medium))
                                    .foregroundStyle(AppColor.textPrimary)
                                if let label = item.agingLabel {
                                    Text(label)
                                        .font(AppFont.text(11, weight: .regular))
                                        .foregroundStyle(item.agingColor)
                                }
                            }
                            Spacer()
                            // Restock toggle — only for perishables
                            if item.category != .pantryStaple, checkedIDs.contains(item.id) {
                                Button {
                                    item.restockRequested.toggle()
                                    save(context)
                                } label: {
                                    Image(systemName: item.restockRequested ? "cart.fill" : "cart")
                                        .foregroundStyle(item.restockRequested ? AppColor.accent : AppColor.textMuted)
                                        .font(.system(size: 16))
                                }
                                .accessibilityLabel(item.restockRequested ? "Remove from restock list" : "Add to restock list")
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            if checkedIDs.contains(item.id) {
                                checkedIDs.remove(item.id)
                            } else {
                                checkedIDs.insert(item.id)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(item.name), \(checkedIDs.contains(item.id) ? "checked" : "unchecked")")
                    }
                }
            }
            .navigationTitle("What did you use?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        applyDepletion()
                        onDone()
                    }
                    .font(AppFont.text(15, weight: .semibold))
                    .foregroundStyle(AppColor.accent)
                    .accessibilityLabel("Confirm used pantry items and close")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Skip") {
                        onDone()
                    }
                    .foregroundStyle(AppColor.textMuted)
                }
            }
        }
        .onAppear {
            // Pre-check all matched items — user can uncheck false positives
            checkedIDs = Set(matchedItems.map(\.id))
        }
    }

    private func applyDepletion() {
        // Clear restockRequested on items that were unchecked so orphaned flags
        // don't persist for non-depleted pantry items.
        for item in matchedItems where !checkedIDs.contains(item.id) {
            item.restockRequested = false
        }
        for item in matchedItems where checkedIDs.contains(item.id) {
            item.isDepleted = true
            item.depletedAt = .now
            NotificationService.shared.cancelPantryExpiryNotification(for: item)
        }
        save(context)
    }
}
