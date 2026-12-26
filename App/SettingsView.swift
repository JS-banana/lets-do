import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct SettingsView: View {
    enum Page { case appearance, shortcuts, reminders, storage, about }

    @ObservedObject var model: AppModel
    @EnvironmentObject private var updates: MacUpdates
    @ObservedObject private var reminders: MacReminders
    @ObservedObject private var captureHotKey = GlobalCaptureHotKey.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @AppStorage(TaskTypeface.preference) private var fontFamily = TaskTypeface.defaultFamily
    @State private var showingWidgets = false
    @State private var document: ArchiveDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var backupMessage: String?
    @State private var backupError: String?
    @State private var storageCheckSucceeded: Bool?
    @Binding private var page: Page
    @State private var showingSyncRules = false
    @State private var showingStorageDetails = false

    init(model: AppModel, page: Binding<Page>) {
        self.model = model
        reminders = model.reminders
        _page = page
    }

    private var pageHeight: CGFloat {
        switch page {
        case .appearance:
            let showsScope = fontFamily == .handwriting && TaskTypeface.handwritingDescriptor != nil
            return showsScope ? 584 : 536
        case .shortcuts: return 274
        case .reminders:
            let base: CGFloat = reminders.autoSync || reminders.message != nil ? 334 : 246
            return showingSyncRules ? base + 144 : base
        case .storage: return showingStorageDetails ? 454 : 356
        case .about: return updates.available ? 300 : 244
        }
    }

    var body: some View {
        TabView(selection: $page) {
            AppearanceSettings()
                .tabItem { Label("外观", systemImage: "paintbrush") }
                .tag(Page.appearance)
            shortcuts
                .tabItem { Label("快捷入口", systemImage: "bolt") }
                .tag(Page.shortcuts)
            MacReminderSyncSettings(reminders: reminders, showingRules: $showingSyncRules)
                .tabItem { Label("提醒事项", systemImage: "checklist") }
                .tag(Page.reminders)
            storage
                .tabItem { Label("数据", systemImage: "externaldrive") }
                .tag(Page.storage)
            AboutView()
                .tabItem { Label("关于", systemImage: "info.circle") }
                .tag(Page.about)
        }
        .formStyle(.grouped)
        .tint(theme.accentText(colorScheme))
        .frame(width: 564, height: pageHeight)
        .onAppear {
            if page != .about && reminders.syncNeedsAttention { page = .reminders }
        }
        .onDisappear {
            if page == .about { page = .appearance }
        }
        .onExitCommand { dismiss() }
        .sheet(isPresented: $showingWidgets) {
            WidgetGalleryView(model: model) { url in
                showingWidgets = false
                dismiss()
                NSWorkspace.shared.open(url)
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Lets-Do-backup") { result in
            document = nil
            switch result {
            case .success: backupMessage = "备份已导出"
            case .failure(let error): reportBackupError(error)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let archive = try TaskArchive.decode(Data(contentsOf: url))
                guard model.loaded, let store = model.store else { throw AppError.unavailable("任务库尚未打开。") }
                try store.restoreIntoEmptyLocalStore(archive)
                backupMessage = "已恢复 \(archive.tasks.count) 项任务"
            } catch { reportBackupError(error) }
        }
        .alert("备份操作未完成", isPresented: Binding(get: { backupError != nil }, set: { if !$0 { backupError = nil } })) {
            Button("知道了") { backupError = nil }
        } message: { Text(backupError ?? "") }
        .onChange(of: model.storePath) { _, _ in
            storageCheckSucceeded = nil
            backupMessage = nil
        }
    }

    private var shortcuts: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { captureHotKey.enabled }, set: { captureHotKey.setEnabled($0) })) {
                    HStack(spacing: 10) {
                        Text("全局快捷键")
                        Text(GlobalCaptureHotKey.shortcut)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .toggleStyle(.switch)
                .accessibilityIdentifier("globalCaptureToggle")
            } header: {
                Text("快速记录")
            } footer: {
                if let failure = captureHotKey.failure {
                    Text(failure).foregroundStyle(.red)
                } else {
                    Text("Let’s Do 运行时，可以从任何应用快速记下任务。关闭主窗口后仍可使用。")
                }
            }

            Section {
                LabeledContent {
                    Button("预览布局…") { showingWidgets = true }
                        .disabled(!model.loaded)
                        .accessibilityIdentifier("previewWidgets")
                } label: {
                    Text("今天、本周计划和月历总览")
                }
            } header: {
                Text("桌面小组件")
            } footer: {
                Text(model.loaded ? "在桌面空白处点按右键，选择「编辑小组件」，搜索 Let’s Do 即可添加。"
                                  : "请先在「数据」页打开任务库，再预览小组件。")
            }
        }
    }

    private var storage: some View {
        Form {
            Section {
                LabeledContent {
                    Button("导出备份…", action: exportBackup)
                        .disabled(!model.loaded)
                        .accessibilityIdentifier("exportBackup")
                } label: {
                    settingLabel("备份任务", detail: "导出任务、项目标记和全部正文版本。")
                }
                LabeledContent {
                    Button("选择备份…") { importing = true }
                        .disabled(!model.loaded || !model.tasks.isEmpty || model.unreadableTasks > 0)
                        .accessibilityIdentifier("restoreBackup")
                } label: {
                    settingLabel("从备份恢复", detail: restoreHint)
                }
                if let backupMessage {
                    Label(backupMessage, systemImage: "checkmark.circle").foregroundStyle(.secondary)
                }
            } header: {
                Text("备份与恢复")
            } footer: {
                Text("JSON 备份可能含有私人内容，请妥善保管。")
            }

            Section("本机任务库") {
                LabeledContent {
                    Button(model.loaded ? "检查存储" : "重新打开任务库") {
                        Task {
                            if model.loaded { storageCheckSucceeded = model.reload() }
                            else { await model.start() }
                        }
                    }
                    .accessibilityIdentifier("checkLocalStorage")
                } label: {
                    Text(storageStatus).fixedSize(horizontal: false, vertical: true)
                }
                if !model.storePath.isEmpty {
                    DisclosureGroup("存储详情", isExpanded: $showingStorageDetails) {
                        Text(model.storePath).font(.caption.monospaced()).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private var restoreHint: String {
        if !model.loaded { return "请先打开本机任务库。" }
        if model.unreadableTasks > 0 { return "有任务暂时无法读取，不能恢复备份。" }
        if !model.tasks.isEmpty { return "仅支持空任务库，回收站中的任务也计入在内。" }
        return "选择 JSON 备份，恢复到当前空任务库。"
    }

    private func settingLabel(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var storageStatus: String {
        guard model.loaded else { return model.status }
        if model.unreadableTasks > 0 { return "有 \(model.unreadableTasks) 条任务暂时无法读取" }
        guard let storageCheckSucceeded else { return "本机共 \(model.tasks.count) 项任务（含回收站）" }
        return storageCheckSucceeded ? "已读取 \(model.tasks.count) 项任务（含回收站）" : "读取失败，请重新检查。"
    }

    private func exportBackup() {
        guard model.loaded, let store = model.store else { return }
        do {
            document = try ArchiveDocument(data: store.archive().encoded())
            exporting = true
        } catch { reportBackupError(error) }
    }

    private func reportBackupError(_ error: Error) {
        guard (error as? CocoaError)?.code != .userCancelled else { return }
        backupMessage = nil
        backupError = error.localizedDescription
    }
}

struct ArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
