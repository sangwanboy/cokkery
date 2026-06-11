import SwiftUI

/// Shows Gemini-detected ingredients as an editable draft list before inserting
/// into the pantry. Each row has: name TextField, category Picker, shelf-life Stepper
/// (for perishable categories), include/exclude toggle, and "already in pantry" note.
///
/// The sheet receives a copy of [PantryDraftItem] and returns the mutated array
/// via onConfirm — caller (PantryView) owns the insert + save.
struct PantryDraftReviewSheet: View {
    let isAnalyzing: Bool
    @State var drafts: [PantryDraftItem]
    let onConfirm: ([PantryDraftItem]) -> Void
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var includedCount: Int { drafts.filter(\.included).count }

    var body: some View {
        NavigationStack {
            Group {
                if isAnalyzing {
                    ProgressView("Detecting ingredients…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if drafts.isEmpty {
                    emptyState
                } else {
                    List {
                        Section {
                            ForEach($drafts) { $draft in
                                PantryDraftRowView(draft: $draft)
                            }
                        } header: {
                            Text("Detected ingredients")
                                .font(AppFont.text(11, weight: .bold))
                                .textCase(.uppercase)
                                .kerning(0.8)
                        } footer: {
                            Text("Tap a name to edit. Toggle off items you don't want to add.")
                                .font(AppFont.footnote)
                                .foregroundStyle(AppColor.textMuted)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Add to Pantry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        onCancel()
                        dismiss()
                    }
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityLabel("Cancel — discard detected ingredients")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onConfirm(drafts)
                        dismiss()
                    } label: {
                        Text(includedCount == 0
                             ? "Add nothing"
                             : "Add \(includedCount)")
                            .font(AppFont.text(15, weight: .semibold))
                    }
                    .foregroundStyle(includedCount == 0 ? AppColor.textMuted : AppColor.accent)
                    .disabled(includedCount == 0)
                    .accessibilityLabel(includedCount == 0
                        ? "Nothing selected to add"
                        : "Add \(includedCount) item\(includedCount == 1 ? "" : "s") to pantry")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(AppColor.textMuted)
            Text("No ingredients detected")
                .font(AppFont.title3)
                .foregroundStyle(AppColor.textPrimary)
            Text("Try a clearer photo with better lighting, or add items manually.")
                .font(AppFont.subheadline)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - PantryDraftRowView

/// Single row in PantryDraftReviewSheet. Binds to the draft item in the parent list.
private struct PantryDraftRowView: View {
    @Binding var draft: PantryDraftItem

    private var isPerishable: Bool {
        draft.category == .produce || draft.category == .dairy || draft.category == .protein
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // Include/exclude toggle
                Toggle("", isOn: $draft.included)
                    .labelsHidden()
                    .tint(AppColor.accent)
                    .accessibilityLabel(draft.included
                        ? "Exclude \(draft.name)"
                        : "Include \(draft.name)")

                // Editable name
                TextField("Ingredient name", text: $draft.name)
                    .font(AppFont.text(15, weight: .medium))
                    .foregroundStyle(draft.included ? AppColor.textPrimary : AppColor.textMuted)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Name: \(draft.name)")
                    .strikethrough(!draft.included, color: AppColor.textMuted)

                // "Already in pantry" badge
                if draft.alreadyInPantry {
                    Text("in pantry")
                        .font(AppFont.text(10, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppColor.backgroundElevated)
                        .clipShape(Capsule())
                        .accessibilityLabel("Already in your pantry")
                }
            }

            // Category picker (always visible)
            Picker("Category", selection: $draft.category) {
                ForEach(PantryCategory.allCases, id: \.self) { cat in
                    Text(cat.displayName).tag(cat)
                }
            }
            .pickerStyle(.menu)
            .font(AppFont.text(13, weight: .regular))
            .foregroundStyle(AppColor.textMuted)
            .accessibilityLabel("Category: \(draft.category.displayName)")
            .onChange(of: draft.category) { _, newCat in
                // Re-prefill shelf life when user changes category
                if isPerishable, let days = newCat.defaultShelfLifeDays {
                    draft.shelfLifeDays = days
                } else if newCat == .pantryStaple || newCat == .other {
                    draft.shelfLifeDays = nil
                }
            }

            // Shelf-life stepper (perishables only)
            if isPerishable {
                HStack {
                    Text("Shelf life")
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                    Spacer()
                    if let days = draft.shelfLifeDays {
                        Stepper("\(days) days", value: Binding(
                            get: { draft.shelfLifeDays ?? 0 },
                            set: { draft.shelfLifeDays = $0 > 0 ? $0 : nil }
                        ), in: 1...365)
                        .font(AppFont.text(13, weight: .regular))
                        .accessibilityLabel("Shelf life: \(days) days")
                    } else {
                        Button("Set expiry") {
                            draft.shelfLifeDays = draft.category.defaultShelfLifeDays ?? 5
                        }
                        .font(AppFont.text(13, weight: .regular))
                        .foregroundStyle(AppColor.accent)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(draft.included ? 1.0 : 0.45)
        .animation(.easeOut(duration: 0.15), value: draft.included)
        .accessibilityElement(children: .contain)
    }
}
