import SwiftUI

struct ChatBubble: View {
    let role: ChatRole
    let content: String
    var imageJPEG: Data? = nil

    var body: some View {
        HStack {
            if role == .user { Spacer(minLength: 40) }
            VStack(alignment: role == .user ? .trailing : .leading, spacing: 6) {
                if let data = imageJPEG, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 220, height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if !content.isEmpty {
                    Text(content)
                        .font(AppFont.text(15, weight: .regular))
                        .foregroundStyle(role == .user ? AppColor.textOnAccent : AppColor.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(bubbleBackground)
                        .clipShape(bubbleShape)
                        .overlay(
                            Group {
                                if role == .assistant {
                                    bubbleShape.strokeBorder(AppColor.hairline, lineWidth: 1)
                                }
                            }
                        )
                }
            }
            .frame(maxWidth: 280, alignment: role == .user ? .trailing : .leading)
            if role == .assistant { Spacer(minLength: 40) }
        }
    }

    private var bubbleBackground: Color {
        role == .user ? AppColor.accent : AppColor.backgroundElevated
    }

    private var bubbleShape: UnevenRoundedRectangle {
        let radius: CGFloat = AppRadius.bubble
        let small: CGFloat = 4
        if role == .user {
            return UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: radius, bottomLeading: radius, bottomTrailing: small, topTrailing: radius),
                style: .continuous
            )
        } else {
            return UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: radius, bottomLeading: small, bottomTrailing: radius, topTrailing: radius),
                style: .continuous
            )
        }
    }
}

#Preview {
    VStack(spacing: 8) {
        ChatBubble(role: .assistant, content: "Look for a deep amber crust — about 4 minutes. Don't peek.")
        ChatBubble(role: .user, content: "What does \"fold\" mean exactly?")
        ChatBubble(role: .assistant, content: "Cut down through the center with a spatula, then sweep along the bowl and up.")
    }
    .padding()
    .background(AppColor.background)
}
