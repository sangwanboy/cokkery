import SwiftUI
import UIKit
@preconcurrency import AVFoundation

/// Wraps an AVCaptureVideoPreviewLayer inside a UIView so SwiftUI can host it.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.videoPreviewLayer.session = session
        v.videoPreviewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// Backing controller that owns the AVCaptureSession and exposes capture/flash hooks.
@MainActor
@Observable
final class CameraController: NSObject {
    enum AuthState { case undetermined, authorized, denied }
    enum FlashMode { case off, on }

    nonisolated(unsafe) let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "cokkery.camera.queue")
    nonisolated(unsafe) private let photoOutput = AVCapturePhotoOutput()

    private(set) var authState: AuthState = .undetermined
    private(set) var isConfigured = false
    var flashMode: FlashMode = .off

    private var photoContinuation: CheckedContinuation<Data, Error>?

    func requestPermission() async {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            authState = .authorized
        case .denied, .restricted:
            authState = .denied
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            authState = granted ? .authorized : .denied
        @unknown default:
            authState = .denied
        }
    }

    func configureIfNeeded() async {
        guard authState == .authorized, !isConfigured else { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                guard let self = self else { cont.resume(); return }
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device),
                   self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                }
                self.session.commitConfiguration()
                cont.resume()
            }
        }
        isConfigured = true
        startRunning()
    }

    func startRunning() {
        queue.async { [weak self] in
            guard let self = self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func stopRunning() {
        queue.async { [weak self] in
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func capturePhoto() async throws -> Data {
        // The app's UI is locked to portrait, but the user may physically rotate the phone
        // to frame a landscape shot. Snap the AVFoundation rotation angle to the current
        // device orientation just before capture so the photo's pixel orientation matches
        // what they see through the lens.
        let angle = Self.captureRotationAngle()
        return try await withCheckedThrowingContinuation { cont in
            self.photoContinuation = cont
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(self.flashMode == .on ? .on : .off) {
                settings.flashMode = self.flashMode == .on ? .on : .off
            }
            queue.async { [weak self] in
                guard let self = self else { return }
                if let connection = self.photoOutput.connection(with: .video),
                   connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    /// Maps the current physical device orientation to the AVFoundation rotation angle for
    /// the back camera. Defaults to portrait (90°) when face-up / unknown.
    @MainActor
    private static func captureRotationAngle() -> CGFloat {
        let orientation = UIDevice.current.orientation
        switch orientation {
        case .portrait:            return 90
        case .portraitUpsideDown:  return 270
        case .landscapeLeft:       return 0    // home button right (device rotated CCW)
        case .landscapeRight:      return 180  // home button left  (device rotated CW)
        default:                   return 90
        }
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        Task { @MainActor in
            if let err = error {
                self.photoContinuation?.resume(throwing: err)
            } else if let data = photo.fileDataRepresentation() {
                let resized = ImagePrep.resize(data, maxDimension: 1024, jpegQuality: 0.8) ?? data
                self.photoContinuation?.resume(returning: resized)
            } else {
                self.photoContinuation?.resume(throwing: NSError(domain: "Cokkery", code: -1))
            }
            self.photoContinuation = nil
        }
    }
}

enum ImagePrep {
    static func resize(_ data: Data, maxDimension: CGFloat, jpegQuality: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let largest = max(image.size.width, image.size.height)
        guard largest > maxDimension else { return image.jpegData(compressionQuality: jpegQuality) }
        let scale = maxDimension / largest
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: jpegQuality)
    }
}
