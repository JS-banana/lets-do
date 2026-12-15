import AppKit
import SwiftUI

struct AboutView: View {
    @EnvironmentObject private var updates: MacUpdates
    @State private var showingFontLicenses = false
    private static let project = "JS-banana/lets-do"
    static let repository = URL(string: "https://github.com/\(project)")!
    static let releases = repository.appendingPathComponent("releases")

    static func versionText(from info: [String: Any]) -> String {
        guard let version = (info["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty else { return "版本信息不可用" }
        return "版本 \(version)"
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
            if updates.available {
                HStack(spacing: 16) {
                    Toggle("自动检查更新", isOn: $updates.automatic)
                        .toggleStyle(.checkbox)
                        .accessibilityIdentifier("automaticUpdates")
                    Button(updates.checkTitle) { updates.check() }
                        .disabled(!updates.canCheck)
                        .accessibilityIdentifier("checkUpdates")
                }
                .padding(.top, 12)
            }
            HStack(spacing: 16) {
                projectLink("GitHub · \(Self.project)", destination: Self.repository)
                Divider().frame(height: 14)
                projectLink("版本记录", destination: Self.releases)
                Divider().frame(height: 14)
                Button("字体许可") { showingFontLicenses = true }
                    .buttonStyle(.plain).foregroundStyle(.tint)
                    .accessibilityIdentifier("fontLicenses")
            }
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showingFontLicenses) { FontLicenses() }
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

private struct FontLicenses: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("字体许可").font(.title3.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            WorkspaceScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    license("Xiaolai", title: "小赖字体 · Xiaolai")
                    Divider()
                    license("Excalifont", title: "Excalifont")
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(22)
        .frame(width: 520, height: 420)
    }

    private func license(_ family: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if let url = Bundle.main.url(forResource: family + "-OFL", withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                Text(verbatim: text).font(.callout).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("未能读取字体许可证。").foregroundStyle(.secondary)
            }
        }
    }
}
