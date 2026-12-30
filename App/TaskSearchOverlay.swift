import SwiftUI

struct TaskSearchOverlay: View {
    let session: TaskSearchSession
    @ObservedObject var model: AppModel
    let cancel: () -> Void
    let open: (UUID) -> Void
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var control: Control?
    @State private var entered = false
    // Start at the cap so a returning, scrollable list has its final viewport on first layout.
    @State private var contentHeight: CGFloat = 436

    private var secondary: Color {
        .primary.opacity(contrast == .increased ? 1 : scheme == .dark ? 0.70 : 0.77)
    }

    private var emptyQuery: Bool { session.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var offerAll: Bool { !emptyQuery && session.scope == .projects && session.hits.isEmpty && !session.isSearching }

    private enum Control: Hashable { case clear, scope, expand, result(UUID) }

    var body: some View {
        GeometryReader { space in
            let top = max(space.safeAreaInsets.top + 12, min(104, max(72, space.size.height * 0.13)))
            ZStack(alignment: .top) {
                Color.black.opacity(scheme == .dark ? 0.16 : 0.06)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    input
                    Divider()
                    let warning: CGFloat = model.unreadableTasks > 0 ? 30 : 0
                    results(maxHeight: min(436, space.size.height - top - 124) - warning)
                    if model.unreadableTasks > 0 {
                        Label("有 \(model.unreadableTasks) 项任务暂时无法读取，未列入结果。", systemImage: "exclamationmark.triangle")
                            .font(.callout).frame(height: warning)
                    }
                    Divider()
                    footer
                }
                .frame(width: min(620, space.size.width - 40))
                .background(TaskSearchPanelEvents(session: session, cancel: cancel, tab: tab, inputActive: control == nil))
                .background(theme.surface(scheme))
                .clipShape(.rect(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.16), radius: 18, y: 6)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("taskSearch")
                .offset(y: AppMotion.searchOffset(entered: entered, reduceMotion: reduceMotion))
                .padding(.top, top)
                .onAppear {
                    withAnimation(AppMotion.layout(reduceMotion), completionCriteria: .logicallyComplete) {
                        entered = true
                    } completion: {
                        if session.isPresented && control == nil { session.focus.input() }
                    }
                }
            }
        }
    }

