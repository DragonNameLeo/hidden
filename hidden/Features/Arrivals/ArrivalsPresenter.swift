//
//  ArrivalsPresenter.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

#if HIDDENBAR_NATIVE_VISIBILITY
import AppKit

// The mark on the arrow: a dot when an app is waiting for an answer (Ask Me), a
// red count when Hide It hid new icons the user has not seen yet. The count wins.
final class ArrivalsArrowDot: NSView {
    static let diameter: CGFloat = 7
    static let badgeHeight: CGFloat = 12
    static let badgeFont = NSFont.systemFont(ofSize: 9, weight: .bold)

    // 0 draws the dot.
    private(set) var count = 0

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard count > 0 else {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(ovalIn: bounds).fill()
            return
        }
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let text = NSAttributedString(string: NewHiddenIconsState.badgeText(count: count),
                                      attributes: [.font: Self.badgeFont, .foregroundColor: NSColor.white])
        let size = text.size()
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }

    static func badgeWidth(count: Int) -> CGFloat {
        let text = NSAttributedString(string: NewHiddenIconsState.badgeText(count: count), attributes: [.font: badgeFont])
        return max(badgeHeight, ceil(text.size().width) + 6)
    }

    // Puts the mark top-right on `button`, or takes it away. `count` above 0
    // draws the red count, else the dot.
    static func sync(on button: NSStatusBarButton?, visible: Bool, count: Int = 0) {
        guard let button else { return }
        let existing = button.subviews.compactMap { $0 as? ArrivalsArrowDot }.first
        guard visible || count > 0 else {
            existing?.removeFromSuperview()
            button.toolTip = nil
            return
        }
        let size = count > 0 ? NSSize(width: badgeWidth(count: count), height: badgeHeight)
                             : NSSize(width: diameter, height: diameter)
        let frame = NSRect(x: button.bounds.maxX - size.width - (count > 0 ? 0 : 1), y: count > 0 ? 1 : 2,
                           width: size.width, height: size.height)
        let mark = existing ?? {
            let mark = ArrivalsArrowDot(frame: frame)
            mark.autoresizingMask = [.minXMargin, .maxYMargin]
            mark.setAccessibilityElement(false)
            button.addSubview(mark)
            return mark
        }()
        mark.frame = frame
        mark.count = count
        mark.needsDisplay = true
        // The arrow's tooltip while it shows the red count.
        button.toolTip = count > 0 ? String(format: "New icons hidden: %d".localized, count) : nil
    }
}

// Outlines the new hidden icons while the expanded bar shows them: a
// click-through window over each copy MenuBarAgent draws (one per display).
// On a display whose menu bar hides by itself it shows only while the pointer
// is in that bar, which is when the bar is on screen. An outline that stayed on
// screen long enough counts its app as seen (NewHiddenIcons).
final class NewIconsHighlighter {
    // How often the pointer is checked, and every how many checks the positions are read.
    static let tick: TimeInterval = 0.2
    static let readEvery = 3
    // An outline on screen this long has been seen.
    static let seenAfter: TimeInterval = 0.8

    private let icons: NewHiddenIcons
    private let isSuppressed: () -> Bool
    private let isExpanded: () -> Bool
    private let barHeight: () -> CGFloat
    private let queue = DispatchQueue(label: "NewIconsHighlighter")
    private var timer: Timer?
    private var ticks = 0
    private var readInFlight = false
    // Cocoa frames, with the bundle each belongs to.
    private var outlines: [(bundle: String, frame: CGRect)] = []
    private var shownSince: [String: Date] = [:]
    private var windows: [NSWindow] = []

    init(icons: NewHiddenIcons = .shared, isSuppressed: @escaping () -> Bool,
         isExpanded: @escaping () -> Bool, barHeight: @escaping () -> CGFloat) {
        self.icons = icons
        self.isSuppressed = isSuppressed
        self.isExpanded = isExpanded
        self.barHeight = barHeight
    }

    var isRunning: Bool { timer != nil }

