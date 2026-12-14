import Darwin
import Foundation
import OSLog

/// macOS can reuse a suspended WidgetKit process after an in-place app update.
/// Its timeline is then rejected even though the provider reports success.
enum WidgetExtensionRecovery {
    private static let logger = Logger(subsystem: "com.panion.letsdo", category: "widget")
    private static let relativePath = "Contents/PlugIns/LetsDoWidget.appex/Contents/MacOS/LetsDoWidget"

    static func retireReplacedProcesses(in app: Bundle = .main) -> [pid_t] {
        guard let appID = app.bundleIdentifier,
              app.object(forInfoDictionaryKey: "LetsDoWidgetIdentifier") as? String == appID + ".widget",
              let plugins = app.builtInPlugInsURL,
              let widget = Bundle(url: plugins.appendingPathComponent("LetsDoWidget.appex")),
              widget.bundleIdentifier == appID + ".widget",
              let executable = widget.executableURL,
              executable.path == app.bundleURL.appendingPathComponent(relativePath).path,
              FileManager.default.isExecutableFile(atPath: executable.path) else { return [] }

        let user = getuid()
        let type = UInt32(PROC_UID_ONLY)
        let stride = MemoryLayout<pid_t>.stride
        let count = Int(proc_listpids(type, user, nil, 0)) / stride
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: count)
        let bytes = proc_listpids(type, user, &pids, Int32(count * stride))
        guard bytes > 0 else { return [] }
        let expectedName = executable.lastPathComponent.utf8CString
        var name = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2)
        var retiring: [pid_t] = []
        for pid in pids.prefix(Int(bytes) / stride) where pid > 1 {
            guard proc_name(pid, &name, UInt32(name.count)) > 0,
                  name.starts(with: expectedName),
                  wasReplaced(pid: pid, executable: executable) else { continue }
            if kill(pid, SIGTERM) == 0 {
                logger.notice("Requested exit of replaced widget pid=\(pid)")
                retiring.append(pid)
            } else {
                logger.error("Could not retire replaced widget pid=\(pid) errno=\(errno)")
            }
        }
        return retiring
    }

    // Avoid racing a reload against SIGTERM. Never block the UI or escalate the signal.
    static func waitForExit(_ pids: [pid_t]) async {
        for _ in 0..<40 {
            guard pids.contains(where: { kill($0, 0) == 0 }), !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
        logger.warning("Timed out waiting for the replaced widget to exit")
    }

    private static func wasReplaced(pid: pid_t, executable: URL) -> Bool {
        // Only trust an executable mapping of our widget. A moved or unlinked
        // binary keeps its original device and inode for the life of the process.
        var installed = stat()
        var region = proc_regionwithpathinfo()
        let length = Int32(MemoryLayout.size(ofValue: region))
        guard lstat(executable.path, &installed) == 0, installed.st_mode & S_IFMT == S_IFREG,
              proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, 0, &region, length) == length,
              region.prp_prinfo.pri_protection & UInt32(VM_PROT_EXECUTE) != 0 else { return false }
        let mapped = region.prp_vip.vip_vi.vi_stat
        let path = withUnsafeBytes(of: region.prp_vip.vip_path) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        guard path.hasSuffix("/" + relativePath), mapped.vst_ino != 0,
              mapped.vst_dev != installed.st_dev || mapped.vst_ino != installed.st_ino else { return false }

        // proc_pidpath can fail after Sparkle unlinks the old binary. Match the
        // original launch path after argc, including its terminator, to exclude other installations.
        var query: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 0, size <= ARG_MAX else { return false }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &bytes, &size, nil, 0) == 0 else { return false }
        return bytes.prefix(size).dropFirst(MemoryLayout<Int32>.size).starts(with: Array(executable.path.utf8) + [0])
    }
}
