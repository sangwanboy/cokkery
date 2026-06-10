import SwiftUI

/// Single pantry item row. Shows name, quantity (if set), category icon,
/// addedAt relative date, and aging tier badge (C1/C2).
struct PantryRowView: View {
    let item: PantryItem

    private var categoryIcon: String {
        switch item.category {
        case .produce:      return "leaf"
        case .dairy:        return "drop"
        case .protein:      return "fork.knife"
        case .pantryStaple: return "cabinet"
        case .other:        return "questionmark.circle"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: categoryIcon)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(AppColor.textMuted)
                .frame(width: 24, alignment: .center)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(AppFont.text(15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    if let label = item.agingLabel {
                        Text(label)
                            .font(AppFont.text(11, weight: .semibold))
                            .foregroundStyle(item.agingColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(item.agingColor.opacity(0.12))
                            .clipShape(Capsule())
                            .accessibilityLabel("\(item.name), \(label)")
                    }
                }
                HStack(spacing: 4) {
                    if let quantity = item.quantity {
                        Text(quantity)
                            .font(AppFont.text(12, weight: .regular))
                            .foregroundStyle(AppColor.textMuted)
                        Text("·")
                            .font(AppFont.text(12, weight: .regular))
                            .foregroundStyle(AppColor.textMuted)
                    }
                    Text(item.addedAt, style: .relative)
                        .font(AppFont.text(12, weight: .regular))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            Spacer()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            var desc = item.name
            if let q = item.quantity { desc += ", \(q)" }
            if let label = item.agingLabel { desc += ", \(label)" }
            return desc
        }())
    }
}
