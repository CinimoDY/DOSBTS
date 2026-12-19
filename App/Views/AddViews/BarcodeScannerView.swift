//
//  BarcodeScannerView.swift
//  DOSBTS
//

import AVFoundation
import SwiftUI

// MARK: - BarcodeScannerView

/// Barcode scanner that auto-navigates to staging plate when OFF API returns a result.
struct BarcodeScannerView: View {
    @EnvironmentObject var store: DirectStore
    @Environment(\.dismiss) var dismiss

    @State private var hasScanned = false

    private var shouldShowStagingPlate: Binding<Bool> {
        Binding(
            get: { store.state.foodAnalysisResult != nil },
            set: { if !$0 { store.dispatch(.setFoodAnalysisResult(result: nil)) } }
        )
    }

    var body: some View {
        ZStack {
            if store.state.foodAnalysisLoading {
                loadingView
            } else if let error = store.state.foodAnalysisError, !error.isEmpty {
                errorView(error)
            } else {
                scannerView
            }
        }
        // Auto-push to staging plate when the OFF lookup populates a result.
        // No .navigationBarHidden: the staging plate's title + Cancel live in the
        // toolbar, which the parent NavigationStack's bar hosts.
        .navigationDestination(isPresented: shouldShowStagingPlate) {
            FoodPhotoAnalysisView()
                .environmentObject(store)
        }
        .dosNavigationTitle("Scan Barcode")
        // Pushed onto the food-entry NavigationStack: suppress the system back
        // button so Cancel is the sole leading control. interactiveDismissDisabled
        // blocks the Log Meal sheet's swipe-down dismissal while the scanner itself
        // is up (so closing it returns to the food list via Cancel/back instead of
        // tearing down the whole sheet). It is scoped to the scanner state
        // (foodAnalysisResult == nil): once a scan succeeds and the staging plate
        // (FoodPhotoAnalysisView) is pushed on top, swipe-to-dismiss is re-enabled
        // there so the user is never trapped — the staging plate's own chrome is
        // tracked separately in DMNC-1185.
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled(store.state.foodAnalysisResult == nil)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel", role: .cancel) {
                    store.dispatch(.setFoodAnalysisResult(result: nil))
                    store.dispatch(.setFoodAnalysisLoading(isLoading: false))
                    dismiss()
                }
                .foregroundStyle(AmberTheme.amber)
            }
        }
        .onDisappear {
            if !hasScanned {
                store.dispatch(.setFoodAnalysisResult(result: nil))
                store.dispatch(.setFoodAnalysisLoading(isLoading: false))
            }
        }
    }

    // MARK: - Scanner

    private var scannerView: some View {
        ZStack {
            AmberTheme.dosBlack.edgesIgnoringSafeArea(.all)

            #if targetEnvironment(simulator)
            // simulatorFallback frames the icon in its own box, so the standalone
            // viewfinder overlay (which only makes sense over a live camera feed)
            // is device-only — avoids the box/icon overlap in the simulator.
            simulatorFallback
            #else
            BarcodeCameraView(caption: "Point camera at barcode", onScan: handleScan)
            #endif
        }
    }

    // MARK: - Loading

    private var loadingView: some View {
        VStack(spacing: DOSSpacing.md) {
            FiguresLoadingView.inline

            Text("Looking up product...")
                .font(DOSTypography.body)
                .foregroundStyle(AmberTheme.amber)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmberTheme.dosBlack)
    }

    // MARK: - Error

    private func errorView(_ error: String) -> some View {
        DOSErrorState(message: error) {
            hasScanned = false
            store.dispatch(.setFoodAnalysisResult(result: nil))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmberTheme.dosBlack)
    }

    // MARK: - Scan Handler

    private func handleScan(_ code: String) {
        guard !hasScanned else { return }
        hasScanned = true
        store.dispatch(.setFoodAnalysisLoading(isLoading: true))
        store.dispatch(.analyzeFoodBarcode(code: code))
    }

    // MARK: - Simulator Fallback

    #if targetEnvironment(simulator)
    @State private var manualBarcode = ""

    private var simulatorFallback: some View {
        VStack(spacing: DOSSpacing.md) {
            // Icon centered inside the framing box (mirrors the on-device viewfinder).
            ZStack {
                Rectangle()
                    .stroke(AmberTheme.amber, lineWidth: 2)
                    .frame(width: 280, height: 120)

                Image(systemName: "barcode.viewfinder")
                    .font(DOSTypography.mono(size: 64))
                    .foregroundStyle(AmberTheme.amber)
            }

            Text("Camera unavailable in simulator")
                .font(DOSTypography.body)
                .foregroundStyle(AmberTheme.amber)

            TextField("Enter barcode", text: $manualBarcode)
                .font(DOSTypography.body)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 250)

            Button("Look Up") {
                let trimmed = manualBarcode.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                handleScan(trimmed)
            }
            .foregroundStyle(AmberTheme.amber)
        }
    }
    #endif
}

