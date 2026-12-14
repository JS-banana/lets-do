import Foundation
import XCTest
@testable import LetsDo

final class WidgetExtensionRecoveryTests: XCTestCase {
    @MainActor
    func testReplacementOnlyRetiresTheOldExecutableFromThisInstallation() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let host = root.appendingPathComponent("Test Host.app")
        let plugin = host.appendingPathComponent("Contents/PlugIns/LetsDoWidget.appex")
        let executable = plugin.appendingPathComponent("Contents/MacOS/LetsDoWidget")
        let sleeper = URL(fileURLWithPath: "/bin/sleep")
        try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        let identifier = "test.letsdo.\(UUID().uuidString)"
        try (["CFBundleIdentifier": identifier, "LetsDoWidgetIdentifier": identifier + ".widget"] as NSDictionary)
            .write(to: host.appendingPathComponent("Contents/Info.plist"))
        try (["CFBundleIdentifier": identifier + ".widget", "CFBundleExecutable": "LetsDoWidget"] as NSDictionary)
            .write(to: plugin.appendingPathComponent("Contents/Info.plist"))
        try fm.copyItem(at: sleeper, to: executable)
        let bundle = try XCTUnwrap(Bundle(url: host))
        let other = root.appendingPathComponent("Other.app")
        try fm.copyItem(at: host, to: other)

        func launch(_ url: URL) throws -> Process {
            let process = Process()
            process.executableURL = url
            process.arguments = ["10"]
            try process.run()
            return process
        }
        let original = try launch(executable)
        defer { if original.isRunning { original.terminate() } }
        let unrelated = try launch(other.appendingPathComponent("Contents/PlugIns/LetsDoWidget.appex/Contents/MacOS/LetsDoWidget"))
        defer { if unrelated.isRunning { unrelated.terminate() } }

        XCTAssertEqual(WidgetExtensionRecovery.retireReplacedProcesses(in: bundle), [])
        try fm.removeItem(at: executable)
        XCTAssertEqual(WidgetExtensionRecovery.retireReplacedProcesses(in: bundle), [])
        try fm.copyItem(at: sleeper, to: executable)
        let updated = try launch(executable)
        defer { if updated.isRunning { updated.terminate() } }

        let retiring = WidgetExtensionRecovery.retireReplacedProcesses(in: bundle)
        XCTAssertEqual(retiring, [original.processIdentifier])
        await WidgetExtensionRecovery.waitForExit(retiring)
        XCTAssertFalse(original.isRunning)
        XCTAssertTrue(unrelated.isRunning)
        XCTAssertTrue(updated.isRunning)
        XCTAssertEqual(WidgetExtensionRecovery.retireReplacedProcesses(in: bundle), [])
    }
}
