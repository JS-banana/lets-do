import AppKit
import SwiftUI

/// Native focus belongs to the originating window. Field editors are shared by NSTextFields,
/// so remember the owning control, not the transient editor that will soon show the query.
@MainActor
final class TaskSearchFocus: NSObject {
    weak var trigger: NSView?
    weak var field: NSTextField?
    weak var scopeButton: NSView?
    private var picked: TaskSearch.Scope?
    private(set) var restoring = false
    var wasInlineEntry: Bool { previous is NSTextField }
    private weak var previous: NSView?
    private var range: NSRange?

    // Use one native menu for pointer and keyboard activation, including when system
    // keyboard navigation is off. Menu tracking consumes its own Escape and arrows.
    func pickScope(_ current: TaskSearch.Scope) -> TaskSearch.Scope? {
        guard let scopeButton else { return nil }
        let menu = NSMenu()
        for scope in TaskSearch.Scope.allCases {
            let item = menu.addItem(withTitle: scope.rawValue, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.state = current == scope ? .on : .off
        }
        picked = nil
        let bottom = scopeButton.isFlipped ? scopeButton.bounds.maxY + 4 : scopeButton.bounds.minY - 4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bottom), in: scopeButton)
        return picked
    }

    @objc private func pick(_ item: NSMenuItem) {
        picked = TaskSearch.Scope(rawValue: item.title)
    }

    func isTrigger(_ event: NSEvent) -> Bool {
        guard let trigger, trigger.window === event.window else { return false }
        return trigger.bounds.insetBy(dx: -8, dy: -2).contains(trigger.convert(event.locationInWindow, from: nil))
    }

    func remember() {
        let view = (trigger?.window ?? NSApp.keyWindow)?.firstResponder as? NSView
        let text = view as? NSTextView
        previous = text?.isFieldEditor == true ? text?.delegate as? NSView : view
        range = text?.selectedRange()
    }

    func input(selectAll: Bool = false) {
        guard let field, let window = field.window else { return }
        if field.currentEditor() == nil { window.makeFirstResponder(field) }
        if selectAll { field.currentEditor()?.selectAll(nil) }
    }

    func finish(restore: Bool) {
        let window = field?.window
        if field?.currentEditor() != nil { window?.makeFirstResponder(nil) }
        field = nil
        defer { previous = nil; range = nil }
        guard restore, let window, let previous, previous.window === window else { return }
        restoring = true
        DispatchQueue.main.async { [weak self] in self?.restoring = false }
        guard window.makeFirstResponder(previous),
              let text = window.firstResponder as? NSTextView, let range,
              NSMaxRange(range) <= (text.string as NSString).length else { return }
        text.setSelectedRange(range)
    }
}

struct SearchButtonRegion: NSViewRepresentable {
    let attach: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        attach(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Let the window's field editor handle marked text and native editing commands first.
struct TaskSearchField: NSViewRepresentable {
    let session: TaskSearchSession
    let change: (String) -> Void
    let open: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Input()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: 20)
        field.placeholderString = "搜索标题和正文"
        field.setAccessibilityLabel("搜索标题和正文")
        field.setAccessibilityIdentifier("macSearchField")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.onAttach = { [weak session] in session?.focus.input() }
        session.focus.field = field
        return field
    }

    final class Input: NSTextField {
        var onAttach: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.onAttach?() }
        }
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if session.isPresented && session.focus.field == nil {
            session.focus.field = field
            DispatchQueue.main.async { [weak session] in session?.focus.input() }
        }
        let query = session.query
        guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        if field.stringValue != query { field.stringValue = query }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TaskSearchField

        init(_ parent: TaskSearchField) { self.parent = parent }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self, let field, parent.session.isPresented, field === parent.session.focus.field,
                      let window = field.window, window.firstResponder === window,
                      window.attachedSheet == nil else { return }
                parent.session.focus.input()
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            parent.change(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveUp(_:)): parent.session.move(by: -1)
            case #selector(NSResponder.moveDown(_:)): parent.session.move(by: 1)
            case #selector(NSResponder.insertNewline(_:)): parent.open()
            default: return false
            }
            return true
        }
    }
}

/// A content overlay cannot intercept the title bar. Consume the first outside mouseDown
/// here, in the same window only, before any sidebar, toolbar or editor action can run.
struct TaskSearchPanelEvents: NSViewRepresentable {
    let session: TaskSearchSession
    let cancel: () -> Void
    let tab: (Bool) -> Void
    let inputActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        ) { [weak view, weak coordinator] event in
            guard let view, let window = view.window, event.window === window, let parent = coordinator?.parent,
                  parent.session.isPresented, window.attachedSheet == nil else { return event }
            if event.type == .keyDown {
                guard (window.firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return event }
                // Don't let the editor or capture button underneath save the draft.
                if event.modifierFlags.contains(.command), [1, 36, 76].contains(event.keyCode) { return nil }
                switch event.keyCode {
                case 53: parent.cancel()
                case 48 where event.modifierFlags.intersection([.control, .command, .option]).isEmpty:
                    parent.tab(event.modifierFlags.contains(.shift))
                default:
                    // An accessibility press may restore the window responder after the
                    // button action. Never let the next keystroke reach a covered editor.
                    if parent.inputActive { parent.session.focus.input() }
                    return event
                }
                return nil
            }
            guard !view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return event }
            if event.type == .scrollWheel { return nil }
            for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                if let button = window.standardWindowButton(type),
                   button.bounds.contains(button.convert(event.locationInWindow, from: nil)) { return event }
            }
            parent.cancel()
            return nil
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { context.coordinator.parent = self }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
    }

    final class Coordinator {
        var parent: TaskSearchPanelEvents
        var monitor: Any?
        init(_ parent: TaskSearchPanelEvents) { self.parent = parent }
    }
}
