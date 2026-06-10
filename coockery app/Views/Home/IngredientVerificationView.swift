import SwiftUI

/// Shown after `analyzeIngredients` returns and BEFORE recipe suggestions run, so the user
/// can verify the detected list, remove things the AI mis-identified, and add anything the
/// camera missed. Tapping "Find recipes" advances the flow.
struct IngredientVerificationView: View {
    @Binding var ingredients: [IngredientDTO]
    let onFindRecipes: () -> Void
    let onCancel: () -> Void

    @State private var newIngredient: String = ""
    @FocusState private var addFieldFocused: Bool
    /// The ingredient currently being edited inline (tap-to-edit).
    @State private var editingIngredient: IngredientDTO.ID? = nil
    @State private var editingText: String = ""
    @FocusState private var editFieldFocused: Bool

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        chipsSection
                        addRow
                    }
                    .padding(.horizontal, AppSpacing.edge)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                bottomBar
            }
        }
    }

    // MARK: - Components

    private var topBar: some View {
        HStack {
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Cancel")
            Spacer()
            Text("\(ingredients.count) ingredients")
                .font(AppFont.text(13, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, AppSpacing.edge)
        .padding(.top, 50)
        .padding(.bottom, 4)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Check the list")
                .font(AppFont.title1)
                .foregroundStyle(AppColor.textPrimary)
                .kerning(-0.6)
            Text("Remove anything wrong, add anything I missed. I'll only suggest recipes that fit.")
                .font(AppFont.text(14, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chipsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("From your photo")
                    .font(AppFont.text(11, weight: .bold))
                    .textCase(.uppercase)
                    .kerning(0.8)
                    .foregroundStyle(AppColor.textMuted)
                Spacer()
            }
            if ingredients.isEmpty {
                Text("No ingredients yet — add some below.")
                    .font(AppFont.text(13, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.vertical, 12)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(ingredients) { ing in
                        removableChip(ing)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func removableChip(_ ing: IngredientDTO) -> some View {
        if editingIngredient == ing.id {
            // Inline edit field — replaces the chip while editing.
            HStack(spacing: 4) {
                TextField("", text: $editingText)
                    .font(AppFont.text(14, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .tint(AppColor.accent)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .focused($editFieldFocused)
                    .onSubmit { commitEdit(for: ing) }
                    .frame(minWidth: 60)
                Button {
                    commitEdit(for: ing)
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(AppColor.accent)
                }
                .accessibilityLabel("Save edit for \(ing.name)")
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(Capsule().fill(AppColor.backgroundElevated))
            .overlay(Capsule().strokeBorder(AppColor.accent.opacity(0.5), lineWidth: 1.5))
            .onAppear { editFieldFocused = true }
        } else {
            HStack(spacing: 6) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    editingText = ing.name
                    editingIngredient = ing.id
                } label: {
                    Text(ing.name)
                        .font(AppFont.text(14, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(ing.name)")
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(.init(duration: 0.25, bounce: 0.25))) {
                        ingredients.removeAll(where: { $0.id == ing.id })
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
                .accessibilityLabel("Remove \(ing.name)")
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(Capsule().fill(AppColor.backgroundElevated))
            .overlay(Capsule().strokeBorder(AppColor.hairline, lineWidth: 1))
        }
    }

    private func commitEdit(for ing: IngredientDTO) {
        let trimmed = editingText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !trimmed.isEmpty, let idx = ingredients.firstIndex(where: { $0.id == ing.id }) {
            withAnimation(.spring(.init(duration: 0.2, bounce: 0.2))) {
                ingredients[idx] = IngredientDTO(name: trimmed, confidence: ing.confidence)
            }
        }
        editingIngredient = nil
        editingText = ""
    }

    private var addRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add an ingredient")
                .font(AppFont.text(11, weight: .bold))
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundStyle(AppColor.textMuted)
            HStack(spacing: 8) {
                TextField("", text: $newIngredient,
                          prompt: Text("e.g. paneer").foregroundStyle(AppColor.textMuted))
                    .font(AppFont.text(15, weight: .regular))
                    .foregroundStyle(AppColor.textPrimary)
                    .tint(AppColor.accent)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .focused($addFieldFocused)
                    .onSubmit(addIngredient)
                    .padding(.leading, 14)
                    .frame(minHeight: 44)
                Button(action: addIngredient) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(canAdd ? AppColor.accent : AppColor.accent.opacity(0.4)))
                }
                .padding(.trailing, 6)
                .disabled(!canAdd)
                .accessibilityLabel("Add ingredient")
            }
            .background(Capsule().fill(AppColor.backgroundElevated))
            .overlay(Capsule().strokeBorder(AppColor.hairline, lineWidth: 1))
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(AppColor.hairline).frame(height: 0.5)
            PrimaryButton(
                ingredients.isEmpty ? "Add at least one ingredient" : "Find recipes",
                trailingText: ingredients.isEmpty ? nil : "→",
                isDisabled: ingredients.isEmpty,
                action: onFindRecipes
            )
            .padding(.horizontal, AppSpacing.edge)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(AppColor.background.ignoresSafeArea())
    }

    // MARK: - Helpers

    private var canAdd: Bool {
        !newIngredient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func addIngredient() {
        let name = newIngredient.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        // De-dupe by case-insensitive name.
        if ingredients.contains(where: { $0.name.lowercased() == name }) {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            newIngredient = ""
            return
        }
        withAnimation(.spring(.init(duration: 0.3, bounce: 0.3))) {
            ingredients.append(IngredientDTO(name: name, confidence: 1.0))
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        newIngredient = ""
    }
}

#Preview {
    @Previewable @State var sample: [IngredientDTO] = [
        IngredientDTO(name: "tomato"),
        IngredientDTO(name: "onion"),
        IngredientDTO(name: "garlic"),
        IngredientDTO(name: "olive oil")
    ]
    return IngredientVerificationView(
        ingredients: $sample,
        onFindRecipes: {},
        onCancel: {}
    )
}
