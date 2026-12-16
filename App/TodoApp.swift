import Foundation
import SwiftUI

@main
struct TodoApp: App {
    @StateObject private var model = AppModel()
    @State private var settingsPage = SettingsView.Page.appearance
    @AppStorage(AppAppearance.preference) private var appearance = AppAppearance.system
    @AppStorage(AppTheme.preference) private var theme = AppTheme.defaultTheme
    @AppStorage(CanvasBackdrop.preference) private var backdrop = CanvasBackdrop.defaultBackdrop
    @AppStorage(TaskTypeface.preference) private var fontFamily = TaskTypeface.defaultFamily
    @AppStorage(TaskTypeface.scopePreference) private var fontScope = TaskTypeface.Scope.titles
    private var taskTypeface: TaskTypeface { TaskTypeface(family: fontFamily, scope: fontScope) }
    @StateObject private var updates = MacUpdates()
    @Environment(\.scenePhase) private var scenePhase
    private let isUnitTestHost = ProcessInfo.processInfo.environment["LETSDO_UNIT_TEST_HOST"] == "1"

    init() {
        if !isUnitTestHost { TaskTypeface.preparePreferences(in: .standard) }
    }

    var body: some Scene {
        WindowGroup("Let’s Do", id: "main") {
            MainView(model: model)
                .environmentObject(updates)
                .environment(\.taskTypeface, taskTypeface)
                .environment(\.appTheme, theme)
                .environment(\.canvasBackdrop, backdrop)
                .preferredColorScheme(appearance.scheme)
                .task {
                    // Hosted tests open their own temporary TaskStore instances.
                    guard !isUnitTestHost else { return }
                    updates.startIfEnabled()
                    if !model.loaded { await model.start() }
                }
                .frame(minWidth: 680, minHeight: 560)
                .handlesExternalEvents(preferring: ["\(AppDestination.scheme)://task", "\(AppDestination.scheme)://calendar", "\(AppDestination.scheme)://open"],
                                      allowing: ["\(AppDestination.scheme)://task", "\(AppDestination.scheme)://calendar", "\(AppDestination.scheme)://open"])
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 800)
        .handlesExternalEvents(matching: ["\(AppDestination.scheme)://task", "\(AppDestination.scheme)://calendar", "\(AppDestination.scheme)://open"])
        .commands {
            TaskCommands(model: model, settingsPage: $settingsPage)
            CommandGroup(after: .appInfo) {
                if updates.available {
                    Button(updates.checkTitle) { updates.check() }
                        .disabled(!updates.canCheck)
                    Toggle("自动检查更新", isOn: $updates.automatic)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && model.loaded {
                Task {
                    model.reload()
                    await model.reminders.refreshIfConnected(onActivation: NSApp.isActive)
                }
            }
        }
        WindowGroup("添加任务", id: "capture", for: String.self) { _ in
            // A restored capture scene has its own automatic startup task.
            if !isUnitTestHost {
                QuickCaptureView(model: model)
                    .environment(\.taskTypeface, taskTypeface)
                    .environment(\.appTheme, theme)
                    .environment(\.canvasBackdrop, backdrop)
                    .preferredColorScheme(appearance.scheme)
            }
        } defaultValue: { "capture" }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 440, height: 340)
        .windowResizability(.contentSize)
        .commandsRemoved()
        .handlesExternalEvents(matching: ["\(AppDestination.scheme)://capture"])

        Settings {
            SettingsView(model: model, page: $settingsPage)
                .environmentObject(updates)
                .environment(\.appTheme, theme)
                .environment(\.canvasBackdrop, backdrop)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .preferredColorScheme(appearance.scheme)
        }
    }
}

private struct NewTaskActionKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var newTask: (() -> Void)? {
        get { self[NewTaskActionKey.self] }
        set { self[NewTaskActionKey.self] = newValue }
    }
}

private struct TaskCommands: Commands {
    let model: AppModel
    @Binding var settingsPage: SettingsView.Page
    @FocusedValue(\.newTask) private var newTask
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 Let’s Do") {
                settingsPage = .about
                openSettings()
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("新建任务") { newTask?() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(newTask == nil)
            Button("新建窗口") { openWindow(id: "main") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("快速记录") { model.openQuickCapture(openWindow) }
                .keyboardShortcut("n", modifiers: [.control, .option])
        }
    }
}
