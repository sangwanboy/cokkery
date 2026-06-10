import SwiftUI
import UIKit

struct ChatDrawer: View {
    @Bindable var chat: ChatViewModel
    @Binding var isExpanded: Bool
    /// Step-aware action chips from CookingViewModel. Passed in so ChatDrawer
    /// stays decoupled from CookingViewModel.
    var quickChips: [String] = ContextualChipService.fallback
    /// The amount the keyboard is currently occluding the screen. The parent CookingModeView
    /// observes keyboard notifications and passes it in so we can keep the drawer from running
    /// past the top of the device when the keyboard is up.
    var keyboardHeight: CGFloat = 0

    @State private var inputText: String = ""
    @State private var pendingImageJPEG: Data? = nil
    @State private var showCamera: Bool = false
    @FocusState private var inputFocused: Bool
    @State private var connectivity = ConnectivityMonitor.shared

    /// Resting drawer height (between drags). Drag delta is layered on top via
    /// `@GestureState dragDelta` which auto-resets to 0 on gesture end — that removes
    /// the manual "captured start height + reset on end" bookkeeping that was producing
    /// the snap-back glitch when releasing.
    @State private var restingHeight: CGFloat = 168
    @GestureState private var dragDelta: CGFloat = 0
    @AppStorage("chatDrawer.preferredExpandedHeight") private var preferredExpandedHeight: Double = 420

    private let collapsedHeight: CGFloat = 168
    private let maxAllowedHeight: CGFloat = 700
    private let expandThreshold: CGFloat = 32