// MARK: - AVCaptureSession Scanner (Device Only)

#if !targetEnvironment(simulator)

/// The live camera with its frame, or why there is none.
struct BarcodeCameraView: View {
    let caption: String
    let onScan: (String) -> Void

    @State private var isDenied = [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video))

    var body: some View {
        if isDenied {
            VStack(spacing: DOSSpacing.md) {
                Text("DOSBTS can't use the camera. Allow it in the iPhone's Settings to scan barcodes.")
                    .font(DOSTypography.bodySmall)
                    .foregroundStyle(AmberTheme.amber)
                    .multilineTextAlignment(.center)

                // iOS restarts the app when the permission changes, so nothing here has to look again.
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Button("OPEN SETTINGS") { UIApplication.shared.open(settingsURL) }
                        .buttonStyle(.dosGhost)
                }
            }
            .padding(DOSSpacing.md)
        } else {
            ZStack {
                ScannerVC_Wrapper(onScan: onScan, onDenied: { isDenied = true })
                    .edgesIgnoringSafeArea(.all)

                VStack {
                    Spacer()

                    Rectangle()
                        .stroke(AmberTheme.amber, lineWidth: 2)
                        .frame(width: 280, height: 120)

                    Text(LocalizedStringKey(caption))
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                        .padding(.top, DOSSpacing.sm)

                    Spacer()
                    Spacer()
                }
            }
        }
    }
}

struct ScannerVC_Wrapper: UIViewControllerRepresentable {
    var onScan: (String) -> Void
    var onDenied: () -> Void

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.onScan = onScan
        vc.onDenied = onDenied
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {}
}

class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?
    var onDenied: (() -> Void)?

    private let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.dosbts.barcode.session", qos: .userInteractive)
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let feedbackGenerator = UINotificationFeedbackGenerator()
    private var didScan = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(AmberTheme.dosBlack)
        feedbackGenerator.prepare()
        checkPermissionAndSetup()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didScan = false
        sessionQueue.async { [weak self] in
            if self?.captureSession.isRunning == false {
                self?.captureSession.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            if self?.captureSession.isRunning == true {
                self?.captureSession.stopRunning()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func checkPermissionAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.setupSession()
                    } else {
                        self?.onDenied?()
                    }
                }
            }
        default:
            break
        }
    }

    private func setupSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }

            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.captureSession.canAddInput(input) else { return }

            self.captureSession.addInput(input)

            let metadataOutput = AVCaptureMetadataOutput()
            guard self.captureSession.canAddOutput(metadataOutput) else { return }

            self.captureSession.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            // EAN/UPC only — no QR/Code128 (security: prevents arbitrary string injection)
            metadataOutput.metadataObjectTypes = [.ean8, .ean13, .upce]

            DispatchQueue.main.async {
                let previewLayer = AVCaptureVideoPreviewLayer(session: self.captureSession)
                previewLayer.videoGravity = .resizeAspectFill
                previewLayer.frame = self.view.bounds
                self.view.layer.addSublayer(previewLayer)
                self.previewLayer = previewLayer
            }

            self.captureSession.startRunning()
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !didScan,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let code = object.stringValue else { return }

        didScan = true
        captureSession.stopRunning()
        feedbackGenerator.notificationOccurred(.success)
        onScan?(code)
    }
}

#endif
