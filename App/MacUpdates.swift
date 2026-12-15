import AppKit
import SwiftUI

/// Sparkle runs in a separately signed helper. Only packaged apps include it.
@MainActor
final class MacUpdates: ObservableObject {
    private static let automaticKey = "SUEnableAutomaticChecks"
    private let defaults: UserDefaults
    private let executable: URL
    let available: Bool
    private var helper: Process?
    private var input: FileHandle?
    private var requestedCheck = false
    @Published private(set) var updateAvailable = false
    @Published var automatic: Bool {
        didSet {
            guard automatic != oldValue else { return }
            defaults.set(automatic, forKey: Self.automaticKey)
            if automatic || helper?.isRunning == true { send(automatic ? "Y" : "N") }
        }
    }

    init(defaults: UserDefaults = .standard, executable: URL = Bundle.main.bundleURL
        .appendingPathComponent("Contents/Helpers/Update.app/Contents/MacOS/Update")) {
        self.defaults = defaults
        self.executable = executable
        available = FileManager.default.isExecutableFile(atPath: executable.path)
        automatic = defaults.object(forKey: Self.automaticKey) == nil || defaults.bool(forKey: Self.automaticKey)
    }

    var checkTitle: String { updateAvailable ? "查看新版本…" : "检查更新…" }

    func startIfEnabled() {
        if automatic && helper?.isRunning != true { send("Y") }
    }

    func check() {
        requestedCheck = true
        send("C")
    }

    private func send(_ command: String) {
        guard available else { return }
        do {
            if helper?.isRunning != true { try startHelper() }
            try input?.write(contentsOf: Data(command.utf8))
        } catch {
            if requestedCheck { showFailure() }
            requestedCheck = false
        }
    }

    private func startHelper() throws {
        let process = Process()
        process.executableURL = executable
        let commands = Pipe()
        guard fcntl(commands.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        process.standardInput = commands
        let events = Pipe()
        process.standardOutput = events
        process.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self, self.helper === finished else { return }
                self.input = nil
                self.helper = nil
                self.updateAvailable = false
                if self.requestedCheck && finished.terminationStatus != 0 { self.showFailure() }
                self.requestedCheck = false
            }
        }
        try process.run()
        helper = process
        input = commands.fileHandleForWriting
        Task { [weak self] in
            do {
                for try await event in events.fileHandleForReading.bytes {
                    guard let self, self.helper === process else { return }
                    switch event {
                    case UInt8(ascii: "A"): self.updateAvailable = true
                    case UInt8(ascii: "D"):
                        self.updateAvailable = false
                        self.requestedCheck = false
                    default: break
                    }
                }
            } catch {
                // End the helper via stdin if its reminders can no longer reach us.
                guard let self, self.helper === process else { return }
                try? self.input?.close()
                self.updateAvailable = false
                if self.requestedCheck { self.showFailure() }
                self.requestedCheck = false
            }
        }
    }

    private func showFailure() {
        let alert = NSAlert()
        alert.messageText = "无法启动更新助手"
        alert.informativeText = "请重新打开应用后再检查更新。"
        alert.runModal()
    }
}
