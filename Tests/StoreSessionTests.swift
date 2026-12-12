import Foundation
import CoreData
import XCTest
@testable import LetsDo

final class StoreSessionTests: XCTestCase {
    func testDistributionHostAndWidgetResolveOneIsolatedLibraryRoot() throws {
        let home = URL(fileURLWithPath: "/isolated-home/example", isDirectory: true)
        let appID = "com.example.probe.mac"
        let widgetID = appID + ".widget"
        let widgetSupport = home.appendingPathComponent("Library/Containers/\(widgetID)/Data/Library/Application Support", isDirectory: true)
        let host = try StoreSession.distributionBaseURL(
            bundleIdentifier: appID, appIdentifier: appID, widgetIdentifier: widgetID,
            applicationSupport: home.appendingPathComponent("Library/Application Support", isDirectory: true), userHome: home)
        let widget = try StoreSession.distributionBaseURL(
            bundleIdentifier: widgetID, appIdentifier: appID, widgetIdentifier: widgetID,
            applicationSupport: widgetSupport, userHome: widgetSupport.deletingLastPathComponent().deletingLastPathComponent())

        XCTAssertEqual(host, widget)
        XCTAssertEqual(host, widgetSupport.appendingPathComponent("LetsDo/MacDistribution", isDirectory: true))
        XCTAssertFalse(host.path.contains("Group Containers"))
    }

    func testDistributionStorageRejectsUnrelatedOrMalformedIdentities() {
        let home = URL(fileURLWithPath: "/isolated-home/example", isDirectory: true)
        let appID = "com.example.probe.mac"
        for (bundle, app, widget) in [
            (nil, appID, appID + ".widget"),
            ("com.other.app", appID, appID + ".widget"),
            (appID, nil, appID + ".widget"),
            (appID, appID, nil),
            (appID, appID, appID),
            (appID, appID, "com.other.widget"),
            ("../app", "../app", "../app.widget"),
            ("com..app", "com..app", "com..app.widget"),
            (appID + "\n", appID + "\n", appID + "\n.widget"),
            ("$(LETSDO_APP_IDENTIFIER)", "$(LETSDO_APP_IDENTIFIER)", "$(LETSDO_APP_IDENTIFIER).widget")
        ] as [(String?, String?, String?)] {
            XCTAssertThrowsError(try StoreSession.distributionBaseURL(
                bundleIdentifier: bundle, appIdentifier: app, widgetIdentifier: widget,
                applicationSupport: home, userHome: home))
        }
    }

    func testBothBuildsRejectAmbiguousRunNamesAndKeepColdLaunchSelection() throws {
        XCTAssertNil(try StoreSession.runName(arguments: ["app"]))
        XCTAssertEqual(try StoreSession.local(arguments: ["app"]).namespace, "local-manual")
        for valid in ["a", "capture-01", String(repeating: "a", count: 70)] {
            XCTAssertEqual(try StoreSession.runName(arguments: ["app", "-LetsDoRun", valid]), valid)
            XCTAssertEqual(try StoreSession.local(arguments: ["app", "-LetsDoRun", valid]).namespace, "local-\(valid)")
        }
        for invalid in [
            ["app", "-LetsDoRun"], ["app", "-LetsDoRun", ""], ["app", "-LetsDoRun", "../manual"],
            ["app", "-LetsDoRun", "-NSDocumentRevisionsDebugMode", "YES"],
            ["app", "-LetsDoRun", String(repeating: "a", count: 71)],
            ["app", "-LetsDoRun", "one", "-LetsDoRun", "one"],
            ["app", "-LetsDoRun", "one", "-LetsDoRun", "two"], ["app", "-LetsDoRun=one"],
            ["app", "-LetsDoRun", "one\n"], ["app", "-LetsDoRun", "manual"],
            ["app", "-LetsDoRun", "MANUAL"], ["app", "-LetsDoRun", "mAnUaL"]
        ] {
            XCTAssertThrowsError(try StoreSession.runName(arguments: invalid))
            XCTAssertThrowsError(try StoreSession.local(arguments: invalid))
        }
        let previous = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-capture-01", ready: true)
        XCTAssertEqual(try StoreSession.distributionNamespace(run: StoreSession.runName(arguments: ["app"]), previous: previous), previous.namespace)
    }

    func testPublishedDistributionNamesRejectReservedVariantsAndMalformedRuns() throws {
        for name in ["dist-MANUAL", "dist-mAnUaL", "dist--test", "dist-a\n", "dist-"] {
            let previous = StoreSession(modelVersion: StoreSession.modelVersion, namespace: name, ready: true)
            XCTAssertThrowsError(try StoreSession.distributionNamespace(run: nil, previous: previous), name)
            XCTAssertThrowsError(try previous.distributionDirectory(at: FileManager.default.temporaryDirectory), name)
        }
        let manual = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-manual", ready: true)
        XCTAssertEqual(try StoreSession.distributionNamespace(run: nil, previous: manual), "dist-manual")
        XCTAssertThrowsError(try StoreSession.distributionNamespace(run: "manual", previous: nil))
    }

