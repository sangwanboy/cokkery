import SwiftUI

struct GhostButton: View {
    let title: String
    var systemIcon: String? = nil
    var tone: Tone = .accent
    let action: () -> Void

    enum Tone {
        case accent, muted
        var color: Color {
            switch self {
            case .accent: return AppColor.accent
            case .muted:  return AppColor.textMuted
            }
        }
    }

    init(_ title: String, systemIcon: String? = nil, tone: Tone = .accent, action: @escaping () -> Void) {
        self.title = title
        self.systemIcon = systemIcon
        self.tone = tone
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = systemIcon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(AppFont.text(15, weight: .semibold))
            }
            .foregroundStyle(tone.color)
            .padding(.horizontal, 12)
            .frame(minHeight: AppSpacing.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}

#Preview {
    HStack(spacing: 16) {
        GhostButton("Check with photo", systemIcon: "camera", action: {})
        GhostButton("Skip check", tone: .muted, action: {})
    }
    .padding()
    .background(AppColor.background)
}