    private var input: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 20))
                .foregroundStyle(theme.accentText(scheme)).accessibilityHidden(true)
                .padding(.trailing, 5)
            TaskSearchField(session: session, change: { session.update(query: $0, in: model) }) {
                if let id = session.selection { open(id) }
            }
            .frame(maxWidth: .infinity)
            Button(action: clear) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16)).foregroundStyle(.secondary)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(interactions: [.edit, .activate])
            .focused($control, equals: .clear)
            .onKeyPress(keys: [.space, .return]) { _ in clear(); return .handled }
            .disabled(session.query.isEmpty)
            .opacity(session.query.isEmpty ? 0 : 1)
            .accessibilityHidden(session.query.isEmpty)
            .help("清除搜索").accessibilityLabel("清除搜索").accessibilityIdentifier("clearSearch")
            Button(action: showScopeMenu) {
                HStack(spacing: 5) {
                    Text(session.scope.rawValue)
                    Image(systemName: "chevron.down").font(.caption2.weight(.medium)).accessibilityHidden(true)
                }
                .font(.system(size: 13))
                .foregroundStyle(session.scope == .all ? secondary : theme.accentText(scheme))
                .frame(minWidth: 80, minHeight: 30)
                .background(theme.accent.opacity(session.scope == .all ? 0 : 0.10), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityElement(children: .combine)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(SearchButtonRegion { session.focus.scopeButton = $0 })
            .fixedSize()
            .focusable(interactions: [.edit, .activate])
            .focused($control, equals: .scope)
            .onKeyPress(keys: [.space, .return, .downArrow]) { _ in showScopeMenu(); return .handled }
            .accessibilityHint("打开范围菜单")
            .accessibilityLabel("搜索范围").accessibilityValue(session.scope.rawValue)
            .accessibilityIdentifier("searchScope")
        }
        .padding(.horizontal, 20)
        .frame(height: 62)
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { session.focus.input() } }
    }

    private func showScopeMenu() {
        if let scope = session.focus.pickScope(session.scope) {
            session.update(scope: scope, in: model)
        } else {
            session.focus.input()
        }
    }

    private func clear() {
        session.update(query: "", in: model)
        session.focus.input()
    }

    private func tab(backwards: Bool) {
        var stops: [Control?] = [nil]
        if !session.query.isEmpty { stops.append(.clear) }
        stops.append(.scope)
        if let id = session.selection { stops.append(.result(id)) }
        else if offerAll { stops.append(.expand) }
        let current = stops.firstIndex(of: control) ?? 0
        let next = stops[(current + (backwards ? -1 : 1) + stops.count) % stops.count]
        control = next
        if next == nil {
            // SwiftUI resigns the focused button at the end of this event.
            DispatchQueue.main.async { session.focus.input() }
        }
    }

    private var guidance: String {
        switch (session.scope, emptyQuery) {
        case (.trash, true): "输入关键词查找已删除的任务。"
        case (.projects, true): "输入标题或正文中的几个字，也能找到已完成的项目。"
        case (.all, true): "输入标题或正文中的几个字，也能找到已完成的任务。"
        case (.trash, false): "当前仅搜索回收站，试试更短的关键词。"
        case (.projects, false): "当前仅搜索标有旗帜的项目。"
        case (.all, false): "试试更短的关键词，或换一句正文里的话。"
        }
    }

    private func results(maxHeight: CGFloat) -> some View {
        Group {
            if session.hits.isEmpty {
                EmptyState(symbol: "magnifyingglass", motion: .swing,
                           title: emptyQuery ? "想找哪件事？" : "没有找到匹配的任务",
                           message: guidance, compact: true) {
                    if offerAll {
                        Button { session.update(scope: .all, in: model) } label: {
                            Text("在全部任务中搜索")
                                .foregroundStyle(theme.accentText(scheme))
                                .frame(minHeight: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusable(interactions: [.edit, .activate])
                        .focused($control, equals: .expand)
                        .onKeyPress(keys: [.space, .return]) { _ in
                            session.update(scope: .all, in: model)
                            return .handled
                        }
                        .accessibilityIdentifier("expandSearchScope")
                    }
                }
                .frame(height: offerAll ? 198 : 176)
            } else {
                ScrollViewReader { reader in
                    WorkspaceScrollView {
                        if fitsShortList {
                            VStack(alignment: .leading, spacing: 0) { rows }
                                .padding(.horizontal, 10)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) { rows }
                                .padding(.horizontal, 10)
                        }
                    }
                    .task(id: session.selection) {
                        guard let id = session.selection else { return }
                        let anchor = session.anchor.map { UnitPoint(x: 0, y: $0) }
                        reader.scrollTo(id, anchor: anchor)
                        // A return or rapid key repeat may target an unmounted lazy row.
                        // Retry only while that specific target is still outside the viewport.
                        guard anchor != nil || session.hits.first?.id != id else { return }
                        for _ in 0..<8 {
                            guard (try? await Task.sleep(for: .milliseconds(16))) != nil,
                                  session.isPresented, session.selection == id,
                                  !session.isVisible(id) else { break }
                            reader.scrollTo(id, anchor: anchor)
                        }
                    }
                    .frame(height: fitsShortList ? min(maxHeight, contentHeight) : maxHeight)
                }
            }
        }
        .opacity(session.isSearching ? 0 : 1)
        .accessibilityHidden(session.isSearching)
        .allowsHitTesting(!session.isSearching)
    }

    // Nine minimum-height rows plus the heading always exceed the card's height cap.
    // Measuring the entire lazy stack defeats virtualization for broad matches.
    private var fitsShortList: Bool { session.hits.count < 9 }

    private var rows: some View {
        ForEach(session.hits) { hit in
            VStack(alignment: .leading, spacing: 0) {
                if hit.id == session.hits.first?.id || hit.id == session.firstCompleted {
                    Text(hit.group.rawValue)
                        .font(typeface.navigation(size: 12, weight: .semibold))
                        .foregroundStyle(secondary)
                        .padding(.leading, 12)
                        .frame(height: hit.id == session.hits.first?.id ? 27 : 34)
                        .accessibilityAddTraits(.isHeader)
                }
                TaskSearchRow(hit: hit, selected: session.selection == hit.id) { open(hit.id) }
                    .focusable(interactions: [.edit, .activate])
                    .focused($control, equals: .result(hit.id))
                    .onKeyPress(keys: [.space, .return]) { _ in open(hit.id); return .handled }
            }
            .padding(.top, hit.id == session.hits.first?.id ? 10 : 0)
            .padding(.bottom, hit.id == session.hits.last?.id ? 10 : 0)
            .onGeometryChange(for: CGFloat?.self) { row in
                guard let viewport = row.bounds(of: .scrollView),
                      viewport.intersects(CGRect(origin: .zero, size: row.size)) else { return nil }
                return -viewport.minY / max(1, viewport.height - row.size.height)
            } action: { session.record(hit.id, at: $0) }
            .onDisappear { session.record(hit.id, at: nil) }
        }
    }

    private var footer: some View {
        let count = session.isSearching ? "正在搜索…" : "\(session.hits.count) 项"
        let range = session.scope == .trash ? "仅回收站" : "不含回收站"
        return HStack(spacing: 14) {
            Text("\(count) · \(range)")
                .monospacedDigit()
                .accessibilityIdentifier("searchResultCount")
            Spacer(minLength: 8)
            if !session.hits.isEmpty && !session.isSearching {
                hint(["↑", "↓"], "选择")
                hint(["↩"], "打开")
            }
            hint(["Esc"], "关闭")
        }
        .foregroundStyle(secondary)
        .font(.system(size: 12))
        .padding(.horizontal, 21)
        .frame(height: 40)
    }

    private func hint(_ keys: [String], _ action: String) -> some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { key in
                Text(key).font(.system(size: 11))
                    .padding(.horizontal, 4)
                    .frame(minWidth: 18, minHeight: 17)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 4))
            }
            Text(action)
        }
        .accessibilityElement(children: .combine)
    }
}