    func testDistributionPathsAllowNewDirectoriesAndRejectLinksAtEitherLevel() throws {
        let fm = FileManager.default
        let support = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: support) }
        let existing = support.appendingPathComponent("other-library", isDirectory: true)
        try fm.createDirectory(at: existing, withIntermediateDirectories: true)
        let session = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-check", ready: true)
        func root() throws -> URL {
            try StoreSession.distributionBaseURL(bundleIdentifier: "com.example.app.widget",
                                                 appIdentifier: "com.example.app", widgetIdentifier: "com.example.app.widget",
                                                 applicationSupport: support, userHome: support)
        }
        let base = try root()
        let library = try session.distributionDirectory(at: base)
        XCTAssertFalse(fm.fileExists(atPath: base.path))
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        XCTAssertEqual(try session.distributionDirectory(at: root()), library)
        try fm.removeItem(at: library)

        // Check both a link to a directory and a dangling link before anything is created.
        for destination in [existing, support.appendingPathComponent("absent")] {
            try fm.createSymbolicLink(at: library, withDestinationURL: destination)
            XCTAssertThrowsError(try session.distributionDirectory(at: root()))
            try fm.removeItem(at: library)
        }
        try fm.removeItem(at: base)
        for destination in [existing, support.appendingPathComponent("absent")] {
            try fm.createSymbolicLink(at: base, withDestinationURL: destination)
            XCTAssertThrowsError(try root())
            try fm.removeItem(at: base)
        }
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: existing.path).isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: support.appendingPathComponent("absent").path))
    }

    @MainActor
    func testStartupPublishesOnlyAfterValidatingTheSameBlockedLibrary() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let blocked = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-check", ready: false)
        let ready = StoreSession(modelVersion: StoreSession.modelVersion, namespace: blocked.namespace, ready: true)
        let other = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-other", ready: false)
        let directory = base.appendingPathComponent(blocked.namespace)
        let gate = base.appendingPathComponent("session.json")
        let id = UUID()
        let seed = try TaskStore(directory: directory)
        try seed.createTask(id: id, title: "待升级")
        try seed.close()
        try JSONEncoder().encode(other).write(to: gate, options: .atomic)
        let store = try TaskStore(directory: directory, session: ready)
        defer { try? store.close() }
        XCTAssertThrowsError(try store.startMainSession())
        XCTAssertEqual(try StoreSession.readPublished(at: base), other)
        try JSONEncoder().encode(blocked).write(to: gate, options: .atomic)
        XCTAssertThrowsError(try store.readableSnapshots())
        XCTAssertEqual(try store.startMainSession().tasks.map(\.id), [id])
        XCTAssertEqual(try StoreSession.readPublished(at: base), ready)

        let context = try XCTUnwrap(store.container?.viewContext)
        let item = try XCTUnwrap(context.fetch(NSFetchRequest<NSManagedObject>(entityName: "TaskItem")).first)
        item.setValue("{}", forKey: "scheduleJSON")
        try context.save()
        try JSONEncoder().encode(blocked).write(to: gate, options: .atomic)
        XCTAssertThrowsError(try store.startMainSession())
        XCTAssertEqual(try StoreSession.readPublished(at: base), blocked)
        XCTAssertThrowsError(try store.createTask(id: UUID(), title: "禁止写入"))
        let widget = try TaskStore(directory: directory, isExtension: true, session: ready)
        defer { try? widget.close() }
        XCTAssertThrowsError(try widget.startMainSession())
        XCTAssertThrowsError(try widget.snapshots())
    }

    @MainActor
    func testSessionSwitchPreservesLibrariesDraftsAndBlocksOldWriters() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("LetsDoModes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let local = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-first", ready: true)
        let other = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "dist-second", ready: true)
        let gate = base.appendingPathComponent("session.json")
        try JSONEncoder().encode(local).write(to: gate, options: .atomic)
        let localStore = try TaskStore(directory: base.appendingPathComponent(local.namespace), session: local)
        defer { try? localStore.close() }
        let localID = UUID(), otherID = UUID(), draftID = UUID()
        try localStore.createTask(id: localID, title: "只在本机", body: "本机正文")
        try localStore.saveDraft(.init(formatVersion: 1, id: draftID, taskID: localID, kind: .editor,
                                      title: "只在本机", body: "本机未提交文字", parentIDs: [localID], updatedAt: Date()))
        let blocked = StoreSession(modelVersion: StoreSession.modelVersion, namespace: "blocked", ready: false)
        try JSONEncoder().encode(blocked).write(to: gate, options: .atomic)
        XCTAssertThrowsError(try localStore.createTask(id: UUID(), title: "旧入口不得写入"))
        XCTAssertThrowsError(try localStore.snapshots())
        try localStore.close()

        try JSONEncoder().encode(other).write(to: gate, options: .atomic)
        let otherStore = try TaskStore(directory: base.appendingPathComponent(other.namespace), session: other)
        defer { try? otherStore.close() }
        XCTAssertTrue(try otherStore.snapshots().isEmpty)
        XCTAssertTrue(try otherStore.drafts().isEmpty)
        try otherStore.createTask(id: otherID, title: "另一个库的任务", body: "另一个库的正文")
        try JSONEncoder().encode(local).write(to: gate, options: .atomic)
        XCTAssertThrowsError(try otherStore.setCompleted(id: otherID, completed: true))
        try otherStore.close()

        let reopenedLocal = try TaskStore(directory: localStore.directory, session: local)
        defer { try? reopenedLocal.close() }
        XCTAssertEqual(try reopenedLocal.snapshots().map(\.id), [localID])
        XCTAssertEqual(try reopenedLocal.snapshots().first?.currentNote?.body, "本机正文")
        XCTAssertEqual(try reopenedLocal.drafts().first?.id, draftID)
        XCTAssertEqual(try reopenedLocal.drafts().first?.body, "本机未提交文字")
        try reopenedLocal.close()
        try JSONEncoder().encode(other).write(to: gate, options: .atomic)
        let reopenedOther = try TaskStore(directory: otherStore.directory, session: other)
        defer { try? reopenedOther.close() }
        XCTAssertEqual(try reopenedOther.snapshots().map(\.id), [otherID])
        XCTAssertEqual(try reopenedOther.snapshots().first?.currentNote?.body, "另一个库的正文")
    }
}
