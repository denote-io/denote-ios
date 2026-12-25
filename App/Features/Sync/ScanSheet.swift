import AVFoundation
import SwiftUI

/// Scans a pairing code. Frames are read on the device and never stored.
struct ScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var access = Access.asking
    let onCode: (String) -> Void

    private enum Access { case asking, allowed, denied, noCamera }

    var body: some View {
        NavigationStack {
            Group {
                switch access {
                case .asking:
                    ProgressView()
                case .allowed:
                    ScannerView(onCode: onCode)
                        .ignoresSafeArea(edges: .bottom)
                        .accessibilityLabel("Camera. Point it at the QR code on your computer.")
                case .denied:
                    ContentUnavailableView(
                        "No camera access",
                        systemImage: "video.slash",
                        description: Text("Allow the camera for Denote in Settings, or enter the code instead.")
                    )
                case .noCamera:
                    ContentUnavailableView(
                        "No camera",
                        systemImage: "video.slash",
                        description: Text("Enter the code instead.")
                    )
                }
            }
            .navigationTitle("Scan QR code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .task {
            if AVCaptureDevice.default(for: .video) == nil {
                access = .noCamera
            } else {
                access = await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
            }
        }
    }
}

private struct ScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController { ScannerController(onCode: onCode) }
    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

private final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let camera = Camera()
    private let onCode: (String) -> Void
    private var preview: AVCaptureVideoPreviewLayer?
    private var found = false

    init(onCode: @escaping (String) -> Void) {
        self.onCode = onCode
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let layer = AVCaptureVideoPreviewLayer(session: camera.session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer
        camera.start(delegate: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        camera.stop()
    }

    // The delegate queue is the main queue.
    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput objects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        let codes = objects.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
        guard !found, let code = codes.first(where: PairingCode.isValid) else { return }
        found = true
        camera.stop()
        onCode(code)
    }
}

/// Runs the capture session on its own queue, because starting and stopping it block.
nonisolated private final class Camera: @unchecked Sendable {
    // The session is only changed on `queue`; the preview layer just reads it.
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "dev.mbianchi.denote.camera")

    func start(delegate: any AVCaptureMetadataOutputObjectsDelegate & Sendable) {
        queue.async { [self] in
            session.beginConfiguration()
            let output = AVCaptureMetadataOutput()
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input), session.canAddOutput(output)
            else {
                session.commitConfiguration()
                Log.app.error("The camera cannot be used for scanning")
                return
            }
            session.addInput(input)
            session.addOutput(output)
            output.setMetadataObjectsDelegate(delegate, queue: .main)
            output.metadataObjectTypes = [.qr]
            session.commitConfiguration()
            session.startRunning()
        }
    }

    func stop() {
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }
}
