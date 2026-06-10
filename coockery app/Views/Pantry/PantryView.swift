import SwiftUI
import SwiftData

struct PantryView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var env
    @Query(filter: #Predicate<PantryItem> { !$0.isDepleted },
           sort: \PantryItem.addedAt, order: .reverse)
    private var activeItems: [PantryItem]
    @Query(filter: #Predicate<PantryItem> { $0.isDepleted },
           sort: \PantryItem.depletedAt, order: .reverse)
    private var depletedItems: [PantryItem]

    @State private var showAddSheet = false
    @State private var editingItem: PantryItem? = nil
    @State private var shoppingStore = ShoppingStore.shared

    // "Add from last capture" seeds from WP8's UserDefaults buffer
    private var lastCaptureItems: [PantryItem] {
        guard let data = UserDefaults.standard.data(forKey: "HomeViewModel.detectedIngredients"),
              let ingredients = try? JSONDecoder().decode([IngredientDTO].self, from: data) else {
            return []
        }
        return PantryService.shared.draftItemsFromLastCapture(detected: ingredients)
    }

    private var staples: [PantryItem] {
        activeItems.filter { $0.category == .pantryStaple }
    }
    private var perishables: [PantryItem] {
        activeItems.filter { $0.category != .pantryStaple }
    }

    var body: some View {
        NavigationStack {
            Group {
                if activeItems.isEmpty {
                    emptyState
                } else {
                    List {
                        // "Add from last capture" banner (shown when buffer is non-empty
                        // and none of the detected items are already in the pantry)
                        if !lastCaptureItems.isEmpty {
                            addFromCaptureSection
                        }
                        if !perishables.isEmpty {
                            Section("Perishables") {
                                ForEach(perishables) { item in
                                    PantryRowView(item: item)
                                        .contentShape(Rectangle())
                                        .onTapGesture { editingItem = item }
                                        .swipeActions(edge: .trailing) {
                                            Button(role: .destructive) {
                                                deplete(item)
                                            } label: {
                                                Label("Used up", systemImage: "checkmark.circle")
                                            }
                                        }
                                        .swipeActions(edge: .leading) {
                                            Button {
                                                editingItem = item
                                            } label: {
                                                Label("Edit", systemImage: "pencil")
                                            }
                                            .tint(AppColor.accent)
                                        }
                                }
                            }
                        }
                        if !staples.isEmpty {
                            Section("Pantry Staples") {
                                ForEach(staples) { item in
                                    PantryRowView(item: item)
                                        .contentShape(Rectangle())
                                        .onTapGesture { editingItem = item }
                                        .swipeActions(edge: .trailing) {
                                            Button(role: .destructive) {
                                                deplete(item)
                                            } label: {
                                                Label("Used up", systemImage: "checkmark.circle")
                                            }
                                        }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Pantry")
            .onAppear {
                Task {
                    await NotificationService.shared.schedulePantryExpiryWarnings(items: activeItems)
                }
            }
            .onChange(of: activeItems.count) { _, _ in
                Task {
                    await NotificationService.shared.schedulePantryExpiryWarnings(items: activeItems)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        ShoppingListView()
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "cart")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(AppColor.textPrimary)
                            if shoppingStore.unboughtCount > 0 {
                                Text("\(min(shoppingStore.unboughtCount, 99))")
                                    .font(AppFont.text(9, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(AppColor.accent, in: Capsule())
                                    .offset(x: 8, y: -6)
                            }
                        }
                    }
                    .accessibilityLabel(shoppingStore.unboughtCount > 0
                        ? "Shopping list, \(shoppingStore.unboughtCount) items"
                        : "Shopping list")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add pantry item")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                PantryAddItemSheet(editingItem: nil) { newItem in
                    context.insert(newItem)
                    save(context)
                }
            }
            .sheet(item: $editingItem) { item in
                PantryAddItemSheet(editingItem: item) { _ in
                    // updated is the same @Model instance mutated in-place — save only
                    save(context)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "refrigerator")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AppColor.textMuted)
            Text("Your pantry is empty")
                .font(AppFont.title3)
                .foregroundStyle(AppColor.textPrimary)
            Text("Add ingredients you have at home and Cokkery will suggest recipes that use them up.")
                .font(AppFont.subheadline)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            if !lastCaptureItems.isEmpty {
                Button("Add from last photo") {
                    insertLastCaptureItems()
                }
                .buttonStyle(.bordered)
                .tint(AppColor.accent)
                .accessibilityLabel("Add ingredients detected in your last photo to pantry")
            }
            Button("Add item") {
                showAddSheet = true
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColor.accent)
            .accessibilityLabel("Add a pantry item")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var addFromCaptureSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Add from last photo")
                        .font(AppFont.text(14, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("\(lastCaptureItems.count) ingredients detected")
                        .font(AppFont.text(12, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
                Button("Add all") {
                    insertLastCaptureItems()
                }
                .font(AppFont.text(13, weight: .semibold))
                .foregroundStyle(AppColor.accent)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Add \(lastCaptureItems.count) ingredients from last photo to pantry")
        }
    }

    private func deplete(_ item: PantryItem) {
        item.isDepleted = true
        item.depletedAt = .now
        NotificationService.shared.cancelPantryExpiryNotification(for: item)
        save(context)
    }

    private func insertLastCaptureItems() {
        for draft in lastCaptureItems {
            context.insert(draft)
        }
        save(context)
    }
}
