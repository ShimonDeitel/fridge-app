import AVFoundation
import PencilKit
import SwiftUI
import UIKit

/// The in-app camera: a square viewfinder, front or back lens, one shot at a time.
final class CameraController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    @Published var authorized: Bool?
    @Published var position: AVCaptureDevice.Position = .back

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "fridge.camera")
    private var input: AVCaptureDeviceInput?
    private var configured = false
    private var completion: ((UIImage?) -> Void)?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorized = true
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.authorized = granted
                    if granted { self.run() }
                }
            }
        default:
            authorized = false
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func run() {
        let position = self.position
        queue.async {
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo
                self.attach(position)
                if self.session.canAddOutput(self.output) { self.session.addOutput(self.output) }
                self.session.commitConfiguration()
                self.configured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    private func attach(_ position: AVCaptureDevice.Position) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: device) else { return }
        if let input { session.removeInput(input) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
        } else if let input {
            session.addInput(input)
        }
    }

    func flip() {
        let next: AVCaptureDevice.Position = position == .back ? .front : .back
        position = next
        queue.async {
            self.session.beginConfiguration()
            self.attach(next)
            self.session.commitConfiguration()
        }
    }

    func capture(_ done: @escaping (UIImage?) -> Void) {
        completion = done
        let mirrored = position == .front
        queue.async {
            guard self.session.isRunning else {
                DispatchQueue.main.async { self.completion?(nil); self.completion = nil }
                return
            }
            if let connection = self.output.connection(with: .video) {
                if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = mirrored
                }
            }
            self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        DispatchQueue.main.async {
            self.completion?(image)
            self.completion = nil
        }
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// The handwriting strip at the bottom of the card. Always light, so ink stays dark on white paper.
struct HandwritingCanvas: UIViewRepresentable {
    let canvas: PKCanvasView
    @Binding var hasInk: Bool

    func makeCoordinator() -> Coordinator { Coordinator(hasInk: $hasInk) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var hasInk: Binding<Bool>
        init(hasInk: Binding<Bool>) { self.hasInk = hasInk }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            let inked = !canvasView.drawing.strokes.isEmpty
            if hasInk.wrappedValue != inked { hasInk.wrappedValue = inked }
        }
    }

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.delegate = context.coordinator
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1), width: 5)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.isScrollEnabled = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {}
}
