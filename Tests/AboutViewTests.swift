import SwiftUI
import XCTest
@testable import LetsDo

final class AboutViewTests: XCTestCase {
    @MainActor
    func testVersionUsesBothValuesFromTheRunningBundle() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let version = try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
        let build = try XCTUnwrap(info["CFBundleVersion"] as? String)
        XCTAssertEqual(AboutView.versionText(from: info), "版本 \(version) · 构建 \(build)")
    }

    @MainActor
    func testVersionDoesNotInventMissingNumbers() {
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleVersion": "77"]), "构建 77")
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleShortVersionString": "1.2.3"]), "版本 1.2.3")
        XCTAssertEqual(AboutView.versionText(from: ["CFBundleVersion": " "]), "版本信息不可用")
        XCTAssertEqual(AboutView.versionText(from: [:]), "版本信息不可用")
    }

    @MainActor
    func testLinksUseThePublicProject() {
        XCTAssertEqual(AboutView.repository.absoluteString, "https://github.com/JS-banana/lets-do")
        XCTAssertEqual(AboutView.releases.absoluteString, "https://github.com/JS-banana/lets-do/releases")
    }

    @MainActor
    func testAboutFitsTheSettingsPane() throws {
        for scheme in [ColorScheme.light, .dark] {
            let about = AboutView().environment(\.colorScheme, scheme)
            let natural = ImageRenderer(content: about.fixedSize())
            let size = try XCTUnwrap(natural.nsImage).size
            XCTAssertGreaterThan(size.height, 0)
            XCTAssertLessThanOrEqual(size.height, 244)
            XCTAssertLessThanOrEqual(size.width, 564)

            let pane = about.frame(width: 564, height: 244)
                .background(AppStyle.surface(scheme))
                .tint(AppStyle.accentText(scheme))
            let renderer = ImageRenderer(content: pane)
            renderer.scale = 2
            let preview = XCTAttachment(image: try XCTUnwrap(renderer.nsImage), quality: .original)
            preview.name = scheme == .light ? "about-light" : "about-dark"
            preview.lifetime = .keepAlways
            add(preview)
        }
    }
}
