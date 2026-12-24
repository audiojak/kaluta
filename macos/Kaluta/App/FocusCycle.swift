import AppKit
import SwiftUI

/// The main window's keyboard loop (spec §14.3): Tab moves the keyboard
/// sidebar → list → reader (when a message is shown) → search → sidebar;
/// ⌥Tab, and ⇧Tab as on any Mac, go the other way. Each column registers
/// the AppKit view its keys land in, so the loop can tell where the
/// keyboard is; a column takes the keyboard only when the loop asks.
@MainActor
@Observable
final class FocusCycle {
    enum Region: CaseIterable, Equatable {
        case sidebar, list, reader, search
    }

    @ObservationIgnored weak var sidebarView: NSView?
    @ObservationIgnored weak var listView: NSView?
    /// The reader's web view: it scrolls itself once it has the keyboard.
    @ObservationIgnored weak var readerView: NSView?
    @ObservationIgnored private var monitor: Any?
    /// One window: what had the keyboard when a conversation opened from
    /// a page that is not a mailbox (Tasks), to give it back on Esc.
    @ObservationIgnored private weak var cameFrom: NSResponder?

    /// The keyboard goes to the reader; where it was is remembered.
    func enterReader(model: AppModel) {
        if let window = readerView?.window ?? listView?.window ?? sidebarView?.window,
           region(of: window.firstResponder) != .reader {
            cameFrom = window.firstResponder
        }
        move(to: .reader, model: model)
    }

    /// Back where the keyboard was before `enterReader`, if that view is
    /// still in the window.
    func leaveReader() {
        defer { cameFrom = nil }
        guard let view = cameFrom as? NSView, let window = view.window else { return }
        window.makeFirstResponder(view)
    }

    func register(_ view: NSView, as region: Region) {
        switch region {
        case .sidebar: sidebarView = view
        case .list: listView = view
        case .reader: readerView = view
        case .search: break
        }
    }

    /// The next stop, or the one before. The reader is skipped when no
    /// message is shown.
    static func next(from region: Region, backwards: Bool, readerShown: Bool) -> Region {
        let stops: [Region] = readerShown ? [.sidebar, .list, .reader, .search] : [.sidebar, .list, .search]
        let at = stops.firstIndex(of: region) ?? (backwards ? 0 : stops.count - 1)
        let count = stops.count
        return stops[((at + (backwards ? -1 : 1)) % count + count) % count]
    }

    /// Where the keyboard is, if in one of the loop's stops.
    func region(of responder: NSResponder?) -> Region? {
        guard let responder else { return nil }
        if let field = responder as? NSTextView, field.delegate is NSSearchField { return .search }
        if responder is NSSearchField { return .search }
        guard let view = responder as? NSView else { return nil }
        if let sidebarView, view === sidebarView || view.isDescendant(of: sidebarView) { return .sidebar }
        if let listView, view === listView || view.isDescendant(of: listView) { return .list }
        if let readerView, view === readerView || view.isDescendant(of: readerView) { return .reader }
        return nil
    }

