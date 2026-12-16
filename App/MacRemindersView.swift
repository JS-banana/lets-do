import SwiftUI

/// Import stays a quiet icon until the connected list has reminders to bring in.
struct MacReminderImportEntry: View {
    @ObservedObject var reminders: MacReminders
    let open: () -> Void
    /// The last count read without a refresh in flight; a refresh clears candidates first.
    @State private var settled = 0

    private var current: Int { reminders.selectedListID == nil ? 0 : reminders.manualCandidates.count }

    var body: some View {
        entry(count: reminders.busy ? settled : current)
            .onChange(of: reminders.busy, initial: true) { _, busy in if !busy { settled = current } }
            .onChange(of: current) { _, value in if !reminders.busy { settled = value } }
    }

    @ViewBuilder
    private func entry(count: Int) -> some View {
        if count > 0 {
            Button("提醒事项有 \(count) 条新事项", systemImage: "tray.and.arrow.down.fill", action: open)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("reminderImportNew")
        } else if !reminders.autoSync {
            Button("从提醒事项导入", systemImage: "tray.and.arrow.down", action: open)
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                .help("从提醒事项导入")
                .accessibilityIdentifier("reminderImport")
        }
    }
}

/// A paused or blocked sync is otherwise visible only inside Settings, so the settings entry carries it.
struct MacReminderSettingsHint: View {
    @ObservedObject var reminders: MacReminders
    var open: () -> Void = {}
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    var body: some View {
        if let issue = reminders.syncAttention {
            Button(action: open) {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text(issue)
                        .font(.caption)
                        .foregroundStyle(.primary.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(Color.orange.opacity(colorScheme == .dark ? (hovered ? 0.22 : 0.16) : (hovered ? 0.16 : 0.11)))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .help(issue)
            .accessibilityLabel(issue)
            .accessibilityIdentifier("reminderSyncAttention")
        }
    }
}

struct MacReminderImportView: View {
    @ObservedObject var reminders: MacReminders
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("从提醒事项导入").font(.title2.bold())
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(reminders.autoSync
                 ? "普通提醒会自动加入待办。带链接或重复的提醒可在这里手动导入；重复提醒只复制到 Mac，原系列保留。"
                 : "导入的任务会出现在「待办」，可在这里安排日期。原提醒和截止日期保留在提醒事项中。")
                .foregroundStyle(.secondary)
            MacReminderListPicker(reminders: reminders)
            if reminders.authorized, reminders.selectedListID != nil {
                Divider()
                if reminders.busy {
                    ProgressView("正在读取清单…")
                } else if reminders.manualCandidates.isEmpty && reminders.message == nil {
                    Text("这份清单里没有可导入的未完成事项。").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(reminders.manualCandidates) { item in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title)
                                        if !item.notes.isEmpty {
                                            Text(item.notes).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                        if let due = item.dueLabel {
                                            Text("原截止：\(due)").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Button("导入") { reminders.importCandidate(item) }
                                        .accessibilityLabel("导入\(item.title)")
                                }
                                Divider()
                            }
                        }
                    }
                }
            }
            if let message = reminders.message { Text(message).font(.callout).textSelection(.enabled) }
            Spacer(minLength: 0)
        }
        .padding(22).frame(minWidth: 420, idealWidth: 490, minHeight: 330, idealHeight: 400)
        .task { await reminders.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reminders.refresh() } }
        }
    }
}

