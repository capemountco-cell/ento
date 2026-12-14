import SwiftUI
import AVFoundation
import EntoCore

/// Live camera preview that reports the first barcode or QR code it sees.
struct CameraScanner: UIViewControllerRepresentable {
    var torch: Bool
    var onCode: (String) -> Void
    var onUnavailable: () -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        controller.onUnavailable = onUnavailable
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {
        controller.setTorch(torch)
    }
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onUnavailable: (() -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var device: AVCaptureDevice?
    private var lastCode = ""
    private var lastTime = Date.distantPast
    private let queue = DispatchQueue(label: "ento.scanner")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { granted ? self.configure() : self.onUnavailable?() }
            }
        default: onUnavailable?()
        }
    }

    private func configure() {
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else {
            onUnavailable?()
            return
        }
        device = camera
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { onUnavailable?(); return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        let wanted: [AVMetadataObject.ObjectType] = [.qr, .ean13, .ean8, .upce, .code128, .code39, .code93, .itf14,
                                                     .interleaved2of5, .dataMatrix, .pdf417, .aztec]
        output.metadataObjectTypes = wanted.filter { output.availableMetadataObjectTypes.contains($0) }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        queue.async { [session] in session.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    func setTorch(_ on: Bool) {
        guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, !code.isEmpty else { return }
        // Ignore the same code seen again within two seconds.
        if code == lastCode && Date().timeIntervalSince(lastTime) < 2 { return }
        lastCode = code
        lastTime = Date()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCode?(code)
    }
}

/// Full-screen scanner with a torch and manual entry. Calls back with the raw code.
struct ScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title = "Scan"
    var dismissOnScan = true
    var onCode: (String) -> Void

    @State private var torch = false
    @State private var unavailable = false
    @State private var manual = ""
    @FocusState private var typing: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if unavailable {
                VStack(spacing: 10) {
                    Image(systemName: "camera.fill").font(.largeTitle)
                    Text("Camera Unavailable").font(.title3.weight(.semibold))
                    Text("Allow camera access in Settings, or type the code below.")
                        .font(.subheadline).multilineTextAlignment(.center).opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(40)
            } else {
                CameraScanner(torch: torch, onCode: deliver) { unavailable = true }
                    .ignoresSafeArea()
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.9), lineWidth: 3)
                    .frame(maxWidth: 320)
                    .frame(height: 210)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 120)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Text(title).font(.headline)
                    if !unavailable {
                        Text("Hold a barcode or QR code inside the frame").font(.subheadline).opacity(0.85)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 12)
                Spacer()
                HStack(spacing: 8) {
                    TextField("Enter code manually", text: $manual)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit(submitManual)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 50)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("Use", action: submitManual)
                        .font(.headline)
                        .frame(minWidth: 64, minHeight: 50)
                        .background(Color.brandBlue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                        .disabled(manual.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 16)
                // Close and torch sit at the bottom, where the thumb already is.
                HStack(spacing: 12) {
                    barButton("Close", symbol: "xmark") { dismiss() }
                    if !unavailable {
                        barButton(torch ? "Torch On" : "Torch", symbol: torch ? "flashlight.on.fill" : "flashlight.off.fill") {
                            torch.toggle()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
    }

    private func barButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .environment(\.colorScheme, .dark)
                .contentShape(Rectangle())
        }
    }

    private func submitManual() {
        let code = manual.trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty else { return }
        manual = ""
        deliver(code)
    }

    private func deliver(_ code: String) {
        onCode(code)
        if dismissOnScan { dismiss() }
    }
}

enum ScanResult {
    case found(Item)
    case create(String)
}

/// Scan to find an item; offers to add a new one when the code is unknown.
struct ScanFlow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var allowCreate = true
    var onResult: (ScanResult) -> Void

    @State private var unknown: String?

    var body: some View {
        ScannerSheet(title: "Scan to Find", dismissOnScan: false) { code in
            if let item = store.data.item(withCode: code) {
                dismiss()
                // Let the scanner finish closing before the caller navigates or presents.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onResult(.found(item)) }
            } else {
                unknown = code
            }
        }
        .alert("No Item Found", isPresented: Binding(get: { unknown != nil }, set: { if !$0 { unknown = nil } })) {
            if allowCreate && store.can.canEdit {
                Button("Add New Item") {
                    let code = unknown ?? ""
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onResult(.create(code)) }
                }
            }
            Button("Scan Again", role: .cancel) {}
        } message: {
            Text("Nothing in this inventory matches “\(unknown ?? "")”.")
        }
    }
}