    /// Reserve space for status bar + top bar + step card so the drawer never reaches the top
    /// of the screen. Combined with `keyboardHeight`, this caps the expanded height to what
    /// actually fits on-device — preventing the "goes off the top" symptom.
    private var availableHeight: CGFloat {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow })?.screen.bounds.height }
            .first ?? 932
        let reservedTop: CGFloat = 240
        return max(collapsedHeight, min(maxAllowedHeight, screen - keyboardHeight - reservedTop))
    }

    private func clamped(_ value: CGFloat) -> CGFloat {
        max(collapsedHeight, min(availableHeight, value))
    }

    /// Live height = rest + drag delta, clamped. During a drag, dragDelta is non-zero
    /// (negative when dragging up to grow). When the gesture ends, dragDelta auto-resets
    /// to 0 and `restingHeight` is snapped in `onEnded` below.
    private var liveHeight: CGFloat {
        clamped(restingHeight - dragDelta)
    }

    var body: some View {
        VStack(spacing: 0) {
            grabHandle
            content
        }
        .frame(maxWidth: .infinity)
        .frame(height: liveHeight)
        .background(
            UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: 20, bottomLeading: 0, bottomTrailing: 0, topTrailing: 20),
                style: .continuous
            )
            .fill(AppColor.backgroundElevated)
            .ignoresSafeArea(.container, edges: .bottom)
        )
        .shadow(color: Color(hex: "1C1A17").opacity(0.08), radius: 16, x: 0, y: -4)
        // Spring only on resting-height changes (tap-toggle / focus-expand). Drag delta
        // updates pass-through with no animation so the drawer tracks the finger 1:1.
        .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.86), value: restingHeight)
        .onAppear {
            restingHeight = isExpanded ? clamped(CGFloat(preferredExpandedHeight)) : collapsedHeight
        }
        // External callers (e.g. tapping the input field) still drive the binary
        // `isExpanded` flag; mirror it onto the resting height.
        .onChange(of: isExpanded) { _, exp in
            restingHeight = exp ? clamped(CGFloat(preferredExpandedHeight)) : collapsedHeight
        }
        .onChange(of: inputFocused) { _, focused in
            if focused && !isExpanded { isExpanded = true }
        }
        // Keyboard appearing should also pull the drawer up if we're collapsed.
        .onChange(of: keyboardHeight) { _, _ in
            if isExpanded {
                restingHeight = clamped(restingHeight)
            }
        }
    }

    private var grabHandle: some View {
        VStack(spacing: 4) {
            Capsule()
                .fill(AppColor.paper400)
                .frame(width: 44, height: 5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            isExpanded.toggle()
            inputFocused = isExpanded
        }
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($dragDelta) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    let proposed = clamped(restingHeight - value.translation.height)
                    let nowExpanded = proposed > collapsedHeight + expandThreshold
                    restingHeight = proposed
                    isExpanded = nowExpanded
                    if nowExpanded {
                        preferredExpandedHeight = Double(proposed)
                    } else {
                        inputFocused = false
                    }
                }
        )
        .accessibilityElement()
        .accessibilityLabel(isExpanded ? "Resize or collapse chat" : "Resize or expand chat")
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { direction in
            let step: CGFloat = 80
            let target = direction == .increment ? restingHeight + step : restingHeight - step
            restingHeight = clamped(target)
            isExpanded = restingHeight > collapsedHeight + expandThreshold
            if isExpanded { preferredExpandedHeight = Double(restingHeight) }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if !connectivity.isOnline {
                offlineBanner
            }
            messagesArea
            if isExpanded {
                quickChipRow
            }
            if pendingImageJPEG != nil {
                pendingImagePreview
            }
            inputBar
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .fullScreenCover(isPresented: $showCamera) {
            CameraImagePicker { data in
                showCamera = false
                guard let data else { return }
                // Downscale large captures to keep payload size + first-token latency
                // reasonable. JPEG-recompress at 0.8 quality if larger than ~1.2MB.
                if data.count > 1_200_000, let img = UIImage(data: data),
                   let smaller = img.jpegData(compressionQuality: 0.8) {
                    pendingImageJPEG = smaller
                } else {
                    pendingImageJPEG = data
                }
                if !isExpanded { isExpanded = true }
            }
            .ignoresSafeArea()
        }
    }

    private var pendingImagePreview: some View {
        HStack(spacing: 8) {
            if let data = pendingImageJPEG, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Photo attached")
                    .font(AppFont.text(13, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Ask the chef anything about it")
                    .font(AppFont.text(11, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
            }
            Spacer(minLength: 0)
            Button {
                pendingImageJPEG = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(AppColor.textMuted)
            }
            .accessibilityLabel("Remove attached photo")
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppColor.paper200)
        )
        .padding(.top, 8)
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash").font(.system(size: 12, weight: .semibold))
            Text("You're offline. The recipe and timer still work; chat needs a connection.")
                .font(AppFont.text(12, weight: .medium))
                .lineLimit(2)
        }
        .foregroundStyle(AppColor.warningOnTint)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.warningTint)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous))
        .padding(.bottom, 6)
    }

    private var messagesArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if chat.messages.isEmpty {
                        defaultGreeting
                    } else {
                        ForEach(chat.messages) { msg in
                            ChatBubble(role: msg.role, content: msg.content, imageJPEG: msg.imageJPEG)
                                .id(msg.id)
                        }
                        if chat.isStreaming, chat.messages.last?.content.isEmpty == true {
                            TypingIndicator()
                                .padding(.top, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.messages.count) { _, _ in
                if let last = chat.messages.last {
                    withAnimation(AppMotion.spring) { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private var defaultGreeting: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Cookery")
                .font(AppFont.text(9, weight: .bold))
                .foregroundStyle(AppColor.accent)
                .textCase(.uppercase)
                .kerning(0.6)
            Text("Ask anything about this step — substitutes, technique, timing.")
                .font(AppFont.text(14, weight: .regular))
                .foregroundStyle(AppColor.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(AppColor.paper200)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var quickChipRow: some View {
        HStack(spacing: 6) {
            ForEach(quickChips, id: \.self) { chip in
                Pill(title: chip, action: {
                    chat.send(chip)
                })
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask the chef…", text: $inputText, axis: .horizontal)
                .font(AppFont.text(14, weight: .regular))
                .foregroundStyle(AppColor.textPrimary)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit(sendInput)
                .padding(.leading, 14)
                .frame(minHeight: 38)

            Button {
                showCamera = true
            } label: {
                Image(systemName: pendingImageJPEG == nil ? "camera.fill" : "camera.circle.fill")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(pendingImageJPEG == nil ? AppColor.textMuted : AppColor.accent)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel(pendingImageJPEG == nil ? "Take photo" : "Retake photo")

            Button(action: sendInput) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(canSend ? AppColor.accent : AppColor.accent.opacity(0.4)))
            }
            .accessibilityLabel("Send message")
            .disabled(!canSend || chat.isStreaming)
        }
        .padding(.trailing, 6)
        .background(
            Capsule().fill(AppColor.background)
        )
        .overlay(
            Capsule().strokeBorder(AppColor.hairline, lineWidth: 1)
        )
        .padding(.top, 10)
    }

    private var canSend: Bool {
        !inputText.isEmpty || pendingImageJPEG != nil
    }

    private func sendInput() {
        let text = inputText
        let image = pendingImageJPEG
        guard !text.isEmpty || image != nil else { return }
        inputText = ""
        pendingImageJPEG = nil
        chat.send(text, imageJPEG: image)
    }
}

/// Thin SwiftUI wrapper around `UIImagePickerController` set to `sourceType = .camera`.
/// Returns the JPEG bytes (or nil if cancelled) via the `onCapture` closure. The system
/// presents iOS's stock camera UI with retake / use-photo confirmation flow.
struct CameraImagePicker: UIViewControllerRepresentable {
    let onCapture: (Data?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
        } else {
            // Simulator falls back to gallery so debugging still works without a real device.
            picker.sourceType = .photoLibrary
        }
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (Data?) -> Void
        init(onCapture: @escaping (Data?) -> Void) { self.onCapture = onCapture }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            let image = info[.originalImage] as? UIImage
            let data = image?.jpegData(compressionQuality: 0.85)
            onCapture(data)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCapture(nil)
        }
    }
}
