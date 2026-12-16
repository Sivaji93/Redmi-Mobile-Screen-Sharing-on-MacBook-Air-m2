import SwiftUI

@main
struct AndroidMirrorApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentSize)
    }
}

private struct AndroidDevice: Identifiable {
    let serial: String
    let state: String
    let model: String?

    var id: String { serial }
    var isAuthorized: Bool { state == "device" }
}

@MainActor
private final class ADBController: ObservableObject {
    @Published private(set) var devices: [AndroidDevice] = []
    @Published private(set) var status = "Connect or pair an Android device."
    @Published private(set) var isBusy = false
    @Published private(set) var isMirroring = false
    @Published var errorMessage: String?

    private var mirrorProcess: Process?

    func refresh() {
        guard !isBusy else { return }
        isBusy = true
        status = "Checking ADB devices…"

        Task {
            defer { isBusy = false }
            do {
                devices = try await loadDevices()
                status = devices.isEmpty
                    ? "No ADB devices found."
                    : "Found \(devices.count) device(s)."
            } catch {
                status = "Could not read ADB devices."
                errorMessage = error.localizedDescription
            }
        }
    }

    func pair(address: String, code: String) {
        guard !isBusy else { return }
        isBusy = true
        status = "Pairing with the phone…"

        Task {
            defer { isBusy = false }
            do {
                let result = try await runADB(["pair", address, code])
                devices = try await loadDevices()
                status = result.isEmpty
                    ? "Pairing completed. If the device is missing, connect using its Wi-Fi port."
                    : result
            } catch {
                status = "Pairing failed."
                errorMessage = error.localizedDescription
            }
        }
    }

    func connect(address: String) {
        guard !isBusy else { return }
        isBusy = true
        status = "Connecting to the Wi-Fi device…"

        Task {
            defer { isBusy = false }
            do {
                let result = try await runADB(["connect", address])
                devices = try await loadDevices()
                status = result.isEmpty ? "ADB connect completed." : result
            } catch {
                status = "Could not connect to the Wi-Fi device."
                errorMessage = error.localizedDescription
            }
        }
    }

    func startMirroring(serial: String?) {
        guard !isMirroring else { return }
        guard let device = devices.first(where: { $0.serial == serial }),
              device.isAuthorized else {
            errorMessage = "Select a device that shows the authorized “device” state."
            return
        }

        do {
            let process = Process()
            process.executableURL = try Self.executable(named: "scrcpy")
            process.arguments = ["--serial", device.serial]
            process.terminationHandler = { [weak self] _ in
                Task { @MainActor in
                    self?.mirrorProcess = nil
                    self?.isMirroring = false
                }
            }
            try process.run()
            mirrorProcess = process
            isMirroring = true
            status = "Mirroring \(device.model ?? device.serial)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stopMirroring() {
        mirrorProcess?.terminate()
        mirrorProcess = nil
        isMirroring = false
        status = "Screen mirroring stopped."
    }

    private func loadDevices() async throws -> [AndroidDevice] {
        let output = try await runADB(["devices", "-l"])
        return output
            .split(whereSeparator: \.isNewline)
            .dropFirst()
            .compactMap { line in
                let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
                guard fields.count >= 2 else { return nil }
                let model = fields.first(where: { $0.hasPrefix("model:") })
                    .map { String($0.dropFirst("model:".count)).replacingOccurrences(of: "_", with: " ") }
                return AndroidDevice(serial: fields[0], state: fields[1], model: model)
            }
    }

    private func runADB(_ arguments: [String]) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try Self.run(executable: "adb", arguments: arguments)
        }.value
    }

    nonisolated private static func run(executable name: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = try executable(named: name)
        process.arguments = arguments
        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = outputPipe

        do {
            try process.run()
        } catch {
            throw AppError.commandUnavailable(name)
        }

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(decoding: outputData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw AppError.commandFailed(output)
        }
        return output
    }

    nonisolated private static func executable(named name: String) throws -> URL {
        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ] + (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map { "\($0)/\(name)" }

        if let path = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) {
            return URL(fileURLWithPath: path)
        }
        throw AppError.commandUnavailable(name)
    }
}