    // The bar expanded: outline the new icons until `stop`.
    func start() {
        guard timer == nil else { return }
        ticks = 0
        outlines = []
        shownSince = [:]
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        step()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        outlines = []
        shownSince = [:]
        windows.forEach { $0.orderOut(nil) }
    }

    private func step() {
        // A collapse the controller did not see through (a failed hold) ends it too.
        guard isExpanded() else { return stop() }
        let bundles = icons.bundles
        guard !bundles.isEmpty, !isSuppressed() else {
            outlines = []
            return show([])
        }
        // The bar relays out right after an expand: the first read waits a tick.
        if ticks % Self.readEvery == 1, !readInFlight { read(bundles) }
        ticks += 1
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens.map { FullBarActivation.Screen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let height = barHeight()
        let shown = outlines.filter { bundles.contains($0.bundle)
            && Self.isBarShown(over: $0.frame, pointer: pointer, screens: screens, barHeight: height) }
        show(shown.map(\.frame))
        let now = Date()
        let shownBundles = Set(shown.map(\.bundle))
        shownSince = shownSince.filter { shownBundles.contains($0.key) }
        for bundle in shownBundles where shownSince[bundle] == nil { shownSince[bundle] = now }
        let seen = shownSince.filter { now.timeIntervalSince($0.value) >= Self.seenAfter }.keys
        if !seen.isEmpty { icons.markSeen(Array(seen)) }
    }

    private func read(_ bundles: [String]) {
        var owners: [pid_t: String] = [:]
        for bundle in bundles {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundle) {
                owners[app.processIdentifier] = bundle
            }
        }
        guard !owners.isEmpty, let maxY = NSScreen.screens.first?.frame.maxY else { return }
        readInFlight = true
        queue.async { [weak self] in
            let drawn = MenuBarAgentItems.read(owners: Set(owners.keys), everyBar: true)
            DispatchQueue.main.async {
                guard let self else { return }
                self.readInFlight = false
                guard self.timer != nil else { return }
                self.outlines = drawn.flatMap { pid, frames in
                    frames.map { (bundle: owners[pid] ?? "",
                                  frame: SystemOverflowMatcher.cocoaFrame(fromAccessibilityFrame: $0, primaryScreenMaxY: maxY)) }
                }
            }
        }
    }

    // Whether the menu bar over `frame` is on screen: always on a display that
    // keeps its bar, and on one whose bar hides by itself only while the
    // pointer is in it. An item macOS parked under « or off screen is on no
    // display's bar and gets no outline.
    static func isBarShown(over frame: CGRect, pointer: CGPoint, screens: [FullBarActivation.Screen], barHeight: CGFloat) -> Bool {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let screen = screens.first(where: { $0.frame.contains(center) }),
              center.y >= screen.frame.maxY - max(barHeight, frame.height) - 1 else { return false }
        let hidesItself = screen.visibleFrame.maxY >= screen.frame.maxY - 0.5
        guard hidesItself else { return true }
        let onThisScreen = screen.frame.contains(pointer)
            || (pointer.y == screen.frame.maxY && pointer.x >= screen.frame.minX && pointer.x < screen.frame.maxX)
        return onThisScreen && pointer.y >= screen.frame.maxY - barHeight
    }

    private func show(_ frames: [CGRect]) {
        while windows.count < frames.count { windows.append(Self.makeWindow()) }
        for (index, window) in windows.enumerated() {
            guard index < frames.count else {
                if window.isVisible { window.orderOut(nil) }
                continue
            }
            let frame = frames[index].insetBy(dx: -1, dy: 0)
            if window.frame != frame { window.setFrame(frame, display: true) }
            if !window.isVisible { window.orderFrontRegardless() }
        }
    }

    private static func makeWindow() -> NSWindow {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        // Above MenuBarAgent's bar windows (the main menu level), under menus.
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.contentView = NewIconOutlineView()
        window.setAccessibilityElement(false)
        return window
    }
}

private final class NewIconOutlineView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 3)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        NSColor.systemRed.withAlphaComponent(0.22).setFill()
        path.fill()
        path.lineWidth = 1.5
        NSColor.systemRed.withAlphaComponent(0.9).setStroke()
        path.stroke()
    }
}

