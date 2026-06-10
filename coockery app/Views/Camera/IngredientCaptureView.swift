import SwiftUI
import PhotosUI
import AVFoundation

struct IngredientCaptureView: View {
    let onCapture: (Data) -> Void
    var onTextSearch: (String) -> Void = { _ in }
    let onCancel: () -> Void
    var promptText: String = "Lay your ingredients out clearly"
    /// When true, hides the "Or tell me what to cook" dish-search field. Used
    /// in doneness-check mode where the user is photographing a dish, not searching.
    var hideDishField: Bool = false

    @State private var camera = CameraController()
    @State private var shutterPressed = false
    @State private var capturedImageData: Data? = nil
    @State private var photoPickerItem: PhotosPickerItem? = nil
    @State private var capturing = false
    @State private var captureError: String? = nil
    @State private var initialized = false
    @State private var dishQuery: String = ""
    @FocusState private var dishFieldFocused: Bool
    @State private var keyboardHeight: CGFloat = 0

    /// When set (via `-CKDebugCaptureImagePath` in Debug builds), the shutter returns this
    /// file's bytes and the AVFoundation permission flow is skipped entirely.
    private var debugCaptureImagePath: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-CKDebugCaptureImagePath"), i + 1 < args.count {
            return args[i + 1]
        }
        #endif
        return nil
    }

    var body: some View {
        ZStack {
            background

            if debugCaptureImagePath != nil {
                // Debug bypass — the background is sufficient, no live camera preview.
                Color.clear
            } else {
                switch camera.authState {
                case .authorized:
                    CameraPreview(session: camera.session)
                        .ignoresSafeArea()
                case .denied, .undetermined:
                    Color.black.ignoresSafeArea()
                }
            }

            CornerBrackets()

            VStack(spacing: 0) {
                topControls
                Text(promptText)
                    .font(AppFont.text(14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: Capsule())
                    .padding(.top, 16)
                Spacer()

                if let data = capturedImageData {
                    reviewPanel(data: data)
                        .padding(.bottom, 24)
                } else {
                    VStack(spacing: 14) {
                        if let errMsg = captureError {
                            captureErrorBanner(message: errMsg)
                        }
                        if !hideDishField {
                            dishSearchField
                        }
                        if camera.authState == .authorized || debugCaptureImagePath != nil {
                            captureControls
                        } else if camera.authState == .denied {
                            // Single error surface — replaces the old split-brain
                            // (deniedOverlay in the background + libraryFallback in controls).
                            cameraDeniedPanel
                        }
                    }
                    // Modal presentation — no tab bar to clear. Tight bottom inset
                    // keeps the controls close to the home-indicator without crowding it,
                    // and frees the middle of the screen for the viewfinder.
                    .padding(.bottom, max(28, keyboardHeight + 24))
                    .animation(.easeOut(duration: 0.25), value: keyboardHeight)
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                let keyWindow = UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow }) }
                    .first
                let screenHeight = keyWindow?.windowScene?.screen.bounds.height ?? frame.origin.y + frame.height
                let bottomInset = keyWindow?.safeAreaInsets.bottom ?? 0
                keyboardHeight = max(0, screenHeight - frame.origin.y - bottomInset)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
        .task {
            guard !initialized else { return }
            initialized = true
            // The app's UI is locked to portrait, but we want photo capture to respect the
            // physical device orientation so the user can frame a landscape shot. iOS doesn't
            // emit orientation events by default — turn them on for the lifetime of this view.
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            // When the test launches with -CKDebugCaptureImagePath, skip the AVFoundation
            // permission + configuration flow entirely — the shutter will return the test
            // image instead of using a real camera. This keeps UI tests deterministic and
            // sidesteps simulator camera-denied / permission-dialog blockers.
            #if DEBUG
            if debugCaptureImagePath != nil { return }
            #endif
            await camera.requestPermission()
            await camera.configureIfNeeded()
        }
        .onDisappear {
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        .onChange(of: photoPickerItem) { _, item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let resized = ImagePrep.resize(data, maxDimension: 1024, jpegQuality: 0.8) ?? data
                    capturedImageData = resized
                }
            }
        }
    }

    private var background: some View {
        // Dark warm background shown until camera starts (also avoids briefly white preview)
        ZStack {
            Color(hex: "1C1A17").ignoresSafeArea()
            RadialGradient(
                colors: [Color(hex: "3A2A1F"), Color(hex: "1C1A17")],
                center: UnitPoint(x: 0.3, y: 0.3),
                startRadius: 0,
                endRadius: 360
            )
            .ignoresSafeArea()
        }
    }

    private var topControls: some View {
        HStack {
            Button(action: {
                camera.stopRunning()
                onCancel()
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.tint(Color.black.opacity(0.3)), in: Circle())
            }
            .accessibilityLabel("Cancel")
            Spacer()
            Button {
                camera.flashMode = (camera.flashMode == .on ? .off : .on)
            } label: {
                Image(systemName: camera.flashMode == .on ? "bolt.fill" : "bolt.slash.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.tint(Color.black.opacity(0.3)), in: Circle())
            }
            .accessibilityLabel(camera.flashMode == .on ? "Flash on" : "Flash off")
        }
        .padding(.horizontal, 16)
        .padding(.top, 60)
    }

    private var dishSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "fork.knife")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.leading, 14)
            TextField("", text: $dishQuery, prompt: Text("Or tell me what to cook").foregroundStyle(.white.opacity(0.55)))
                .font(AppFont.text(15, weight: .regular))
                .foregroundStyle(.white)
                .tint(.white)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.search)
                .focused($dishFieldFocused)
                .onSubmit(submitDish)
                .padding(.leading, 4)
                .frame(minHeight: 42)
            Button(action: submitDish) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(dishQuery.trimmingCharacters(in: .whitespaces).isEmpty ? AppColor.accent.opacity(0.45) : AppColor.accent))
            }
            .accessibilityLabel("Search recipes for this dish")
            .accessibilityIdentifier("dish-search-submit")
            .disabled(dishQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.trailing, 6)
        }
        .glassEffect(.regular.tint(Color.black.opacity(0.3)), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 24)
    }

    private func submitDish() {
        let trimmed = dishQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        dishFieldFocused = false
        camera.stopRunning()
        onTextSearch(trimmed)
    }

    private var captureControls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 36) {
                // Gallery picker — symmetric to flash, sits to the left of the shutter
                PhotosPicker(selection: $photoPickerItem, matching: .images) {
                    ZStack {
                        Circle()
                            .strokeBorder(Color.white.opacity(0.5), lineWidth: 2)
                            .frame(width: 56, height: 56)
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundStyle(.white)
                    }
                }
                .accessibilityLabel("Pick from library")
                .accessibilityIdentifier("pick-from-library")

                shutterButton

                // Symmetric spacer-button so the shutter stays visually centered
                Color.clear.frame(width: 56, height: 56)
            }
        }
    }

    private var shutterButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            capture()
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(Color.white.opacity(0.6), lineWidth: 4)
                    .frame(width: 76, height: 76)
                Circle()
                    .fill(.white)
                    .frame(width: 60, height: 60)
            }
            .scaleEffect(shutterPressed || capturing ? AppMotion.pressedScale : 1.0)
            .animation(AppMotion.press, value: shutterPressed)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in shutterPressed = true }
                .onEnded { _ in shutterPressed = false }
        )
        .disabled(capturing)
        .accessibilityLabel("Take photo")
        .accessibilityIdentifier("camera-shutter")
    }

    /// Unified denied surface — replaces the old split-brain of `deniedOverlay` (fullscreen
    /// black overlay) + `libraryFallback` (controls-area text), which resulted in two
    /// concurrent "access denied" error surfaces.
    private var cameraDeniedPanel: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 32))
                .foregroundStyle(.white.opacity(0.6))
            Text("Camera access denied")
                .font(AppFont.text(16, weight: .semibold))
                .foregroundStyle(.white)
            Text("Enable camera access in Settings, or choose a photo from your library.")
                .font(AppFont.text(13, weight: .regular))
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            HStack(spacing: 12) {
                PhotosPicker(selection: $photoPickerItem, matching: .images) {
                    Text("Choose photo")
                        .font(AppFont.text(14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(AppColor.accent))
                }
                .accessibilityLabel("Pick from library")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(AppFont.text(14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .glassEffect(.regular.tint(Color.black.opacity(0.3)), in: Capsule())
            }
        }
        .padding(.horizontal, 24)
    }

    private func captureErrorBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(AppFont.text(13, weight: .regular))
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer()
            Button {
                captureError = nil
                capturing = false
            } label: {
                Text("Retry")
                    .font(AppFont.text(13, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular.tint(Color.black.opacity(0.5)), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 24)
    }

    private func reviewPanel(data: Data) -> some View {
        VStack(spacing: 16) {
            if let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 220, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
                    .appShadow(.cardLg)
            }
            HStack(spacing: 12) {
                SecondaryButton("Retake") {
                    capturedImageData = nil
                    photoPickerItem = nil
                }
                Button {
                    if let data = capturedImageData {
                        camera.stopRunning()
                        onCapture(data)
                    }
                } label: {
                    Text("Use this")
                        .font(AppFont.text(15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(AppColor.accent))
                }
                .accessibilityLabel("Use this photo")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func capture() {
        capturing = true
        Task {
            #if DEBUG
            // UI-test hook: if launched with -CKDebugCaptureImagePath <path>, return that file's bytes
            // instead of attempting a real camera capture. Simulator has no real camera.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-CKDebugCaptureImagePath"), i + 1 < args.count,
               let data = try? Data(contentsOf: URL(fileURLWithPath: args[i + 1])) {
                let resized = ImagePrep.resize(data, maxDimension: 1024, jpegQuality: 0.8) ?? data
                capturedImageData = resized
                capturing = false
                return
            }
            #endif
            do {
                let data = try await camera.capturePhoto()
                capturedImageData = data
                captureError = nil
            } catch {
                // Show a retry affordance rather than silently failing.
                captureError = "Photo capture failed — try again or choose from your library."
            }
            capturing = false
        }
    }
}

#Preview {
    IngredientCaptureView(onCapture: { _ in }, onCancel: {})
}
