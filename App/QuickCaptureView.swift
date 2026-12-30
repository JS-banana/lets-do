import Carbon.HIToolbox
import SwiftUI

struct QuickCaptureView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var draft: CaptureDraft
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

    init(model: AppModel) {
        self.model = model
        draft = model.capture
    }

    var body: some View {
        CaptureSheet(draft: draft, loaded: model.loaded, close: {
            TaskWritingEditor.finishEditing()
            guard draft.persist() else { return false }
            dismissWindow(id: "capture")
            return true
        }, save: {
            if draft.save(using: model) { dismissWindow(id: "capture") }
        })
        .onAppear {
            draft.mainWindowID = nil
            draft.quickWindowOpen = true
        }
        .task {
            // A launch from the widget's quick capture opens only this window.
            GlobalCaptureHotKey.shared.install { [openWindow, model] in model.openQuickCapture(openWindow) }
            if !model.loaded { await model.start() }
        }
        .onOpenURL { url in
            guard case .capture(let schedule)? = AppDestination(url: url) else { return }
            draft.mainWindowID = nil
            draft.begin(schedule: schedule)
        }
        .onDisappear {
            draft.quickWindowOpen = false
            draft.persist()
        }
        .alert("未能保存", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("知道了") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .handlesExternalEvents(preferring: ["\(AppDestination.scheme)://capture"], allowing: ["\(AppDestination.scheme)://capture"])
    }
}

struct CaptureSheet: View {
    @ObservedObject var draft: CaptureDraft
    let loaded: Bool
    let close: () -> Bool
    let save: () -> Void
    var embedded = false
    var dismissal: InspectorDismissal.Handle?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @State private var showingDate = false
    @StateObject private var editor = TaskWritingEditorController()

    private var error: String? {
        draft.plan.error ?? draft.errorMessage
    }

    private var dateControl: TaskEditorDate {
        let ignore: (() -> Void)? = draft.dateFromTitle ? { draft.ignoreTitleDate() } : nil
        return TaskEditorDate(schedule: draft.plan.schedule, presented: $showingDate,
                              identifier: "captureDate", ignoreSuggestion: ignore) { schedule in
            draft.plan = ScheduleForm(schedule: schedule)
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TaskEditorHeader(closeLabel: "收起并保留草稿", closeID: "closeCapture", close: { _ = close() }) {
                dateControl.disabled(!loaded)
                Spacer(minLength: 0)
                TaskBookmarkButton(bookmarked: $draft.bookmarked).disabled(!loaded)
                TaskEditorMenu {
                    Section("插入模板") {
                        TemplateChoices(editor: editor)
                    }
                }
                .disabled(!loaded)
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red).padding(.horizontal, 20).padding(.top, 10)
            } else if draft.content.hasText && !draft.content.hasTitle {
                Text("补上第一行的标题后即可添加").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 10)
            }
            TaskWritingEditor(content: $draft.content, autofocus: true, editable: loaded,
                              datePresented: showingDate, controller: editor, create: save,
                              canCreate: loaded && draft.content.hasTitle && draft.plan.error == nil)
        }
        .background(theme.surface(colorScheme))
        .tint(theme.accentText(colorScheme))
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .background(InspectorDismissal(handle: dismissal, enabled: !showingDate, dismiss: close))
        .frame(minWidth: embedded ? 0 : 380, maxWidth: embedded ? .infinity : 520,
               minHeight: embedded ? 0 : 320, maxHeight: embedded ? nil : 600)
    }
}

extension AppModel {
    /// The menu and the global shortcut open capture like the widget's quick capture: unscheduled.
    func openQuickCapture(_ openWindow: OpenWindowAction) {
        capture.mainWindowID = nil
        capture.begin(schedule: .none)
        openWindow(id: "capture", value: "capture")
        NSApp.activate()
    }
}

/// A system-wide shortcut that opens the quick capture window from any app while
/// Let’s Do is running. Carbon hot keys need no Accessibility permission.
@MainActor
final class GlobalCaptureHotKey: ObservableObject {
    static let shared = GlobalCaptureHotKey()
    static let enabledKey = "GlobalCaptureHotKeyEnabled"
    static let shortcut = "⌃⌥N"

    @Published private(set) var failure: String?
    @Published private(set) var enabled = UserDefaults.standard.object(forKey: GlobalCaptureHotKey.enabledKey) == nil
        || UserDefaults.standard.bool(forKey: GlobalCaptureHotKey.enabledKey)
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var action: (() -> Void)?

    func install(_ action: @escaping () -> Void) {
        self.action = action
        update()
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        self.enabled = enabled
        update()
    }

    private func update() {
        guard enabled, action != nil else {
            if let hotKey { UnregisterEventHotKey(hotKey) }
            hotKey = nil
            failure = nil
            return
        }
        guard hotKey == nil else { return }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in GlobalCaptureHotKey.shared.action?() }
                return noErr
            }, 1, &event, nil, &handler)
            guard installed == noErr else {
                handler = nil
                failure = "无法启用 \(Self.shortcut)，请重新打开应用后再试。"
                return
            }
        }
        let id = EventHotKeyID(signature: OSType(0x4C44_4F51), id: 1) // "LDOQ"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id,
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { hotKey = nil }
        failure = status == noErr ? nil : "\(Self.shortcut) 已被其他应用占用，暂时无法使用。"
    }
}
