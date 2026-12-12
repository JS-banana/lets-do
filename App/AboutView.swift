import AppKit
import SwiftUI

struct AboutView: View {
    private static let project = "JS-banana/lets-do"
    static let repository = URL(string: "https://github.com/\(project)")!
    static let releases = repository.appendingPathComponent("releases")

    // Release builds can override both numbers without changing the project file.
    static func versionText(from info: [String: Any]) -> String {
        let fields = [("CFBundleShortVersionString", "版本"), ("CFBundleVersion", "构建")]
        let parts = fields.compactMap { key, label -> String? in
            guard let value = (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return nil }
            return "\(label) \(value)"
        }
        return parts.isEmpty ? "版本信息不可用" : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 6) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable().scaledToFit()
                    .frame(width: 88, height: 88)
                    .accessibilityHidden(true)
            }
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Let’s Do")
                .font(.system(size: 22, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(Self.versionText(from: Bundle.main.infoDictionary ?? [:]))
                .font(.body.monospacedDigit()).foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityIdentifier("appVersion")
            HStack(spacing: 16) {
                projectLink("GitHub · \(Self.project)", destination: Self.repository)
                Divider().frame(height: 14)
                projectLink("版本记录", destination: Self.releases)
            }
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func projectLink(_ title: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "arrow.up.right").font(.caption.weight(.medium)).accessibilityHidden(true)
            }
            .foregroundStyle(.tint)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(destination.absoluteString)
    }
}
