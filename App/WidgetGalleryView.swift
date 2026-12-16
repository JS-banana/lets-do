import SwiftUI
import WidgetKit

struct WidgetGalleryView: View {
    @ObservedObject var model: AppModel
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @State private var mode = CalendarWidgetMode.today
    @State private var family = WidgetFamily.systemMedium

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("小组件预览").font(.title2.weight(.semibold))
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 10) {
                Text("内容").fixedSize()
                Picker("内容", selection: $mode) {
                    Text("今天").tag(CalendarWidgetMode.today)
                    Text("本周计划").tag(CalendarWidgetMode.week)
                    Text("月历总览").tag(CalendarWidgetMode.month)
                }.labelsHidden().pickerStyle(.segmented).tint(theme.accent).fixedSize()
                Spacer(minLength: 16)
                Text("尺寸").fixedSize()
                Picker("尺寸", selection: $family) {
                    if mode == .today { Text("小号").tag(WidgetFamily.systemSmall) }
                    if mode != .month { Text("中号").tag(WidgetFamily.systemMedium) }
                    if mode != .today {
                        Text("大号").tag(WidgetFamily.systemLarge)
                        Text("宽版").tag(WidgetFamily.systemExtraLarge)
                    }
                }.labelsHidden().pickerStyle(.segmented).tint(theme.accent).fixedSize()
            }
            WidgetCalendarView(date: Date(), tasks: model.active.map(CalendarTask.init(widgetTask:)), mode: mode, family: family,
               message: model.unreadableTasks > 0 ? "\(model.unreadableTasks) 条任务暂不可读" : "",
               unavailable: !model.loaded, isPreview: true)
            .frame(width: family == .systemSmall ? 164 : family == .systemExtraLarge ? 704 : 344,
                   height: family == .systemMedium || family == .systemSmall ? 164 : 344)
            .background(AppStyle.surface(colorScheme), in: RoundedRectangle(cornerRadius: 20))
            .environment(\.openURL, OpenURLAction { url in open(url); return .handled })
            .frame(maxWidth: .infinity)
            Text("这里仅预览布局，点圆圈不会完成任务。点任务标题可打开详情。").font(.callout).foregroundStyle(.secondary)
        }
        .padding(24).frame(width: 768)
        .background(theme.canvas(colorScheme))
        .tint(theme.accentText(colorScheme))
        .onChange(of: mode) { _, value in
            switch value {
            case .today: if family != .systemSmall { family = .systemMedium }
            case .week: if family == .systemSmall { family = .systemMedium }
            case .month: if family != .systemExtraLarge { family = .systemLarge }
            }
        }
    }
}
