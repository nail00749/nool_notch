import AppKit
@preconcurrency import AVFoundation
import Foundation

struct MirrorCameraDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
}

enum MirrorSessionState: Equatable, Sendable {
    case idle
    case loading
    case running
    case permissionDenied
    case noCamera
    case failed(String)
}

@MainActor
final class MirrorSessionController: ObservableObject {
    @Published private(set) var state: MirrorSessionState = .idle
    @Published private(set) var cameras: [MirrorCameraDevice] = []
    @Published private(set) var selectedCameraID: String?
    @Published var isMirrored: Bool = true

    private let sessionBox = CaptureSessionBox()
    private let sessionQueue = DispatchQueue(label: "com.nailuyltyev.NotchApp.mirror.session", qos: .userInitiated)
    private var generation = 0
    private var deviceObservers: [NSObjectProtocol] = []

    var captureSession: AVCaptureSession { sessionBox.session }

    func start() {
        generation += 1
        let currentGeneration = generation
        state = .loading
        installDeviceObservers()

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart(generation: currentGeneration, preferredDeviceID: selectedCameraID)
        case .notDetermined:
            Task { @MainActor [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, self.generation == currentGeneration else { return }
                if granted {
                    self.configureAndStart(generation: currentGeneration, preferredDeviceID: self.selectedCameraID)
                } else {
                    self.state = .permissionDenied
                }
            }
        case .denied, .restricted:
            state = .permissionDenied
        @unknown default:
            state = .permissionDenied
        }
    }

    func selectCamera(id: String) {
        guard id != selectedCameraID else { return }
        selectedCameraID = id
        guard state == .running || state == .loading else { return }
        generation += 1
        let currentGeneration = generation
        state = .loading
        configureAndStart(generation: currentGeneration, preferredDeviceID: id)
    }

    func toggleMirrored() {
        isMirrored.toggle()
    }

    func stop() {
        generation += 1
        removeDeviceObservers()
        state = .idle
        let box = sessionBox
        sessionQueue.async {
            if box.session.isRunning {
                box.session.stopRunning()
            }
            box.session.beginConfiguration()
            for input in box.session.inputs {
                box.session.removeInput(input)
            }
            box.session.commitConfiguration()
        }
    }

    func openCameraPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func configureAndStart(generation currentGeneration: Int, preferredDeviceID: String?) {
        let box = sessionBox
        sessionQueue.async { [weak self] in
            let discovered = Self.discoverVideoDevices()
            let mapped = discovered.map { MirrorCameraDevice(id: $0.uniqueID, name: $0.localizedName) }

            guard !discovered.isEmpty else {
                box.stopAndClear()
                Task { @MainActor [weak self] in
                    guard let self, self.generation == currentGeneration else { return }
                    self.cameras = []
                    self.selectedCameraID = nil
                    self.state = .noCamera
                }
                return
            }

            let chosen = discovered.first(where: { $0.uniqueID == preferredDeviceID })
                ?? AVCaptureDevice.default(for: .video)
                ?? discovered[0]

            do {
                let input = try AVCaptureDeviceInput(device: chosen)
                box.session.beginConfiguration()
                box.session.sessionPreset = .high
                for existing in box.session.inputs {
                    box.session.removeInput(existing)
                }
                guard box.session.canAddInput(input) else {
                    box.session.commitConfiguration()
                    throw MirrorSessionError.cannotAttachInput
                }
                box.session.addInput(input)
                box.session.commitConfiguration()

                if !box.session.isRunning {
                    box.session.startRunning()
                }

                let chosenID = chosen.uniqueID
                Task { @MainActor [weak self] in
                    guard let self, self.generation == currentGeneration else {
                        // A stop() happened while starting; ensure hardware turns off immediately.
                        self?.stopSessionHardwareOnly()
                        return
                    }
                    self.cameras = mapped
                    self.selectedCameraID = chosenID
                    self.state = .running
                }
            } catch {
                box.stopAndClear()
                let message = error.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self, self.generation == currentGeneration else { return }
                    self.cameras = mapped
                    self.selectedCameraID = chosen.uniqueID
                    self.state = .failed(message)
                }
            }
        }
    }

    private func stopSessionHardwareOnly() {
        let box = sessionBox
        sessionQueue.async {
            box.stopAndClear()
        }
    }

    private func installDeviceObservers() {
        guard deviceObservers.isEmpty else { return }
        let names: [Notification.Name] = [
            AVCaptureDevice.wasConnectedNotification,
            AVCaptureDevice.wasDisconnectedNotification
        ]
        deviceObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleDevicesChanged()
                }
            }
        }
    }

    private func removeDeviceObservers() {
        for observer in deviceObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        deviceObservers.removeAll()
    }

    private func handleDevicesChanged() {
        guard state == .running || state == .noCamera || state == .loading else { return }
        generation += 1
        configureAndStart(generation: generation, preferredDeviceID: selectedCameraID)
    }

    private nonisolated static func discoverVideoDevices() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        if #available(macOS 14.0, *) {
            types.append(.continuityCamera)
        }
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .unspecified
        ).devices
    }
}

private final class CaptureSessionBox: @unchecked Sendable {
    let session = AVCaptureSession()

    func stopAndClear() {
        if session.isRunning {
            session.stopRunning()
        }
        session.beginConfiguration()
        for input in session.inputs {
            session.removeInput(input)
        }
        session.commitConfiguration()
    }
}

private enum MirrorSessionError: LocalizedError {
    case cannotAttachInput

    var errorDescription: String? {
        switch self {
        case .cannotAttachInput:
            "Не удалось подключиться к выбранной камере."
        }
    }
}