struct MacReminderSyncSettings: View {
    @ObservedObject var reminders: MacReminders
    @Binding var showingRules: Bool
    private struct Preview: Equatable {
        let store: ObjectIdentifier
        let list: MacReminderList
        let push: Int
        let imports: Int
    }
    @State private var preview: Preview?
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                if !reminders.authorized && reminders.canRequestPermission {
                    LabeledContent {
                        Button("允许访问…") { Task { await reminders.requestPermission() } }
                            .disabled(reminders.busy)
                            .accessibilityIdentifier("requestRemindersAccess")
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminders.autoSync ? "恢复提醒事项访问" : "使用 Apple 提醒事项")
                            Text(reminders.autoSync ? "已保存原清单和同步设置。" : "在 iPhone 上查看和完成 Mac 里的任务。")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    MacReminderListPicker(reminders: reminders, showsAccountHint: false)
                }
                // Keep the off switch reachable if a connected account loses access.
                if reminders.autoSync || (reminders.authorized && reminders.selectedListID != nil) {
                    Toggle("与提醒事项同步", isOn: Binding(get: { reminders.autoSync }, set: { on in
                        Task {
                            if on { await prepare() }
                            else { await reminders.setAutoSync(false) }
                        }
                    }))
                    .toggleStyle(.switch)
                    .disabled(!reminders.autoSync && reminders.busy)
                    .accessibilityIdentifier("autoSyncReminders")
                }
            } header: {
                Text(reminders.authorized ? "同步清单" : "访问权限")
            } footer: {
                if !reminders.authorized && reminders.autoSync {
                    Text("恢复访问后会继续同步原清单。如需暂停，请先关闭同步。")
                } else if !reminders.authorized {
                    Text("允许访问后，选择一份清单，再决定是否开启同步。")
                } else if reminders.selectedListID == nil {
                    Text("请先选择清单。要在 iPhone 上使用，请选择 iCloud 账户下的清单。")
                } else {
                    Text("更换清单会暂停同步。要在 iPhone 上使用，请选择 iCloud 清单。")
                }
            }

            let showsCounts = reminders.autoSync && reminders.authorized && reminders.selectedListID != nil
            if showsCounts || reminders.message != nil {
                Section("同步状态") {
                    if showsCounts {
                        LabeledContent("已同步", value: "\(reminders.syncSummary.synced) 条")
                        if reminders.syncSummary.needsReview > 0 {
                            LabeledContent("需要核对", value: "\(reminders.syncSummary.needsReview) 条")
                        }
                        if reminders.syncSummary.unlinked > 0 {
                            LabeledContent("未自动关联或导入", value: "\(reminders.syncSummary.unlinked) 条")
                        }
                    }
                    if let message = reminders.message {
                        Text(message).font(.callout).textSelection(.enabled)
                    }
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Button { showingRules.toggle() } label: {
                        HStack {
                            Text("哪些变化会同步？")
                            Spacer()
                            Image(systemName: showingRules ? "chevron.down" : "chevron.right")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("toggleReminderRules")
                    .accessibilityValue(showingRules ? "已展开" : "已收起")
                    if showingRules {
                        Divider()
                        rule("新增", "Let’s Do 运行时，新任务会发到所选清单，普通新提醒会导入 Mac。")
                        rule("修改", "标题和日期双向同步。两边都改了同一项时，以 Mac 为准。")
                        rule("完成", "两边都能勾选完成。在手机上取消勾选，Mac 任务仍保留完成状态。")
                        rule("删除", "在 Mac 把任务移入回收站会删除对应提醒。删除提醒会保留 Mac 任务。")
                        rule("关闭同步", "停止导入和推送。手机上已关联提醒的完成状态仍会传回 Mac。")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await reminders.refresh(forPreview: true) }
        .alert("开启提醒事项同步？", isPresented: $confirming, presenting: preview) { previous in
            Button("开启同步") { Task { await prepare(accepting: previous) } }
            Button("取消", role: .cancel) {}
        } message: { proposed in
            Text("将把 \(proposed.push) 条未完成任务新建到「\(proposed.list.sourceTitle) · \(proposed.list.title)」，并导入 \(proposed.imports) 条提醒。已关联或曾导入的提醒会在原清单核对。Mac 回收任务也会删除已同步的原提醒，包括暂停期间回收的任务。")
        }
    }

    private func rule(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).fontWeight(.medium).frame(width: 58, alignment: .leading)
            Text(detail).lineSpacing(3).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func prepare(accepting previous: Preview? = nil) async {
        guard !reminders.busy, !reminders.autoSync, let store = reminders.attachedStoreID,
              let list = reminders.lists.first(where: { $0.id == reminders.selectedListID }),
              previous == nil || (previous?.store == store && previous?.list.scope == list.scope) else { return }
        await reminders.refresh(forPreview: true)
        guard !Task.isCancelled, reminders.attachedStoreID == store,
              reminders.selectedListID == list.id, reminders.canPreviewSync else { return }
        let counts = reminders.syncPreview()
        guard reminders.canPreviewSync else { return }
        let current = Preview(store: store, list: list, push: counts.push, imports: counts.importCount)
        if current == previous || (counts == (0, 0) && !reminders.hasPriorLinks) {
            await reminders.setAutoSync(true, expecting: list.scope)
        } else {
            preview = current
            confirming = true
        }
    }
}

struct MacReminderListPicker: View {
    @ObservedObject var reminders: MacReminders
    var showsAccountHint = true

    var body: some View {
        if reminders.authorized {
            HStack {
                Picker("提醒事项清单", selection: Binding(
                    get: { reminders.selectedListID },
                    set: { id in Task { await reminders.selectList(id) } }
                )) {
                    Text("请选择清单").tag(nil as String?)
                    ForEach(reminders.lists) { list in
                        Text("\(list.sourceTitle) · \(list.title)").tag(Optional(list.id))
                    }
                }
                Button("刷新", systemImage: "arrow.clockwise") { Task { await reminders.refresh() } }
                    .labelStyle(.iconOnly).help("刷新清单")
            }.disabled(reminders.busy)
            if reminders.lists.isEmpty && !reminders.busy {
                Text("没有可用的可写清单。请先在系统提醒事项中创建清单，然后刷新。")
                    .font(.callout).foregroundStyle(.secondary)
            } else if showsAccountHint {
                Text("要在 iPhone 上使用，请选择 iCloud 账户下的清单。").font(.callout).foregroundStyle(.secondary)
            }
        } else if reminders.canRequestPermission {
            Button("允许访问提醒事项") { Task { await reminders.requestPermission() } }
                .disabled(reminders.busy)
        } else {
            Text("请在「系统设置 → 隐私与安全性 → 提醒事项」中允许 Let’s Do 访问，再回来刷新。")
            Button("重新检查权限") { Task { await reminders.refresh() } }
                .disabled(reminders.busy)
        }
    }
}
struct MacReminderHandoffView: View {
    @ObservedObject var reminders: MacReminders
    let task: TaskSnapshot
    let isCurrent: () -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.taskTypeface) private var typeface
    @State private var includesDue = false
    @State private var due = Date()
    @State private var sending = false
    @State private var confirmingRetry = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(reminders.autoSync ? "提醒事项同步" : "发送到提醒事项").font(.title2.bold())
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(task.title).font(typeface.title())
            if let list = reminders.handoffListLabel(for: task.id) {
                Text("原清单：\(list)").font(.callout).foregroundStyle(.secondary)
            }
            if !reminders.authorized && reminders.handoffStatus(for: task.id) != .notSent {
                MacReminderListPicker(reminders: reminders)
            }
            switch reminders.handoffStatus(for: task.id) {
            case .sent:
                Label("这项任务已发送", systemImage: "checkmark.circle")
                Text("在 iPhone 的提醒事项里完成后，下次 Mac 读取到该状态时，会完成这里的任务。")
                    .foregroundStyle(.secondary)
            case .needsReview:
                if reminders.autoSync {
                    Text("请先在系统提醒事项里核对原清单。").foregroundStyle(.secondary)
                    if reminders.canResetHandoff(for: task.id) {
                        Button("重新同步…") { confirmingRetry = true }.disabled(sending)
                    } else {
                        Text("读取到原清单和当前清单后，可以重新同步。").font(.callout)
                        Button("刷新状态") { Task { await reminders.refresh() } }.disabled(reminders.busy)
                    }
                } else {
                    Text("发送结果待核实。请先查看原清单，再刷新关联状态。").foregroundStyle(.secondary)
                    HStack {
                        Button("刷新状态") { Task { await reminders.refresh() } }
                        if reminders.canRetryHandoff(for: task.id) {
                            Button("核对后重新发送…") { confirmingRetry = true }
                        }
                    }.disabled(reminders.busy || sending)
                }
            case .notSent:
                if !reminders.autoSync {
                    Text("发送已保存的标题。你可以单独设置提醒事项的截止日。").foregroundStyle(.secondary)
                    MacReminderListPicker(reminders: reminders)
                    if reminders.authorized, reminders.selectedListID != nil {
                        Toggle("设置提醒事项的截止日", isOn: $includesDue)
                        if includesDue {
                            DatePicker("截止日", selection: $due, displayedComponents: [.date])
                        }
                        Button("发送") {
                            guard !sending, isCurrent() else { return }
                            sending = true
                            let day = includesDue ? Day(date: due, timeZone: .current) : nil
                            Task {
                                defer { sending = false }
                                guard isCurrent() else { return }
                                await reminders.sendTask(task.id, due: day)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(sending || reminders.busy || task.deletedAt != nil || task.isCompleted || !isCurrent())
                    }
                }
            }
            if let message = reminders.message { Text(message).font(.callout).textSelection(.enabled) }
        }
        .padding(22).frame(minWidth: 420, idealWidth: 470)
        .confirmationDialog(reminders.autoSync ? "重新同步这项任务？" : "已在原清单里核实这条提醒仍未出现？", isPresented: $confirmingRetry) {
            Button(reminders.autoSync ? "重新同步" : "重新发送到原清单") {
                Task {
                    guard !sending, isCurrent() else { return }
                    sending = true
                    defer { sending = false }
                    if reminders.autoSync { await reminders.resetHandoff(task.id) }
                    else { await reminders.retryHandoff(task.id, due: nil) }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(reminders.autoSync
                 ? "原提醒可能已被删除或复制。会先在当前清单查找同一任务链接，唯一匹配时恢复关联，找不到才按当前安排新建。"
                 : "请先等系统提醒事项完成同步。Let’s Do 会再检查一次原清单；如果原提醒延迟到达，仍可能出现两条。")
        }
        .task { await reminders.refresh() }
    }
}