// Asks from the arrow: a popover under it with one row per waiting app. It opens
// when the user clicks the arrow while something waits (the click that shows the
// hidden icons), and it stays until it is answered or clicked away; the dot on
// the arrow stays while anything waits. While presentation mode is on it does not
// open at all: the question names apps, and the room sees the screen. It waits
// for the first arrow click after the mode ends.
final class ArrivalsPresenter: NSObject, NSPopoverDelegate {
    private let controller: ArrivalsController
    private let openSettings: () -> Void
    private let isSuppressed: () -> Bool
    private let showPopover: (NSPopover, NSStatusBarButton) -> Void
    private var popover: NSPopover?
    private var promptView: ArrivalsPromptView?
    private var observer: NSObjectProtocol?
    private var moveObserver: NSObjectProtocol?

    init(controller: ArrivalsController = .shared,
         isSuppressed: @escaping () -> Bool = { false },
         showPopover: @escaping (NSPopover, NSStatusBarButton) -> Void = { popover, button in
             StatusPopoverAnchor.show(popover, from: button)
         },
         openSettings: @escaping () -> Void) {
        self.controller = controller
        self.isSuppressed = isSuppressed
        self.showPopover = showPopover
        self.openSettings = openSettings
        super.init()
        observer = NotificationCenter.default.addObserver(forName: .arrivalsChanged, object: nil, queue: .main) { [weak self] _ in
            // Not inside the button action that caused the change.
            DispatchQueue.main.async { self?.reload() }
        }
    }

    deinit {
        observer.map(NotificationCenter.default.removeObserver)
        moveObserver.map(NotificationCenter.default.removeObserver)
    }

    var isShown: Bool { popover?.isShown ?? false }

    func present(from button: NSStatusBarButton?) {
        guard let button, !isShown, !isSuppressed(), !controller.pending.isEmpty else { return }
        controller.refresh()
        guard !controller.pending.isEmpty else { return }
        let view = makeView()
        let size = view.fittingContentSize
        let content = NSViewController()
        content.view = view
        content.preferredContentSize = size
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = content
        popover.contentSize = size
        popover.delegate = self
        self.popover = popover
        promptView = view
        showPopover(popover, button)
        followArrow(button, popover: popover)
    }

    func close() {
        moveObserver.map(NotificationCenter.default.removeObserver)
        moveObserver = nil
        popover?.close()
    }

    func popoverDidClose(_ notification: Notification) {
        moveObserver.map(NotificationCenter.default.removeObserver)
        moveObserver = nil
        popover = nil
        promptView = nil
    }

    private func followArrow(_ button: NSStatusBarButton, popover: NSPopover) {
        moveObserver.map(NotificationCenter.default.removeObserver)
        guard let window = button.window else { return }
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification,
                                                              object: window, queue: .main) { [weak popover, weak button] _ in
            guard let popover, let button, popover.isShown else { return }
            popover.positioningRect = button.bounds.insetBy(dx: 0.5, dy: 0)
            popover.positioningRect = button.bounds
        }
    }

    private func makeView() -> ArrivalsPromptView {
        let view = ArrivalsPromptView(model: ArrivalsPromptModel.make(infos: controller.waiting(), now: Date()))
        view.onAnswer = { [weak self] bundle, answer in self?.controller.answer(bundle, answer) }
        view.onAnswerAll = { [weak self] answer in self?.controller.answerAll(answer) }
        view.onOpenSettings = { [weak self] in
            self?.close()
            self?.openSettings()
        }
        return view
    }

    // The queue changed while the popover is open: redraw it, or close it when it is empty.
    private func reload() {
        guard let popover, let promptView else { return }
        guard !controller.pending.isEmpty else { return popover.close() }
        promptView.update(ArrivalsPromptModel.make(infos: controller.waiting(), now: Date()))
        let size = promptView.fittingContentSize
        popover.contentViewController?.preferredContentSize = size
        popover.contentSize = size
    }
}
#endif
