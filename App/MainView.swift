import SwiftUI

struct MainView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var captureSession: CaptureDraft
    @EnvironmentObject private var updates: MacUpdates
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @Environment(\.canvasBackdrop) private var backdrop
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var quickEntryFocused: Bool
    @State private var quickEntrySubmitCount = 0
    @FocusState private var macSearchFocused: Bool
    @State private var macSearchExpanded = false
    @State private var mainWindowID = UUID()
    @State private var detailDismissal = InspectorDismissal.Handle()
    @State private var search = ""
    @State private var earlierExpanded = true
    @State private var finishing: [UUID: UUID] = [:]
    @State private var destination = TaskDestination.today
    @State private var section = Workspace.month
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var showingReminderImport = false
    @State private var calendarDrawer: CalendarDrawer?
    @StateObject private var weekDrag = WeekTaskDrag()
    @State private var calendarDay = Day(date: Date(), timeZone: .current)

    init(model: AppModel) {
        self.model = model
        captureSession = model.capture
    }

    private enum Workspace: String, CaseIterable {
        case month = "月", week = "周"
    }

    private var hasCaptureDraft: Bool { captureSession.content.hasText }
    private var captureInThisWindow: Bool { captureSession.mainWindowID == mainWindowID }
    private var anotherEntryOwnsCapture: Bool {
        captureSession.quickWindowOpen
            || (captureSession.mainWindowID != nil && captureSession.mainWindowID != mainWindowID)
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var destinationSelection: Binding<TaskDestination> {
        Binding(get: { destination }, set: { next in
            if next == .calendar && destination != .calendar {
                calendarDay = Day(date: .now, timeZone: .current)
                section = .month
            }
            navigate(next)
        })
    }

    /// Keyboard shortcuts and accessibility actions can switch tasks without an outside click.
    @discardableResult
    private func selectTask(_ id: UUID?) -> Bool {
        if model.selection == id { return true }
        guard model.selection == nil || detailDismissal.closeIfNeeded() else { return false }
        model.selection = id
        return true
    }

    @discardableResult
    private func navigate(_ next: TaskDestination) -> Bool {
        guard selectTask(nil) else { return false }
        TaskWritingEditor.finishEditing()
        if captureInThisWindow { captureSession.mainWindowID = nil }
        calendarDrawer = nil
        macSearchExpanded = false
        macSearchFocused = false
        search = ""
        finishing.removeAll()
        destination = next
        if !anotherEntryOwnsCapture {
            captureSession.begin(schedule: contextCaptureSchedule, bookmarked: next == .projects)
        }
        return true
    }

    private func collection(in page: TaskDestination, matching query: String) -> [TaskSnapshot] {
        if page == .trash {
            return ProjectList.trash(in: model.tasks, matching: query)
        }
        if !query.isEmpty {
            return model.active.filter { $0.title.localizedStandardContains(query) }
        }
        switch page {
        case .projects:
            return ProjectList.open(in: model.tasks, including: Set(finishing.keys))
        case .todo:
            return ProjectList.todoOpen(in: model.tasks, including: Set(finishing.keys))
        case .completed:
            return ProjectList.completed(in: model.tasks)
        case .today:
            return model.active
        case .calendar, .trash:
            return []
        }
    }

    private var searchPrompt: String {
        switch destination {
        case .projects: "搜索项目的标题和正文"
        case .trash: "搜索回收站"
        default: "搜索任务标题"
        }
    }

    var body: some View {
        Group {
            macWorkspace
                .sheet(isPresented: $showingReminderImport) {
                    MacReminderImportView(reminders: model.reminders)
                }
        }
        .tint(theme.accentText(colorScheme))
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .background(theme.canvas(colorScheme))
        .onChange(of: model.storePath) { _, _ in
            search = ""
            finishing.removeAll()
            showingReminderImport = false
        }
        .onChange(of: calendarDay) { _, _ in
            // A calendar cell can change the day and open capture with its own schedule.
            if destination == .calendar && !captureInThisWindow && !anotherEntryOwnsCapture && !hasCaptureDraft {
                captureSession.begin(schedule: contextCaptureSchedule)
            }
        }
        .onOpenURL(perform: openURL)
        .alert("操作未完成", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("知道了") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private enum CalendarDrawer: Equatable {
        case day
        case week(WeekTaskList)
    }

    private var visibleCalendarDrawer: CalendarDrawer? {
        destination == .calendar && query.isEmpty && model.loaded ? calendarDrawer : nil
    }

    private var planningFromWeekList: Bool {
        if case .week = visibleCalendarDrawer { return true }
        return false
    }

    private var macWorkspace: some View {
        let newTaskAction: (() -> Void)? = model.loaded ? { beginContextCapture() } : nil
        return GeometryReader { geometry in
            NavigationSplitView(columnVisibility: $columns) {
                TaskSidebar(destination: destinationSelection, reminders: model.reminders)
                    .navigationSplitViewColumnWidth(min: 180, ideal: 216, max: 240)
            } detail: {
                GeometryReader { detail in
                    let editing = captureInThisWindow || model.selected != nil
                    let width = editing ? min(480, max(344, detail.size.width * 0.42)) :
                        (planningFromWeekList ? 300 : 340)
                    // The card keeps a gap on both sides, so the list beside it gives up both.
                    let reserved = width + Self.drawerInset * 2
                    let split = drawerIsOpen && (planningFromWeekList ||
                        detail.size.width - reserved >= (destination == .calendar ? 540 : 364))
                    VStack(spacing: 0) {
                        if model.loaded && destination == .calendar && query.isEmpty {
                            macCalendarDateControls.transition(.opacity)
                        }
                        macContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.trailing, split ? reserved : 0)
                            .overlay(alignment: .trailing) {
                                macDrawer(width: min(width, detail.size.width - Self.drawerInset * 2), split: split)
                            }
                            .coordinateSpace(.named("weekTaskBoard"))
                    }
                    // The drawer and the content beside it resize in one animation, including when
                    // a calendar list gives way to the wider editor.
                    .animation(AppMotion.layout(reduceMotion), value: drawerIsOpen)
                    .animation(AppMotion.layout(reduceMotion), value: editing)
                    .animation(AppMotion.state(reduceMotion), value: contentPage)
                }
                .background {
                    WorkspaceCanvasBackground(theme: theme, backdrop: backdrop)
                        .ignoresSafeArea()
                }
                .toolbar { macToolbar }
            }
            .navigationSplitViewStyle(.balanced)
            .onChange(of: geometry.size.width, initial: true) { previous, width in
                if previous == width || (previous < 840) != (width < 840) {
                    columns = width < 840 ? .detailOnly : .all
                }
            }
            .onChange(of: model.selection) { _, selected in
                if selected != nil && captureInThisWindow { captureSession.mainWindowID = nil }
            }
            .onChange(of: model.loaded) { _, loaded in
                if loaded && !anotherEntryOwnsCapture {
                    captureSession.begin(schedule: contextCaptureSchedule, bookmarked: destination == .projects)
                }
            }
            .onChange(of: search) { _, value in
                if !value.isEmpty {
                    guard selectTask(nil) else { search = ""; return }
                    if captureInThisWindow { captureSession.mainWindowID = nil }
                }
            }
        }
        .focusedSceneValue(\.newTask, newTaskAction)
        .task {
            guard ProcessInfo.processInfo.environment["LETSDO_UNIT_TEST_HOST"] != "1" else { return }
            GlobalCaptureHotKey.shared.install { [openWindow, model] in model.openQuickCapture(openWindow) }
        }
    }

    private var drawerIsOpen: Bool {
        captureInThisWindow || model.selected != nil || visibleCalendarDrawer != nil
    }

    private var macCalendarDateControls: some View {
        let isWeek = section == .week
        let monday = calendarDay.weekStart ?? calendarDay
        let sunday = monday.addingIfPossible(days: 6) ?? monday
        let title = isWeek ? weekToolbarTitle(from: monday, through: sunday) : AppStyle.monthLabel(calendarDay)
        return HStack(spacing: 12) {
            CalendarDateButton(day: $calendarDay, title: title)
                .accessibilityIdentifier(isWeek ? "calendarWeek" : "calendarMonth")
            MacCalendarNavigation(selectedDay: $calendarDay, isWeek: isWeek) { delta in
                if isWeek {
                    if let day = calendarDay.addingIfPossible(days: delta * 7), day.supportsCalendarGrid { calendarDay = day }
                } else if let day = MonthView.shiftedMonth(from: calendarDay, by: delta) {
                    calendarDay = day
                }
            }
            Spacer(minLength: 0)
            if isWeek { macWeekPendingButton }
            else { monthPendingMenu }
            Picker("日历视图", selection: Binding(get: { section }, set: { calendarDrawer = nil; section = $0 })) {
                ForEach(Workspace.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented).tint(theme.accent).frame(width: 94)
            .accessibilityIdentifier("calendarViews")
        }
        .frame(minHeight: 40)
        .padding(.horizontal, 20)
    }

    private func weekToolbarTitle(from firstDay: Day, through lastDay: Day) -> String {
        if firstDay.rawValue.prefix(7) == lastDay.rawValue.prefix(7), let date = Int(lastDay.rawValue.suffix(2)) {
            return "\(AppStyle.dayLabel(firstDay).dropLast())–\(date)日"
        }
        return "\(AppStyle.dayLabel(firstDay)) – \(AppStyle.dayLabel(lastDay))"
    }

    @ViewBuilder
    private var monthPendingMenu: some View {
        let pending = MonthPendingWeeks(month: calendarDay, tasks: model.active)
        if !pending.counts.isEmpty {
            Menu {
                ForEach(pending.counts.keys.sorted()) { monday in
                    let range = weekToolbarTitle(from: monday, through: monday.adding(days: 6))
                    Button("\(range) · \(pending.counts[monday, default: 0]) 项") {
                        openCalendar(day: MonthPendingWeeks.focusDay(for: monday, selectedDay: calendarDay), view: .week)
                        calendarDrawer = .week(.pending)
                    }
                }
            } label: {
                Label("待安排 \(pending.total)", systemImage: "list.bullet")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("查看这个月各周还未定到某天的任务")
            .accessibilityLabel("按周查看待安排任务")
            .accessibilityValue("\(pending.total) 项")
            .accessibilityIdentifier("monthPendingWeeks")
        }
    }

    private var macWeekPendingButton: some View {
        let monday = calendarDay.weekStart ?? calendarDay
        let count = WeekTaskList.pending.tasks(from: model.active, weekStart: monday, timeZone: .current).count
        let isOpen = calendarDrawer == .week(.pending)
        return Button { calendarDrawer = isOpen ? nil : .week(.pending) } label: {
            Label(count == 0 ? "待安排" : "待安排 \(count)", systemImage: "list.bullet")
                .foregroundStyle(isOpen ? theme.accentText(colorScheme) : .primary)
        }
        .buttonStyle(.borderless)
        .help("查看本周待安排")
        .accessibilityLabel("本周待安排")
        .accessibilityValue("\(count) 项")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier("showWeekPending")
    }

    /// The drawer floats as a card this far from the window's trailing and bottom edges.
    private static let drawerInset: CGFloat = 10

    private func macDrawer(width: CGFloat, split: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let dark = colorScheme == .dark
        return ZStack(alignment: .trailing) {
            if drawerIsOpen {
                Group {
                    if captureInThisWindow {
                        CaptureSheet(draft: captureSession, loaded: model.loaded, close: closeCaptureDrawer, save: {
                            if saveCapture() { captureSession.mainWindowID = nil }
                        }, embedded: true)
                    } else if let task = model.selected, let session = model.editSession {
                        TaskDetail(model: model, task: task, session: session, dismissal: detailDismissal)
                            .id(ObjectIdentifier(session))
                    } else if let drawer = visibleCalendarDrawer {
                        macCalendarAgenda(drawer)
                    }
                }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(theme.surface(colorScheme))
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(dark ? Color.white.opacity(0.11) : Color.primary.opacity(0.095), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
                // A card over the list casts a deeper shadow than one beside it.
                .shadow(color: .black.opacity(dark ? (split ? 0.26 : 0.4) : (split ? 0.06 : 0.14)),
                        radius: split ? 10 : 18, y: split ? 2 : 5)
                .padding(.top, 2)
                .padding([.trailing, .bottom], Self.drawerInset)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("workspaceDrawer")
                .transition(AppMotion.slide(from: .trailing, reduceMotion))
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .clipped()
    }

    private func closeCaptureDrawer() -> Bool {
        guard captureInThisWindow else { return true }
        TaskWritingEditor.finishEditing()
        guard captureSession.persist() else { return false }
        captureSession.mainWindowID = nil
        return true
    }

    private func macCalendarAgenda(_ drawer: CalendarDrawer) -> some View {
        let day = calendarDay
        let monday = day.weekStart ?? day
        let title: String
        let tasks: [TaskSnapshot]
        let empty: (symbol: String, title: String, message: String)
        switch drawer {
        case .day:
            title = AppStyle.dayLabel(day) + " · " + AppStyle.weekdayLabel(day)
            tasks = model.scheduled(on: day)
            empty = ("calendar", "这一天还空着", "需要时可以直接添加。")
        case .week(let list):
            title = list.title
            tasks = list.tasks(from: model.active, weekStart: monday, timeZone: .current)
            empty = list == .pending ? ("tray", "这一周都安排好了", "还没定到某天的任务会出现在这里。")
                                     : ("checkmark.circle", "此前各周都清空了", "之前没做完的任务会出现在这里。")
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                if !tasks.isEmpty {
                    Text("\(tasks.count) 项").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button { calendarDrawer = nil } label: {
                    Image(systemName: "xmark").frame(width: 28, height: 28)
                }.buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help("收起清单").accessibilityLabel("收起清单")
                    .accessibilityIdentifier(drawer == .day ? "closeDayTasks" : "closeWeekTasks")
                    .keyboardShortcut(macSearchExpanded ? nil : .cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            WorkspaceScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if tasks.isEmpty {
                        EmptyState(symbol: empty.symbol, title: empty.title, message: empty.message, compact: true) {
                            calendarAgendaAddAction(drawer, day: day)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 28)
                    }
                    ForEach(tasks) { task in
                        if drawer == .day {
                            TaskAgendaRow(task: task, complete: { model.toggleCompletion(task) }) { selectTask(task.id) }
                        } else {
                            macTaskRow(task, today: Day(date: Date(), timeZone: .current), showSchedule: drawer == .week(.previousWeeks))
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16)
            }
            if !tasks.isEmpty && drawer != .week(.previousWeeks) {
                Divider()
                calendarAgendaAddAction(drawer, day: day).padding(16)
            }
        }
        .accessibilityIdentifier(drawer == .day ? "dayTasks-\(day.rawValue)" : "weekTasks-\(monday.rawValue)")
    }

    @ViewBuilder
    private func calendarAgendaAddAction(_ drawer: CalendarDrawer, day: Day) -> some View {
        if drawer != .week(.previousWeeks) {
            Button(drawer == .day ? "添加任务" : "加入本周", systemImage: "plus") {
                if drawer == .day { beginCapture(day: day) }
                else { presentCapture(schedule: .week(start: day.weekStart ?? day)) }
            }.buttonStyle(.borderless)
                .accessibilityIdentifier(drawer == .day ? "addDayTask" : "addToWeek")
        }
    }

    @ToolbarContentBuilder
    private var macToolbar: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .primaryAction)
        }
        ToolbarItem(placement: .primaryAction) {
            if let feedback = model.undoFeedback {
                Button("撤销", systemImage: "arrow.uturn.backward") {
                    finishing[feedback.taskID] = nil
                    withAnimation(AppMotion.layout(reduceMotion)) { model.undoLastAction() }
                }
                .labelStyle(.titleAndIcon)
                .help(feedback.description)
                .accessibilityLabel(feedback.description)
                .accessibilityIdentifier("undoAction")
            }
        }
        if updates.updateAvailable {
            if #available(macOS 26.0, *), model.undoFeedback != nil {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(updates.checkTitle, systemImage: "arrow.up.circle.fill") { updates.check() }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(theme.accentText(colorScheme))
                    .disabled(!updates.canCheck)
                    .help("有新版本，点击查看更新内容")
                    .accessibilityIdentifier("showAvailableUpdate")
            }
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
        }
        ToolbarItem(placement: .primaryAction) { macSearchControl }
    }

    @ViewBuilder
    private var macSearchControl: some View {
        if macSearchExpanded {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(searchPrompt, text: $search)
                    .textFieldStyle(.plain)
                    .focused($macSearchFocused)
                    .accessibilityIdentifier("macSearchField")
                Button("结束搜索", systemImage: "xmark.circle.fill", action: endMacSearch)
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("结束搜索")
            }
            .padding(.horizontal, 8)
            .frame(width: 216, height: 30)
            .onExitCommand(perform: endMacSearch)
            .task {
                await Task.yield()
                macSearchFocused = true
            }
        } else {
            Button("搜索任务", systemImage: "magnifyingglass") {
                if captureInThisWindow && !closeCaptureDrawer() { return }
                macSearchExpanded = true
            }
            .labelStyle(.iconOnly)
            .help("搜索任务")
            .keyboardShortcut(model.selected == nil && !captureInThisWindow ? KeyboardShortcut("f") : nil)
            .accessibilityIdentifier("openMacSearch")
        }
    }

    private func endMacSearch() {
        macSearchFocused = false
        macSearchExpanded = false
        search = ""
    }

    /// Changing pages, or entering and leaving search, crossfades the whole content area.
    private var contentPage: String {
        "\(model.loaded)-\(destination)-\(query.isEmpty)"
    }

    private var macContent: some View {
        ZStack {
            if !model.loaded {
                VStack(spacing: 14) {
                    Text(model.status).foregroundStyle(.secondary)
                    Button("重新打开任务库") { Task { await model.start() } }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if destination == .calendar && query.isEmpty {
                plannerContent.frame(maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    macTaskCollection(now: context.date)
                }
                .id(contentPage)
                .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { unreadableNotice }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.loaded && query.isEmpty && destination.hasQuickEntry {
                quickEntry
                    .opacity(captureInThisWindow ? 0 : 1)
                    .allowsHitTesting(!captureInThisWindow)
                    .accessibilityHidden(captureInThisWindow)
            }
        }
    }

    private var quickEntrySchedule: TaskSchedule {
        let day = Day(date: Date(), timeZone: .current)
        return .allDay(start: day, endExclusive: day.addingIfPossible(days: 1) ?? day)
    }

    private var contextCaptureSchedule: TaskSchedule {
        switch destination {
        case .today: return quickEntrySchedule
        case .calendar:
            if calendarDrawer == .week(.pending) { return .week(start: calendarDay.weekStart ?? calendarDay) }
            if calendarDrawer == .week(.previousWeeks) { return .none }
            return .allDay(start: calendarDay, endExclusive: calendarDay.addingIfPossible(days: 1) ?? calendarDay)
        default: return .none
        }
    }

    private var quickEntry: some View {
        QuickEntryBar(
            captureSession: captureSession,
            isProjects: destination == .projects,
            contextCaptureSchedule: contextCaptureSchedule,
            focused: $quickEntryFocused,
            submitCount: quickEntrySubmitCount,
            save: saveQuickEntry,
            expand: beginContextCapture,
            onFocus: {
                dismissWindow(id: "capture")
                captureSession.quickWindowOpen = false
                captureSession.mainWindowID = nil
                captureSession.begin(schedule: contextCaptureSchedule, bookmarked: destination == .projects)
            }
        )
    }

    private func activateInlineCapture() {
        TaskWritingEditor.finishEditing()
        dismissWindow(id: "capture")
        captureSession.mainWindowID = nil
    }

    private func saveCapture() -> Bool {
        // A draft brought in from elsewhere or unmarked on the Projects page may not be a project.
        let bookmarked = captureSession.bookmarked
        guard captureSession.save(using: model) else { return false }
        if destination == .projects && !bookmarked { destination = .todo }
        return true
    }

    private func saveQuickEntry() {
        activateInlineCapture()
        guard captureSession.content.hasTitle else { return }
        guard captureSession.plan.error == nil else { return }
        guard selectTask(nil) else { return }
        if saveCapture() {
            quickEntrySubmitCount += 1
            captureSession.begin(schedule: contextCaptureSchedule, bookmarked: destination == .projects)
            quickEntryFocused = true
        }
    }

    // Keep a just-committed row in its group while the check mark appears. The task itself
    // already has its stored value, including in the calendar, search and other windows.
    private struct ListItem: ScheduledTask {
        let task: TaskSnapshot
        let finishing: Bool
        var id: UUID { task.id }
        var schedule: TaskSchedule { task.schedule }
        var isCompleted: Bool { task.isCompleted && !finishing }
    }

    private func collectionHeader(today: Day, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(query.isEmpty ? destination.rawValue : (destination == .projects ? "项目搜索结果" : "搜索结果"))
                .font(typeface.navigation(size: 24, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if destination == .today && query.isEmpty {
                Text(AppStyle.dayLabel(today) + " · " + AppStyle.weekdayLabel(today))
                    .foregroundStyle(.secondary)
            } else if !query.isEmpty {
                Text("“\(query)” · \(count) 项").foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if query.isEmpty && destination == .todo {
                MacReminderImportEntry(reminders: model.reminders) { showingReminderImport = true }
            }
        }
    }

    private func completedDateLabel(for task: TaskSnapshot) -> String? {
        guard let completedAt = task.completedAt,
              let label = AppStyle.dayLabel(for: completedAt) else { return nil }
        return "完成于 " + label
    }

    private func deletedDateLabel(for task: TaskSnapshot) -> String? {
        guard let deletedAt = task.deletedAt,
              let label = AppStyle.dayLabel(for: deletedAt) else { return nil }
        return "删除于 " + label
    }

    private func rowTrailingMeta(for task: TaskSnapshot) -> String? {
        switch destination {
        case .trash: return deletedDateLabel(for: task)
        case .completed where query.isEmpty: return completedDateLabel(for: task)
        default: return nil
        }
    }

    private func macTaskCollection(now: Date) -> some View {
        let today = Day(date: now, timeZone: .current)
        let projectSearch = (destination == .projects && !query.isEmpty)
            ? ProjectList.search(in: model.tasks, matching: query) : nil
        let tasks = projectSearch == nil ? collection(in: destination, matching: query) : []
        let count = projectSearch?.totalCount ?? tasks.count
        // Today and Todo group their rows by schedule; Projects, Completed, Trash and search list them flat.
        let sectioned = query.isEmpty && (destination == .today || destination == .todo)
        let items = sectioned ? tasks.map { ListItem(task: $0, finishing: finishing[$0.id] != nil) } : []
        let overview = sectioned && destination == .today ? TodayTasks(items, on: today, timeZone: .current) : nil
        let groups = sectioned && destination == .todo ? TodoSections(items, on: today, timeZone: .current).groups : []
        let isEmpty: Bool = if let projectSearch {
            projectSearch.isEmpty
        } else if let overview {
            overview.scheduled.isEmpty && overview.earlier.isEmpty
        } else {
            sectioned ? groups.isEmpty : tasks.isEmpty
        }
        return VStack(spacing: 0) {
            collectionHeader(today: today, count: count)
                .padding(.horizontal, 6)
                .frame(maxWidth: 880)
                .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12)
                .frame(maxWidth: .infinity)

            ZStack {
                if isEmpty {
                    // Center the illustration a little above the middle of what is visible.
                    GeometryReader { space in
                        collectionEmpty(now: now, finishedToday: overview?.finishedToday.count ?? 0)
                            .frame(width: space.size.width)
                            .position(x: space.size.width / 2, y: space.size.height * 0.4)
                    }
                    .transition(.opacity)
                } else {
                    WorkspaceScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if let projectSearch {
                                if !projectSearch.open.isEmpty {
                                    LazyVStack(spacing: 0) {
                                        ForEach(projectSearch.open) { task in
                                            macTaskRow(task, today: today, showSchedule: task.schedule != .none,
                                                       previewLines: 2, previewQuery: query)
                                        }
                                    }
                                }
                                if !projectSearch.completed.isEmpty {
                                    VStack(alignment: .leading, spacing: 3) {
                                        sectionHeader("已完成", count: projectSearch.completed.count)
                                            .padding(.leading, 6)
                                        LazyVStack(spacing: 0) {
                                            ForEach(projectSearch.completed) { task in
                                                macTaskRow(task, today: today, showSchedule: false,
                                                           previewLines: 2, previewQuery: query,
                                                           trailingMeta: completedDateLabel(for: task))
                                            }
                                        }
                                    }
                                    .accessibilityIdentifier("projectSearchCompleted")
                                }
                            } else if sectioned {
                                if let overview {
                                    todaySections(overview, on: today)
                                } else {
                                    ForEach(groups) { section in
                                        VStack(alignment: .leading, spacing: 3) {
                                            sectionHeader(section.group.title, count: section.items.count)
                                                .padding(.leading, 6)
                                            taskRows(section.items, on: today, showSchedule: section.group != .unscheduled)
                                        }
                                        .transition(.opacity)
                                        .accessibilityIdentifier("todoSection-\(section.group)")
                                    }
                                }
                            } else if destination == .projects {
                                LazyVStack(spacing: 0) {
                                    ForEach(tasks) { task in
                                        let isFinishing = finishing[task.id] != nil
                                        macTaskRow(task, today: today, showSchedule: task.schedule != .none,
                                                   previewLines: 2)
                                            .disabled(isFinishing)
                                            .allowsHitTesting(!isFinishing)
                                    }
                                }
                            } else {
                                LazyVStack(spacing: 0) {
                                    ForEach(tasks) { task in
                                        let meta = rowTrailingMeta(for: task)
                                        macTaskRow(task, today: today,
                                                   showSchedule: meta == nil && task.schedule != .none,
                                                   trailingMeta: meta)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: 880, alignment: .leading)
                        .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
                        .frame(maxWidth: .infinity)
                    }
                    .transition(.opacity)
                }
            }
            .animation(AppMotion.state(reduceMotion), value: isEmpty)
        }
        .accessibilityIdentifier(query.isEmpty ? "collection-\(destination)" : "searchResults")
    }

    @ViewBuilder
    private func collectionEmpty(now: Date, finishedToday: Int) -> some View {
        if !query.isEmpty {
            EmptyState(symbol: "magnifyingglass", motion: .swing,
                       title: destination == .projects ? "没有找到匹配的项目" : "没有找到匹配的任务",
                       message: destination == .projects ? "试试标题或正文里提到的关键词。" : "试试更短的标题关键词。") {
                Button("清除搜索") {
                    search = ""
                    macSearchFocused = true
                }
                .accessibilityIdentifier("clearSearch")
            }
        } else {
            switch destination {
            case .today where finishedToday > 0:
                let evening = Calendar.current.component(.hour, from: now) >= 17
                // Counts tasks planned for today that are done, wherever they were completed.
                EmptyState(symbol: "checkmark.circle", title: evening ? "今天可以收工了" : "今天的事都做完了",
                           message: evening ? "今天安排的 \(finishedToday) 件事都完成了，好好休息。"
                                            : "今天安排的 \(finishedToday) 件事都完成了。还有余力，就在下方再记一件。",
                           sparkles: true)
            case .today:
                EmptyState(symbol: "sun.max", motion: .breathe, title: "\(Self.greeting(at: now))，今天还空着",
                           message: "在下方写下一件事，按回车安排到今天。")
            case .projects:
                EmptyState(symbol: "flag", motion: .drop, title: "还没有项目",
                           message: "在下方写下想法或需求，或把待办里的任务标为项目。")
            case .todo:
                EmptyState(symbol: "list.bullet", title: "待办都清空了", message: "在下方记下一件事，按回车添加。")
            case .completed:
                EmptyState(symbol: "checkmark.circle", title: "还没有完成的任务", message: "做完的事会在这里慢慢攒起来。")
            case .trash:
                EmptyState(symbol: "trash", motion: .wiggle, title: "这里很干净",
                           message: "移入回收站的任务会留在这里，右键可以恢复。")
            case .calendar:
                EmptyView()
            }
        }
    }

    private static func greeting(at date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<11: "早上好"
        case 11..<13: "中午好"
        case 13..<18: "下午好"
        case 18..<23: "晚上好"
        default: "夜深了"
        }
    }

    private func taskRows(_ items: [ListItem], on day: Day, showSchedule: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                macTaskRow(item.task, today: day, showSchedule: showSchedule)
                    .disabled(item.finishing)
                    .allowsHitTesting(!item.finishing)
            }
        }
    }

    @ViewBuilder
    private func macTaskRow(_ task: TaskSnapshot, today: Day, showSchedule: Bool,
                            previewLines: Int = 1, previewQuery: String = "",
                            trailingMeta: String? = nil) -> some View {
        let canPlan = task.deletedAt == nil && (!task.isCompleted || finishing[task.id] != nil)
        let row = TaskAgendaRow(task: task, selected: model.selection == task.id,
                                showSchedule: showSchedule && task.schedule != .none,
                                showBookmark: destination != .projects,
                                previewQuery: previewQuery,
                                previewLines: previewLines,
                                trailingMeta: trailingMeta,
                                reschedule: canPlan ? { schedule in
            model.perform { try $0.scheduleTask(id: task.id, schedule: schedule) }
        } : nil, complete: { toggleRow(task) }, open: { selectTask(task.id) })
        .transition(.opacity)
        .contextMenu {
            if task.deletedAt != nil {
                Button("恢复任务") { model.perform { try $0.restoreTask(id: task.id) } }
            } else {
                if !task.isCompleted {
                    Button(task.isBookmarked ? "取消项目标记" : "标为项目",
                           systemImage: task.isBookmarked ? "flag.slash" : "flag") {
                        model.perform { try $0.setBookmarked(id: task.id, bookmarked: !task.isBookmarked) }
                    }
                    Divider()
                    planningActions(for: task, today: today)
                }
                Button(task.isCompleted ? "设为未完成" : "完成任务") { toggleRow(task) }
                Button("移入回收站", role: .destructive) {
                    if model.selection == task.id && !selectTask(nil) { return }
                    finishing[task.id] = nil
                    withAnimation(AppMotion.layout(reduceMotion)) { _ = model.moveToTrash(task) }
                }
            }
        }
        .accessibilityIdentifier("task-\(task.id.uuidString)")
        if planningFromWeekList {
            row.highPriorityGesture(weekDrag.gesture(for: task.id, selectedDay: $calendarDay, model: model))
                .opacity(weekDrag.taskID == task.id ? 0.5 : 1)
        } else {
            row.draggable(task.id.uuidString)
        }
    }

    private func toggleRow(_ task: TaskSnapshot) {
        guard !reduceMotion, query.isEmpty, destination.hasQuickEntry, !task.isCompleted else {
            withAnimation(AppMotion.layout(reduceMotion)) { _ = model.toggleCompletion(task) }
            return
        }
        guard let action = model.toggleCompletion(task) else { return }
        finishing[task.id] = action.id
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard finishing[task.id] == action.id else { return }
            withAnimation(AppMotion.layout(reduceMotion)) { finishing[task.id] = nil }
        }
    }

    private func beginContextCapture() {
        presentCapture(schedule: contextCaptureSchedule, bookmarked: destination == .projects)
    }

    @ViewBuilder
    private func todaySections(_ overview: TodayTasks<ListItem>, on today: Day) -> some View {
        if !overview.scheduled.isEmpty {
            taskRows(overview.scheduled, on: today, showSchedule: false)
                .transition(.opacity)
        }
        if !overview.earlier.isEmpty {
            DisclosureGroup(isExpanded: $earlierExpanded) {
                taskRows(overview.earlier, on: today, showSchedule: true)
            } label: {
                sectionHeader("此前未完成", count: overview.earlier.count)
            }
            .transition(.opacity)
            .accessibilityIdentifier("earlierTasks")
        }
    }

    @ViewBuilder
    private var unreadableNotice: some View {
        if model.loaded && model.unreadableTasks > 0 {
            Label("有 \(model.unreadableTasks) 条任务暂时无法读取，已从列表中略过；原记录仍保留在任务库中。",
                  systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.vertical, 8)
                .background(Color.orange.opacity(colorScheme == .dark ? 0.16 : 0.08))
                .accessibilityIdentifier("unreadableTasks")
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 7) {
            Text(title).font(typeface.navigation(size: 13, weight: .semibold))
            Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func planningActions(for task: TaskSnapshot, today: Day) -> some View {
        Button("安排到今天") {
            model.perform { try $0.scheduleTask(id: task.id, schedule: .singleDay(today)) }
        }
        if let monday = today.weekStart, task.schedule != .week(start: monday) {
            Button("放入本周待安排") { model.perform { try $0.scheduleTask(id: task.id, schedule: .week(start: monday)) } }
        }
        if task.schedule != .none {
            Button("设为未安排") { model.perform { try $0.scheduleTask(id: task.id, schedule: .none) } }
        }
    }

    @ViewBuilder
    private var plannerContent: some View {
        ZStack {
            switch section {
            case .week:
                PagedContent(key: (calendarDay.weekStart ?? calendarDay).rawValue) {
                    WeekView(model: model, drag: weekDrag, selectedDay: $calendarDay, create: { beginCapture(day: $0) },
                             inspectDay: { _ in calendarDrawer = .day }, openTask: { selectTask($0) })
                }
                .transition(.opacity)
            case .month:
                PagedContent(key: String(calendarDay.rawValue.prefix(7))) {
                    MonthView(model: model, selectedDay: $calendarDay, create: { beginCapture(day: $0) },
                              inspectDay: { _ in calendarDrawer = .day }, openTask: { selectTask($0) })
                }
                .transition(.opacity)
            }
        }
        .animation(AppMotion.state(reduceMotion), value: section)
    }

    private func beginCapture(day: Day? = nil) {
        presentCapture(schedule: day.map { .allDay(start: $0, endExclusive: $0.addingIfPossible(days: 1) ?? $0) } ?? .none)
    }

    private func presentCapture(schedule: TaskSchedule, bookmarked: Bool = false) {
        guard selectTask(nil) else { return }
        endMacSearch()
        TaskWritingEditor.finishEditing()
        quickEntryFocused = false
        captureSession.quickWindowOpen = false
        captureSession.begin(schedule: schedule, bookmarked: bookmarked)
        dismissWindow(id: "capture")
        captureSession.mainWindowID = mainWindowID
    }

    private func openURL(_ url: URL) {
        guard let destination = AppDestination(url: url) else { return }
        switch destination {
        case .today:
            earlierExpanded = true
            navigate(.today)
        case .todo:
            navigate(.todo)
        case .task(let id):
            guard navigate(.todo) else { return }
            model.openTask(id: id)
        case .calendar(let day, let view):
            openCalendar(day: day, view: view)
        case .weekList(let monday, let list):
            openCalendar(day: monday, view: .week)
            calendarDrawer = .week(list)
        case .capture(let schedule):
            presentCapture(schedule: schedule)
        }
    }

    private func openCalendar(day: Day, view: CalendarPresentation) {
        calendarDay = day
        section = view == .month ? .month : .week
        navigate(.calendar)
        calendarDrawer = view == .week ? nil : .day
    }
}

private struct QuickEntryBar: View {
    @ObservedObject var captureSession: CaptureDraft
    let isProjects: Bool
    let contextCaptureSchedule: TaskSchedule
    var focused: FocusState<Bool>.Binding
    let submitCount: Int
    let save: () -> Void
    let expand: () -> Void
    let onFocus: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barHovered = false
    @State private var expandHovered = false
    @State private var dateHovered = false
    @State private var choosingEntryDate = false
    @State private var submitPulse = false
    @State private var pulseTask: Task<Void, Never>?

    private var hasCaptureDraft: Bool { captureSession.content.hasText }
    private var hasTitle: Bool { captureSession.content.hasTitle }
    private var isFocused: Bool { focused.wrappedValue }
    private var isDark: Bool { colorScheme == .dark }

    private var showPlanHint: Bool {
        hasCaptureDraft && captureSession.plan.schedule != contextCaptureSchedule
    }

    private var errorText: String? {
        captureSession.plan.error ?? captureSession.errorMessage
    }

    var body: some View {
        let accent = theme.accentText(colorScheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let state = AppMotion.state(reduceMotion)
        let hover = AppMotion.hover(reduceMotion)

        VStack(alignment: .leading, spacing: 8) {
            if showPlanHint {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    Text(captureSession.plan.schedule == .none ? "添加为未安排" : "添加到" + AppStyle.scheduleLabel(captureSession.plan.schedule))
                        .foregroundStyle(.secondary)
                    if captureSession.dateFromTitle {
                        Button("不按标题安排") { captureSession.ignoreTitleDate() }
                            .buttonStyle(.borderless)
                            .help("标题保持原样，按当前页面的默认安排添加")
                            .accessibilityIdentifier("ignoreTitleDate")
                    }
                }
                .font(.callout)
                .padding(.horizontal, 13)
                .padding(.vertical, 5.5)
                .background(theme.surface(colorScheme).opacity(isDark ? 0.94 : 0.96), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(isDark ? 0.22 : 0.05), radius: 6, y: 1.5)
                .transition(AppMotion.slide(from: .bottom, reduceMotion))
                .accessibilityIdentifier("quickEntryPlan")
            }

            if let error = errorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(theme.surface(colorScheme).opacity(0.96), in: Capsule())
                    .padding(.leading, 6)
                    .transition(.opacity)
            }

            HStack(spacing: 12) {
                let submitsAsProject = hasCaptureDraft ? captureSession.bookmarked : isProjects
                Button {
                    if hasTitle { save() } else { focused.wrappedValue = true }
                } label: {
                    Image(systemName: hasTitle ? "plus.circle.fill" : "plus")
                        .font(.system(size: hasTitle ? 21 : 19, weight: .medium))
                        .foregroundStyle(isFocused || hasTitle || barHovered ? accent : accent.opacity(0.84))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(submitsAsProject ? "添加项目" : "添加任务")
                .help(hasTitle ? (submitsAsProject ? "添加项目 (↩)" : "添加任务 (↩)") : (isProjects ? "输入项目标题" : "输入任务标题"))

                TextField(isProjects ? "添加项目" : "添加任务", text: Binding(get: { captureSession.content.title }, set: { title in
                    // Refresh an empty draft's implicit date before its first character,
                    // including when the field has kept focus across midnight.
                    captureSession.quickWindowOpen = false
                    captureSession.begin(schedule: contextCaptureSchedule, bookmarked: isProjects)
                    let paste = TaskWritingText.titlePaste(title)
                    if let notes = paste.notes {
                        var content = captureSession.content
                        _ = content.applyTitlePaste(title: paste.title, notes: notes)
                        captureSession.content = content
                    } else {
                        captureSession.content.title = title
                    }
                }))
                .textFieldStyle(.plain)
                .font(typeface.title(size: 16))
                .offset(y: typeface.singleLineOpticalOffset(size: 16))
                .focused(focused)
                .accessibilityIdentifier("quickTaskTitle")
                .onSubmit(save)

                if hasCaptureDraft {
                    HStack(spacing: 3) {
                        TaskBookmarkButton(bookmarked: $captureSession.bookmarked)
                        Button { choosingEntryDate = true } label: {
                            Image(systemName: "calendar")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(captureSession.plan.schedule == .none && !dateHovered && !choosingEntryDate ? Color.secondary : accent)
                                .frame(width: 30, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(accent.opacity(dateHovered || choosingEntryDate ? 0.10 : 0))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { dateHovered = $0 }
                        .help(AppStyle.scheduleLabel(captureSession.plan.schedule))
                        .accessibilityLabel("调整日期")
                        .accessibilityValue(AppStyle.scheduleLabel(captureSession.plan.schedule))
                        .accessibilityIdentifier("quickEntryDate")
                        .popover(isPresented: $choosingEntryDate) {
                            TaskDatePopover(schedule: captureSession.plan.schedule, apply: { schedule in
                                captureSession.plan = ScheduleForm(schedule: schedule)
                                return true
                            }, close: { choosingEntryDate = false })
                        }
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88, anchor: .trailing)))
                }

                Button(action: expand) {
                    HStack(spacing: 6) {
                        if !captureSession.content.body.isEmpty {
                            Label("有备注", systemImage: "note.text")
                                .font(.callout)
                                .foregroundStyle(accent)
                        }
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(expandHovered ? Color.primary : Color.secondary)
                    }
                    .padding(.horizontal, captureSession.content.body.isEmpty ? 0 : 7)
                    .frame(minWidth: 32, minHeight: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(expandHovered ? 0.065 : 0))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { expandHovered = $0 }
                .help("展开编辑 (⌘N)")
                .accessibilityLabel(captureSession.content.body.isEmpty ? "展开编辑任务和备注" : "草稿有备注，展开编辑")
            }
            .padding(.leading, 15)
            .padding(.trailing, 12)
            .frame(minHeight: 54)
            .background(theme.surface(colorScheme), in: shape)
            .overlay {
                ZStack {
                    shape.stroke(
                        accent.opacity(submitPulse ? (isDark ? 0.24 : 0.16) : (isFocused ? (isDark ? 0.16 : 0.10) : 0)),
                        lineWidth: isFocused ? 3 : 0
                    )
                    shape.strokeBorder(borderColor(accent: accent), lineWidth: borderWidth)
                }
                .allowsHitTesting(false)
            }
            .shadow(
                color: .black.opacity(isDark ? (isFocused ? 0.28 : 0.22) : (isFocused ? 0.065 : 0.042)),
                radius: isFocused ? 10 : 6,
                y: isFocused ? 3 : 2
            )
            .onHover { barHovered = $0 }
            .animation(state, value: isFocused)
            .animation(hover, value: barHovered)
            .animation(hover, value: expandHovered)
            .animation(hover, value: dateHovered)
            .animation(state, value: submitPulse)
            .animation(state, value: hasCaptureDraft)
            .animation(state, value: hasTitle)
        }
        .animation(state, value: showPlanHint)
        .animation(state, value: errorText != nil)
        .frame(maxWidth: 880)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(
                stops: [
                    .init(color: theme.canvas(colorScheme).opacity(0), location: 0),
                    .init(color: theme.canvas(colorScheme).opacity(0.58), location: 0.34),
                    .init(color: theme.canvas(colorScheme).opacity(0.84), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .onChange(of: isFocused) { _, nowFocused in
            if nowFocused { onFocus() }
        }
        .onChange(of: submitCount) { _, _ in
            pulseTask?.cancel()
            submitPulse = true
            pulseTask = Task {
                try? await Task.sleep(for: .milliseconds(170))
                guard !Task.isCancelled else { return }
                submitPulse = false
            }
        }
        .onDisappear { pulseTask?.cancel() }
    }

    private func borderColor(accent: Color) -> Color {
        if submitPulse { return accent.opacity(0.95) }
        if isFocused { return accent.opacity(isDark ? 0.74 : 0.64) }
        if barHovered { return accent.opacity(isDark ? 0.28 : 0.24) }
        return isDark ? Color.white.opacity(0.11) : Color.primary.opacity(0.095)
    }

    private var borderWidth: CGFloat {
        if submitPulse { return 1.5 }
        if isFocused { return 1.35 }
        if barHovered { return 0.9 }
        return 0.75
    }
}
