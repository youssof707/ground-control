import AVFoundation
import SwiftUI
import UIKit

enum CameraAccess: Equatable {
    case unknown
    case authorized
    case denied
    case unavailable

    static var current: CameraAccess {
        guard AVCaptureDevice.default(for: .video) != nil else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .authorized
        case .notDetermined: return .unknown
        default: return .denied
        }
    }

    static func request() async -> CameraAccess {
        guard AVCaptureDevice.default(for: .video) != nil else { return .unavailable }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        return current
    }
}

struct QRScannerView: UIViewRepresentable {
    var active: Bool
    let onCode: (String) -> Void

    func makeCoordinator() -> QRCameraController {
        QRCameraController()
    }

    func makeUIView(context: Context) -> QRPreviewView {
        let view = QRPreviewView()
        view.backgroundColor = UIColor(Theme.Color.shade)
        view.previewLayer.videoGravity = .resizeAspectFill
        context.coordinator.onCode = onCode
        context.coordinator.attach(to: view.previewLayer)
        return view
    }

    func updateUIView(_ view: QRPreviewView, context: Context) {
        context.coordinator.onCode = onCode
        context.coordinator.setActive(active)
    }

    static func dismantleUIView(_ view: QRPreviewView, coordinator: QRCameraController) {
        coordinator.shutdown()
    }
}

final class QRPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}

final class QRCameraController: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "dev.youssof.groundcontrol.camera")
    private var configured = false
    private var wantsRunning = false
    private var lastCode: String?
    private var lastCodeAt = Date.distantPast

    func attach(to layer: AVCaptureVideoPreviewLayer) {
        layer.session = session
        queue.async { [weak self] in self?.configure() }
    }

    func setActive(_ active: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.wantsRunning = active
            guard self.configured else { return }
            if active, !self.session.isRunning {
                self.session.startRunning()
            } else if !active, self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func shutdown() {
        queue.async { [weak self] in
            guard let self else { return }
            self.wantsRunning = false
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure() {
        guard !configured else { return }
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device)
        else { return }
        session.beginConfiguration()
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }
        }
        session.commitConfiguration()
        configured = true
        if wantsRunning { session.startRunning() }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard
            let object = metadataObjects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first,
            let value = object.stringValue
        else { return }
        let now = Date()
        if value == lastCode, now.timeIntervalSince(lastCodeAt) < 2.5 { return }
        lastCode = value
        lastCodeAt = now
        let handler = onCode
        MainActor.assumeIsolated {
            handler?(value)
        }
    }
}
