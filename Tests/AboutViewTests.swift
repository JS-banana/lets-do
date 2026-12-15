import SwiftUI
import XCTest
@testable import LetsDo

final class AboutViewTests: XCTestCase {
    @MainActor
    func testVersionOnlyShowsTheMarketingVersion() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let version = try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
        XCTAssertEqual(AboutView.versionText(from: info), "版本 \(version)")
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleShortVersionString": " 0.5.2 ", "CFBundleVersion": "23"]),
                       "版本 0.5.2")
    }

    @MainActor
    func testVersionDoesNotInventMissingNumbers() {
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleVersion": "77"]), "版本信息不可用")
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleShortVersionString": "1.2.3"]), "版本 1.2.3")
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleShortVersionString": " "]), "版本信息不可用")
        XCTAssertEqual(AboutView.versionText(from: [:]), "版本信息不可用")
    }

    @MainActor
    func testLinksUseThePublicProject() {
        XCTAssertEqual(AboutView.repository.absoluteString, "https://github.com/JS-banana/lets-do")
        XCTAssertEqual(AboutView.releases.absoluteString, "https://github.com/JS-banana/lets-do/releases")
    }

    @MainActor
    func testAutomaticChecksDefaultOnAndRememberOptOut() throws {
        let suite = "test.letsdo.updates.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updates = MacUpdates(defaults: defaults)
        XCTAssertFalse(updates.available)
        XCTAssertTrue(updates.automatic)
        XCTAssertNil(defaults.object(forKey: "SUEnableAutomaticChecks"))
        updates.automatic = false
        let reopened = MacUpdates(defaults: defaults)
        XCTAssertFalse(reopened.automatic)
        XCTAssertFalse(reopened.updateAvailable)
        reopened.automatic = true
        XCTAssertTrue(defaults.bool(forKey: "SUEnableAutomaticChecks"))
    }

    @MainActor
    func testCheckAvailabilityIsIndependentOfUpdateAlertLifetime() {
        let updates = MacUpdates()
        XCTAssertTrue(updates.canCheck)
        updates.receive(UInt8(ascii: "B"))
        XCTAssertFalse(updates.canCheck)
        XCTAssertEqual(updates.checkTitle, "正在检查…")
        // No update or a background network failure has no alert to dismiss.
        updates.receive(UInt8(ascii: "R"))
        XCTAssertTrue(updates.canCheck)
        XCTAssertEqual(updates.checkTitle, "检查更新…")

        updates.receive(UInt8(ascii: "B"))
        updates.receive(UInt8(ascii: "A"))
        XCTAssertFalse(updates.canCheck)
        updates.receive(UInt8(ascii: "R"))
        XCTAssertTrue(updates.updateAvailable)
        XCTAssertEqual(updates.checkTitle, "查看新版本…")
        updates.receive(UInt8(ascii: "D"))
        XCTAssertFalse(updates.updateAvailable)
        XCTAssertEqual(updates.checkTitle, "检查更新…")
    }

    @MainActor
    func testAboutFitsTheSettingsPane() throws {
        let packaged = MacUpdates(executable: try XCTUnwrap(Bundle.main.executableURL))
        XCTAssertTrue(packaged.available)
        for updates in [MacUpdates(), packaged] {
            for scheme in [ColorScheme.light, .dark] {
                try checkAbout(updates: updates, scheme: scheme)
            }
        }
    }

    @MainActor
    private func checkAbout(updates: MacUpdates, scheme: ColorScheme) throws {
        let height: CGFloat = updates.available ? 300 : 244
        let about = AboutView().environmentObject(updates).environment(\.colorScheme, scheme)
        let natural = ImageRenderer(content: about.fixedSize())
        let size = try XCTUnwrap(natural.nsImage).size
        XCTAssertGreaterThan(size.height, 0)
        XCTAssertLessThanOrEqual(size.height, height)
        XCTAssertLessThanOrEqual(size.width, 564)

        let pane = about.frame(width: 564, height: height)
            .background(AppStyle.surface(scheme))
            .tint(AppStyle.accentText(scheme))
        let renderer = ImageRenderer(content: pane)
        renderer.scale = 2
        let preview = XCTAttachment(image: try XCTUnwrap(renderer.nsImage), quality: .original)
        preview.name = "about-\(updates.available ? "updates" : "local")-\(scheme == .light ? "light" : "dark")"
        preview.lifetime = .keepAlways
        add(preview)
    }
}
