import SwiftUI
import SwiftData

/// Editable session detail sheet — shows cook date, recipe name, star rating editor,
/// and notes editor. Works even when the Recipe row was deleted because it reads only
/// from the CookingSession (recipeName is denormalized).
///
/// Opened from:
/// - HistoryView: tapping a rating badge on a completed session (B1)
/// - HistoryView: tapping a row whose recipe was deleted (B3 dead-end repair)
struct SessionDetailSheet: View {
    let session: CookingSession
    let context: ModelContext
    @State private var editRating: Int
    @State private var editNotes: String
    @Environment(\.dismiss) private var dismiss

    init(session: CookingSession, context: ModelContext) {
        self.session = session
        self.context = context
        _editRating = State(initialValue: session.rating ?? 0)
        _editNotes = State(initialValue: session.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(session.recipeName)
                    .font(AppFont.display(22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(session.startedAt.formatted(date: .long, time: .shortened))
                    .font(AppFont.text(13, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)

                // Star editor
                HStack(spacing: 14) {
                    ForEach(1...5, id: \.self) { star in
                        Image(systemName: editRating >= star ? "star.fill" : "star")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(editRating >= star ? AppColor.accent : AppColor.textMuted)
                            .onTapGesture {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                editRating = star
                            }
                    }
                }

                // Notes editor
                TextEditor(text: $editNotes)
                    .font(AppFont.text(14, weight: .regular))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(minHeight: 80)
                    .padding(AppSpacing.sm)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Cook notes")
                    .accessibilityHint("What you'd change next time")

                Spacer()
            }
            .padding(AppSpacing.edge)
            .background(AppColor.background.ignoresSafeArea())
            .navigationTitle("Cook notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        session.rating = editRating == 0 ? nil : editRating
                        session.notes = editNotes.isEmpty ? nil : editNotes
                        save(context)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
