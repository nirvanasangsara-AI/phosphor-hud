import AVFoundation
import SwiftUI
import VisionKit

struct PairingScanner: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cameraAuthorized: Bool?
    let onScan: (String) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if cameraAuthorized == nil {
                    ProgressView()
                } else if cameraAuthorized == true && DataScannerViewController.isAvailable {
                    ScannerController(onScan: onScan)
                } else {
                    ContentUnavailableView(
                        "Camera Scanner Unavailable",
                        systemImage: "qrcode.viewfinder",
                        description: Text("Allow camera access in Settings or enter the address and code manually.")
                    )
                }
            }
            .navigationTitle("Scan Pairing Code")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                guard DataScannerViewController.isSupported else {
                    cameraAuthorized = false
                    return
                }
                cameraAuthorized = await AVCaptureDevice.requestAccess(for: .video)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct ScannerController: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void

        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for case .barcode(let barcode) in addedItems {
                guard let value = barcode.payloadStringValue else { continue }
                scanner.stopScanning()
                onScan(value)
                break
            }
        }
    }
}
