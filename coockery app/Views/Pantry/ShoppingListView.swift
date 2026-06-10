import SwiftUI
import SwiftData

struct ShoppingListView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<PantryItem> { $0.restockRequested == true && !$0.isDepleted })
    private var restockItems: [PantryItem]

    @State private var store = ShoppingStore.shared
    @State private var newItemName: String = ""
    @State private var showShareSheet: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if store.entries.isEmpty && restockItems.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("Shopping List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showShareSheet) {
                ShareSheet(items: [plainTextList])
                    .presentationDetents([.medium, .large])
            }
        }
        .onAppear { seedFromRestockItems() }
        .onChange(of: restockItems.count) { _, _ in seedFromRestockItems() }
    }

    // MARK: - Seeding

    /// Pull in any restockRequested PantryItems that are not yet in the store.
    private func seedFromRestockItems() {
        let entries = restockItems.compactMap { item -> ShoppingEntry? in
            ShoppingEntry(
                name: item.name,
                source: .restock,
                pantryItemID: item.id
            )
        }
        store.addAll(entries)
    }

    // MARK: - Views

    private var list: some View {
        List {
            // Manual add row
            Section {
                HStack {
                    TextField("Add an item…", text: $newItemName)
                        .font(AppFont.text(14, weight: .regular))
                        .foregroundStyle(AppColor.textPrimary)
                        .submitLabel(.done)
                        .onSubmit { addManualItem() }
                    if !newItemName.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button(action: addManualItem) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(AppColor.accent)
                        }
                        .accessibilityLabel("Add \(newItemName)")
                    }
                }
            }
            // Need to buy
            let unbought = store.sortedEntries.filter { !$0.isBought }
            if !unbought.isEmpty {
                Section("Need to buy") {
                    ForEach(unbought) { entry in
                        entryRow(entry)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.remove(entry.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            // Got it
            let bought = store.sortedEntries.filter { $0.isBought }
            if !bought.isEmpty {
                Section("Got it") {
                    ForEach(bought) { entry in
                        entryRow(entry)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.remove(entry.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    Button("Clear bought") {
                        store.clearBought()
                    }
                    .font(AppFont.text(13, weight: .medium))
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityLabel("Clear all bought items from shopping list")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func entryRow(_ entry: ShoppingEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                toggleEntry(entry)
            } label: {
                Image(systemName: entry.isBought ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(entry.isBought ? AppColor.accent : AppColor.textMuted)
                    .font(.system(size: 22))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isBought ? "Mark \(entry.name) as not bought" : "Mark \(entry.name) as bought")

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(AppFont.text(14, weight: entry.isBought ? .regular : .medium))
                    .foregroundStyle(entry.isBought ? AppColor.textMuted : AppColor.textPrimary)
                    .strikethrough(entry.isBought, color: AppColor.textMuted)
                if entry.source == .restock {
                    Text("Restock")
                        .font(AppFont.text(11, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "cart")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AppColor.textMuted)
            Text("Shopping list is empty")
                .font(AppFont.title3)
                .foregroundStyle(AppColor.textPrimary)
            Text("Mark pantry items as used up and flag them for restock, or add items manually.")
                .font(AppFont.subheadline)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if !store.entries.isEmpty {
                Button {
                    showShareSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share shopping list as text")
            }
        }
    }

    // MARK: - Actions

    private func addManualItem() {
        let trimmed = newItemName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let safe = StringSanitizer.clean(trimmed, maxLen: 128)
        let entry = ShoppingEntry(
            name: safe.prefix(1).uppercased() + safe.dropFirst(),
            source: .manual
        )
        store.add(entry)
        newItemName = ""
    }

    private func toggleEntry(_ entry: ShoppingEntry) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if entry.isBought {
            store.markNotBought(entry.id)
        } else {
            store.markBought(entry.id)
            // Un-deplete the corresponding PantryItem if this was a restock entry.
            // The item is back in the kitchen — shelf life restarts from today.
            if let pid = entry.pantryItemID {
                unDepleteItem(pantryItemID: pid)
            }
        }
    }

    /// Un-deplete the PantryItem and clear its restockRequested flag.
    /// `addedAt` resets to now so shelf-life heuristics restart from today.
    private func unDepleteItem(pantryItemID: UUID) {
        let descriptor = FetchDescriptor<PantryItem>(
            predicate: #Predicate { $0.id == pantryItemID }
        )
        guard let item = (try? context.fetch(descriptor))?.first else { return }
        item.isDepleted = false
        item.depletedAt = nil
        item.restockRequested = false
        item.addedAt = .now
        save(context)
    }

    // MARK: - Share

    private var plainTextList: String {
        let lines = store.sortedEntries
            .filter { !$0.isBought }
            .map { "• \($0.name)" }
        return "Shopping list — Cokkery\n\n" + lines.joined(separator: "\n")
    }
}

/// Thin UIActivityViewController wrapper for the share sheet.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
