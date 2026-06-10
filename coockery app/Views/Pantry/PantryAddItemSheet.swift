import SwiftUI

/// Add / edit pantry item sheet. When `editingItem` is non-nil, pre-fills fields and
/// mutates in-place; when nil, builds a new `PantryItem` and passes it to `onSave`.
struct PantryAddItemSheet: View {
    let editingItem: PantryItem?
    let onSave: (PantryItem) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var category: PantryCategory = .other
    @State private var quantity: String = ""
    @State private var shelfLifeDays: Int = 5
    @State private var useShelfLife: Bool = false

    private var isEditing: Bool { editingItem != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item details") {
                    TextField("Name (e.g. spinach, olive oil)", text: $name)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Item name")

                    Picker("Category", selection: $category) {
                        ForEach(PantryCategory.allCases, id: \.self) { cat in
                            Text(cat.displayName).tag(cat)
                        }
                    }
                    .accessibilityLabel("Item category")
                    .onChange(of: category) { _, newCategory in
                        // Auto-update shelf life default when category changes (only if user hasn't customized)
                        if useShelfLife, let days = newCategory.defaultShelfLifeDays {
                            shelfLifeDays = days
                        }
                    }

                    TextField("Quantity (optional, e.g. 2 cups)", text: $quantity)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Quantity (optional)")
                }

                // Shelf life only for perishable categories
                if category == .produce || category == .dairy || category == .protein {
                    Section("Shelf life") {
                        Toggle("Track expiry", isOn: $useShelfLife)
                            .accessibilityLabel("Track expiry date")
                        if useShelfLife {
                            Stepper(
                                "Days until expiry: \(shelfLifeDays)",
                                value: $shelfLifeDays,
                                in: 1...365
                            )
                            .accessibilityLabel("Days until expiry: \(shelfLifeDays)")
                            Text("Estimated expiry: \(expiryDateString)")
                                .font(AppFont.footnote)
                                .foregroundStyle(AppColor.textMuted)
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit item" : "Add to pantry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityLabel("Cancel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isEditing ? "Save" : "Add") {
                        commitSave()
                    }
                    .font(AppFont.text(15, weight: .semibold))
                    .foregroundStyle(AppColor.accent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel(isEditing ? "Save changes" : "Add item to pantry")
                }
            }
        }
        .onAppear {
            if let item = editingItem {
                name = item.name
                category = item.category
                quantity = item.quantity ?? ""
                if let days = item.estimatedShelfLifeDays {
                    useShelfLife = true
                    shelfLifeDays = days
                } else {
                    useShelfLife = false
                    shelfLifeDays = category.defaultShelfLifeDays ?? 5
                }
            } else {
                // Default shelf life from category
                if let days = category.defaultShelfLifeDays {
                    useShelfLife = true
                    shelfLifeDays = days
                }
            }
        }
    }

    private var expiryDateString: String {
        guard let date = Calendar.current.date(byAdding: .day, value: shelfLifeDays, to: .now) else { return "" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private func commitSave() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else { return }

        let resolvedShelfLife: Int? = useShelfLife ? shelfLifeDays : nil
        let resolvedQuantity: String? = quantity.trimmingCharacters(in: .whitespaces).isEmpty ? nil : quantity.trimmingCharacters(in: .whitespaces)

        if let item = editingItem {
            // Mutate in-place
            item.name = trimmedName
            item.category = category
            item.quantity = resolvedQuantity
            item.estimatedShelfLifeDays = resolvedShelfLife
            onSave(item)
        } else {
            // Use refined shelf life if available
            let refinedDays = useShelfLife
                ? PantryService.shared.refinedShelfLifeDays(forName: trimmedName, category: category) ?? resolvedShelfLife
                : nil
            let newItem = PantryItem(
                name: trimmedName,
                category: category,
                estimatedShelfLifeDays: refinedDays,
                quantity: resolvedQuantity,
                source: .manual
            )
            onSave(newItem)
        }
        dismiss()
    }
}