private enum AppError: LocalizedError {
    case commandUnavailable(String)
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .commandUnavailable(let name):
            return "\(name) was not found. Install it with Homebrew and try again."
        case .commandFailed(let output):
            return output.isEmpty ? "The command failed without an error message." : output
        }
    }
}

private enum DeviceDialog: String, Identifiable {
    case pair
    case connect

    var id: String { rawValue }
}

private struct ContentView: View {
    @StateObject private var controller = ADBController()
    @State private var selectedSerial: String?
    @State private var activeDialog: DeviceDialog?

    private var selectedDevice: AndroidDevice? {
        controller.devices.first(where: { $0.serial == selectedSerial })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Android Screen Share")
                    .font(.title2.bold())
                Spacer()
                Button("Refresh") { controller.refresh() }
                    .disabled(controller.isBusy)
            }

            Text(controller.status)
                .foregroundStyle(.secondary)

            List(controller.devices) { device in
                Button {
                    selectedSerial = device.serial
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(device.model ?? device.serial)
                                .fontWeight(.medium)
                            Text(device.serial)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(device.state == "device" ? "Authorized" : device.state)
                            .font(.caption)
                            .foregroundStyle(device.isAuthorized ? .green : .orange)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(selectedSerial == device.serial ? Color.accentColor.opacity(0.12) : nil)
            }
            .frame(minHeight: 180)

            HStack {
                Button("Pair Wi-Fi device…") { activeDialog = .pair }
                Button("Connect Wi-Fi device…") { activeDialog = .connect }
                Spacer()
                if controller.isMirroring {
                    Button("Stop mirroring", role: .destructive) {
                        controller.stopMirroring()
                    }
                } else {
                    Button("Start mirroring") {
                        controller.startMirroring(serial: selectedSerial)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedDevice?.isAuthorized != true)
                }
            }
        }
        .padding(20)
        .frame(width: 580, height: 390)
        .task { controller.refresh() }
        .sheet(item: $activeDialog) { dialog in
            switch dialog {
            case .pair:
                DeviceForm(
                    title: "Pair Wi-Fi device",
                    addressLabel: "Pairing IP address and port",
                    showsPairingCode: true,
                    actionTitle: "Pair",
                    onSubmit: { address, code in
                        controller.pair(address: address, code: code ?? "")
                    }
                )
            case .connect:
                DeviceForm(
                    title: "Connect Wi-Fi device",
                    addressLabel: "IP address and connection port",
                    showsPairingCode: false,
                    actionTitle: "Connect",
                    onSubmit: { address, _ in controller.connect(address: address) }
                )
            }
        }
        .alert(
            "Could not complete the request",
            isPresented: Binding(
                get: { controller.errorMessage != nil },
                set: { if !$0 { controller.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { controller.errorMessage = nil }
        } message: {
            Text(controller.errorMessage ?? "")
        }
    }
}

private struct DeviceForm: View {
    let title: String
    let addressLabel: String
    let showsPairingCode: Bool
    let actionTitle: String
    let onSubmit: (String, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var pairingCode = ""

    private var canSubmit: Bool {
        let addressParts = address.split(separator: ":")
        guard addressParts.count == 2,
              let port = Int(addressParts[1]),
              (1...65535).contains(port) else { return false }
        return !addressParts[0].isEmpty && (!showsPairingCode || pairingCode.count == 6)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            Text(addressLabel)
            TextField("192.168.1.25:37123", text: $address)
                .textFieldStyle(.roundedBorder)
            if showsPairingCode {
                Text("Enter the temporary code shown in Android Wireless debugging.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("6-digit pairing code", text: $pairingCode)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: pairingCode) { newValue in
                        pairingCode = String(newValue.filter(\.isNumber).prefix(6))
                    }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button(actionTitle) {
                    onSubmit(address, showsPairingCode ? pairingCode : nil)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 390)
    }
}