    /// Whether `event` is the loop's Tab: Tab with no ⌘ or ⌃, in a window
    /// of ours, with the keyboard in one of the stops and no sheet up.
    func takes(_ event: NSEvent) -> Region? {
        guard event.keyCode == 48, event.modifierFlags.intersection([.command, .control]).isEmpty,
              let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window) else { return nil }
        return region(of: window.firstResponder)
    }

    /// Whether a key pressed in the search field goes to the results: ↓,
    /// Return or Enter with nothing held (design review 2026-12, J04-1:
    /// from the field no obvious key reached what was found).
    static func leavesSearch(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        [125, 36, 76].contains(keyCode) && modifiers.intersection([.command, .control, .option, .shift]).isEmpty
    }

    /// `event` is such a key, with the keyboard in the search field of a
    /// window of ours and no sheet up.
    private func leavesSearch(_ event: NSEvent) -> Bool {
        guard Self.leavesSearch(keyCode: event.keyCode, modifiers: event.modifierFlags),
              let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window) else { return false }
        return region(of: window.firstResponder) == .search
    }

    func start(model: AppModel) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak model] event in
            nonisolated(unsafe) let pressed = event
            let taken = MainActor.assumeIsolated {
                if let self, let model, self.textSizeKey(pressed, model: model) { return true }
                // One window: an open conversation's keys (Esc, J, K, E …).
                if let self, let model, self.conversationKey(pressed, model: model) { return true }
                // G, C and / from the sidebar, where a click leaves the keyboard.
                if let self, let model, self.pageKeyFromSidebar(pressed, model: model) { return true }
                if let self, let model, self.inboxKeyFromToday(pressed, model: model) { return true }
                // While tags are offered under the field, the keys are theirs.
                if let self, let model, self.leavesSearch(pressed),
                   TagCompletion.groups(for: model.searchText, tags: model.contacts.tags).isEmpty {
                    self.move(to: .list, model: model)
                    return true
                }
                guard let self, let model, let from = self.takes(pressed) else { return false }
                let backwards = !pressed.modifierFlags.intersection([.option, .shift]).isEmpty
                self.move(to: Self.next(from: from, backwards: backwards, readerShown: model.readerShown), model: model)
                return true
            }
            return taken ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func move(to region: Region, model: AppModel) {
        switch region {
        case .sidebar:
            if let sidebarView { sidebarView.window?.makeFirstResponder(sidebarView) }
        case .list: model.focusThreadList()
        case .reader:
            if let readerView { readerView.window?.makeFirstResponder(readerView) }
        case .search: model.focusSearch()
        }
    }
}

/// Registers the nearest table or scroll view a SwiftUI view is drawn in
/// as one of the loop's stops.
struct FocusRegionProbe: NSViewRepresentable {
    let cycle: FocusCycle
    let region: FocusCycle.Region

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.cycle = cycle
        view.region = region
        return view
    }

    func updateNSView(_ view: ProbeView, context: Context) {
        view.cycle = cycle
        view.region = region
        view.find()
    }

    final class ProbeView: NSView {
        weak var cycle: FocusCycle?
        var region: FocusCycle.Region = .list

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            find()
        }

        func find() {
            var view = superview
            while let current = view, !(current is NSTableView || current is NSScrollView) { view = current.superview }
            if let found = view { MainActor.assumeIsolated { cycle?.register(found, as: region) } }
        }
    }
}

/// While ⌘ is held on its own, the sidebar shows each place's shortcut
/// where its count was (⌘0 Today, ⌘1 Inbox …). After a short hold, so a
/// quick ⌘C does not flash them; gone at the next key or when ⌘ lifts.
@MainActor
@Observable
final class ShortcutHints {
    private(set) var shown = false
    /// How long ⌘ is held before the shortcuts show.
    static let hold: Duration = .milliseconds(350)
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var monitors: [Any] = []
    @ObservationIgnored private var resigned: NSObjectProtocol?

    /// True when ⌘ is the only modifier down.
    static func commandAlone(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .shift, .option, .control]) == .command
    }

    func flagsChanged(_ flags: NSEvent.ModifierFlags, after hold: Duration = ShortcutHints.hold) {
        pending?.cancel()
        guard Self.commandAlone(flags) else { shown = false; return }
        guard !shown else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: hold)
            if !Task.isCancelled { self?.shown = true }
        }
    }

    /// A key went down, or the app lost the keyboard: the hold is over.
    func hide() {
        pending?.cancel()
        shown = false
    }

    /// For pictures: as if ⌘ had been held.
    func showNow() { shown = true }

    func start() {
        stop()
        if let flags = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            let now = event.modifierFlags
            MainActor.assumeIsolated { self?.flagsChanged(now) }
            return event
        }) { monitors.append(flags) }
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.hide() }
            return event
        }) { monitors.append(keys) }
        resigned = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let resigned { NotificationCenter.default.removeObserver(resigned) }
        resigned = nil
        hide()
    }
}
