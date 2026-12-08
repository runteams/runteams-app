import AVFoundation
import SwiftUI
import UIKit
import VisionKit

struct ComputerLinkButton<Label: View>: View {
    private enum Sheet: String, Identifiable {
        case scanner, cameraAccess
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var sheet: Sheet?
    @State private var isBusy = false
    @State private var failure: String?
    var onConnected: () -> Void
    @ViewBuilder let label: (Bool) -> Label

    var body: some View {
        Button {
            Task { await startScanning() }
        } label: {
            label(isBusy)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MobileLocalization.text("pairing.camera.l053", "扫描二维码"))
        .accessibilityValue(isBusy ? MobileLocalization.text("pairing.camera.l054", "正在连接") : "")
        .disabled(isBusy || !model.canScanComputer)
        .opacity(model.canScanComputer || isBusy ? 1 : 0.45)
        .foregroundStyle(RTTheme.ink)
        .alert(MobileLocalization.text("pairing.camera.l055", "无法打开相机"), isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {
            Button(MobileLocalization.text("pairing.camera.l056", "好"), role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .scanner:
                scanner
            case .cameraAccess:
                NavigationStack {
                    RTCenteredState {
                        VStack(spacing: 16) {
                            RTEmptyArtwork(illustration: .desktop, width: 192)
                            Text(MobileLocalization.text("pairing.camera.l057", "请开启相机权限"))
                                .font(.title2.weight(.semibold))
                            Button(MobileLocalization.text("pairing.camera.l058", "打开系统设置")) {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                            .buttonStyle(RTActionStyle(kind: .primary))
                            .padding(.top, 12)
                        }
                    }
                    .background(RTTheme.page)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(MobileLocalization.text("pairing.camera.l059", "取消")) { sheet = nil }
                        }
                    }
                }
            }
        }
    }

    private var scanner: some View {
        ZStack {
            Color(red: 0.12, green: 0.14, blue: 0.16).ignoresSafeArea()
            PairingQRScanner(onPayload: { payload in
                sheet = nil
                isBusy = true
                Task {
                    defer { isBusy = false }
                    if await model.connectComputer(payload) { onConnected() }
                }
            }, onUnavailable: {
                sheet = nil
                failure = MobileLocalization.text("pairing.camera.l060", "相机暂时不可用，请重试。")
            })
            .ignoresSafeArea(edges: .bottom)
            VStack(spacing: 22) {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.white.opacity(0.55), lineWidth: 1)
                    .frame(width: 236, height: 236)
                Text(MobileLocalization.text("pairing.camera.l061", "在电脑上打开「设置 → 设备」中的二维码。"))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(.horizontal, 16)
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Text(MobileLocalization.text("pairing.camera.l062", "扫描电脑上的二维码"))
                .font(.headline)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    Button(MobileLocalization.text("pairing.camera.l063", "取消")) { sheet = nil }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                }
                .background(.black.opacity(0.68))
        }
        .foregroundStyle(.white)
        .tint(.white)
    }

    private func startScanning() async {
        guard !isBusy, model.canScanComputer else { return }
        guard DataScannerViewController.isSupported else {
            failure = MobileLocalization.text("pairing.camera.l064", "此设备不支持相机扫码。")
            return
        }
        isBusy = true
        defer { isBusy = false }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            if DataScannerViewController.isAvailable { sheet = .scanner }
            else { failure = MobileLocalization.text("pairing.camera.l065", "相机暂时不可用，请重试。") }
        case .denied:
            sheet = .cameraAccess
        case .restricted:
            failure = MobileLocalization.text("pairing.camera.l066", "此设备限制了相机访问。")
        default:
            break
        }
    }
}

private struct PairingQRScanner: UIViewControllerRepresentable {
    let onPayload: (String) -> Void
    let onUnavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPayload: onPayload, onUnavailable: onUnavailable) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])])
        scanner.delegate = context.coordinator
        do {
            try scanner.startScanning()
        } catch {
            DispatchQueue.main.async(execute: onUnavailable)
        }
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onPayload: (String) -> Void
        let onUnavailable: () -> Void

        init(onPayload: @escaping (String) -> Void, onUnavailable: @escaping () -> Void) {
            self.onPayload = onPayload
            self.onUnavailable = onUnavailable
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onUnavailable()
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue, value.hasPrefix("rt1.") {
                    scanner.stopScanning()
                    onPayload(value)
                    return
                }
            }
        }
    }
}
