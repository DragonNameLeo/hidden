//
//  NativeVisibilityEngine.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// macOS 27 hiding for the direct (non-App Store) build. Instead of inflating the
// separator, which macOS 27 ejects from the layout once it is too wide (#360),
// this reads which apps the user placed in each section and asks macOS to show
// only the allowed ones through the menu-bar visibility restriction behind
// assessment mode. macOS then hides the rest and reflows the bar itself, so the
// result does not depend on display width, the notch or the frontmost app's menus.
//
// The arrow is the boundary: apps left of it (LTR) are hidden, apps right of it
// stay visible. The regular separator is not needed and is taken out of the
// bar; even at zero width macOS keeps a gap for it. The always-hidden
// separator, when enabled, marks the third section; it shows while that section
// is shown so it can be ⌘-dragged, and is taken out of the bar while the section
// is hidden (collapsed, or expanded with "hide separators" on), where macOS has
// already removed everything it would separate. macOS puts it back where the
// user left it, which is what defines that section.
//
// Limits, all from what macOS 27 exposes:
// - Hiding is per app: an app with several icons hides or shows them together
//   (the most visible section wins).
// - macOS's own items (clock, Wi-Fi, Control Center...) are always kept visible:
//   Accessibility cannot tell them apart, so they cannot be mapped to sections.
//   SystemUIServer's legacy Menu Extras (Time Machine...) are the exception:
//   none was observed with a system item identifier, so they are sectioned
//   per bundle instead.
// - An app that turns Accessibility off (Little Snitch) cannot be placed: its
//   icons count as visible wherever they sit, like an app that never answers.
//   With pinned sections on, Settings › Icons can still hide it.
// - Sections are read only while nothing is hidden, because hidden items report
//   stale positions. They are re-read on the next collapse from an unrestricted
//   bar. An app that starts while something is hidden is not in the read, so it
//   gets the section it was last read in (remembered across launches), or the
//   visible one if it was never read, until that next read places it by where
//   macOS put its icon. With pinned sections a ⌘-drag is also read as soon as
//   it ends, from the apps the held restriction shows (`menuBarRearranged`).
// - The restriction is assessment mode, which makes macOS ignore the clock, so
//   Notification Center cannot open from it (#410). A click on the clock while
//   collapsed expands the bar, presses the clock, and collapses again once the
//   panel closes (NotificationCenterSession in MenuBarClock).
// - Assessment mode also hides the capsule naming the app that uses the
//   microphone or camera (#432, #437; the dot in the screen corner stays). No
//   other restriction origin filters icons (measured on 27.0), so when a
//   microphone or camera turns on, the bar is expanded once to show it (a
//   Preferences option, on by default). Hiding is never blocked: apps such as
//   dictation tools keep the microphone open all day, so a collapse while
//   capture continues hides as usual, and only the next start expands again.
// - Presentation mode (F4) is a second allow-list held through the same
//   restriction: every app hidden, or the hidden section shown minus the
//   sensitive apps. Every change to what is held goes through `hold(whenBar:)`
//   and `reconcileHold()`, so no event (an app launch, a clock click, a capture
//   change) can swap the strict list back to the normal one. The restriction
//   hides the capsule naming the app that records, so presentation follows the
//   main bar's rule: it lifts once when a microphone or camera turns on, if
//   that switch is on, and the user may hide again at once. A capture already
//   running when the mode starts does not lift it, as it would not expand a
//   collapsed main bar. It lifts when the app quits (PresentationState).
// - macOS matches the allow-list only to apps it knows by bundle id, which
//   (measured on 27.2) it does for an app in an Applications folder but not for
//   one run from elsewhere (Downloads, a build folder): it hides that app's
//   icons although they are allowed, Hidden Bar's own arrow included, leaving no
//   arrow to expand with. Outside an Applications folder nothing is hidden.
//   Another app run from elsewhere (iStat Menus 7 from Application Support,
//   #521) is hidden the same way although it is allowed; Preferences lists it
//   with the system items macOS will not keep, and the opt-in keeps the bar
//   whole while one sits right of the arrow.
// Everything one held restriction allows besides Hidden Bar itself. Two holds are
// the same only when every part matches, so a swap between lists that name the
// same apps but different system items is not skipped.
struct NativeHold: Equatable {
    let systemItems: [Int]
    let bundles: [String]
}

final class NativeVisibilityEngine: MenuBarEngine {
    // System item identifiers to keep visible. Unknown identifiers are ignored,
    // so the range covers items a given Mac does not have (0-63 checked on 27.0).
    static let systemItemsToKeep = Array(0..<64)
    // Presentation mode keeps the clock and battery. Which of these ids are those
    // two has not been measured on a live bar, so the strict list keeps the same
    // ids; the apps, which are what a presentation must not show, are all hidden.
    static let presentationSystemItems = systemItemsToKeep

    private weak var items: MenuBarItemProvider?
    private let inventory: MenuBarInventoryProviding
    private let visibility: NativeVisibilityProviding
    private let clock: MenuBarClockProviding
    private let captureActivity: CaptureActivityMonitoring
    private let ownBundleIdentifier: String?
    private let itemFrame: (NSStatusItem) -> CGRect?
    private let displays: () -> [MenuBarDisplay]
    private let runningBundleIdentifiers: () -> Set<String>
    private let isLTR: () -> Bool
    private let runsFromApplicationsFolder: () -> Bool

    private let expandedLength: CGFloat = 20

    // .calibrating stands for "an activation is in flight".
    private(set) var state: MenuBarEngineState = .expanded {
        didSet {
            // A click held back while the activation or collapse ran goes out once it ends.
            if oldValue == .calibrating, state != .calibrating { scheduleHeldClockClick() }
        }
    }
    private(set) var layout: MenuBarLayout?
    // Latched when macOS refuses the restriction for good (VisibilityRestrictionRefusal).
    // Nothing the user does lifts it, so it holds until the app restarts.
    private(set) var isHidingBlockedByOS = false
    // Told about every read taken from an unrestricted bar, with the raw
    // inventory it came from, and the sections that read listed (apps that only
    // started are not in it). The app catalog listens here.
    var onUnrestrictedRead: ((MenuBarLayout, [MenuBarInventoryItem]) -> Void)?
    // The last read that listed every item, to fill in a read from an
    // overflowing menu bar. Kept across display changes: sections are per app.
    private var lastCompleteLayout: MenuBarLayout?

    private var assertion: NativeVisibilityAssertion?
    // What the held assertion allows besides Hidden Bar, and the generation it was
    // activated in, which stays current while nothing newer is in flight.
    private var assertionBundles: [String] = []
    private var assertionSystemItems: [Int] = NativeVisibilityEngine.systemItemsToKeep
    // The hold requested last and not landed yet, so a newer wish is compared
    // with it and not only with what is held.
    private var inFlightHold: NativeHold?
    private var assertionGeneration = 0
    // Bumped whenever a pending activation must no longer win (an expand, a newer
    // activation); a late success is then invalidated straight away.
    private var generation = 0
    private var lastUnavailableReason: String?
    // The capture state last seen, so only a start expands the bar. Capture
    // already running at launch is not a start.
    private var isCaptureActive: Bool
    private let expandsWhenCaptureStarts: () -> Bool
    private let sensitiveApps: () -> Set<String>
    private var presentation = PresentationState()
    private var seenPhase: PresentationPhase = .off
    private var terminationObserver: (NotificationCenter, NSObjectProtocol)?
    // Told on the main queue whenever the phase changes; the capsule follows it.
    var onPresentationChange: ((PresentationPhase) -> Void)?

    private var alwaysHiddenEnabled = false
    private var alwaysHiddenSeparatorHidden = false
    // Set by `setSeparatorsVisible`, the only place that takes the always-hidden
    // separator out of the bar and puts it back. A clock lift or a failed
    // activation can end with no restriction held and the separator still out.
    private var alwaysHiddenSeparatorTakenOut = false

    // The one app the palette lets show, with the apps the held restriction
    // allowed before that.
    private var temporaryAllow: (bundle: String, before: [String])?

    // Where each app was last read, for apps that start while nothing can be read.
    private let sectionMemory: MenuBarSectionMemory
    // Apps that started since a read last listed them.
    private var launchedSinceRead: Set<String> = []
    private let workspaceNotifications: NotificationCenter?
    // Starts and quits of agent apps (no Dock icon), which NSWorkspace does
    // not post; most menu-bar apps are agents. Fed only with pinned sections on.
    private let agentLaunches: NotificationCenter?
    private var workspaceObservers: [(NotificationCenter, NSObjectProtocol)] = []

    // An app that starts while a restriction is held is not in any read until the
    // next collapse from an unrestricted bar, which pinned sections with an
    // always-hidden app never allow (#618). So the apps that started with no
    // saved section are read on their own, together in one read: every
    // `launchReadInterval` for the first `launchReadFastPeriod`, then every
    // `launchReadLateInterval`, until each one's items are found, it quits, a
    // whole read places it, or `launchReadLimit` has passed since it started.
    // An app that signs in or syncs first puts its icon up well after the start
    // (#612). The read asks MenuBarAgent, which lists an allowed app's items
    // also while the menu bar is auto-hidden, so an icon is found (and Hide It
    // applied) before the user sees the bar. While nothing is held the reads
    // wait: the next collapse reads every app.
    static let launchReadInterval: TimeInterval = 2
    static let launchReadFastPeriod: TimeInterval = 60
    static let launchReadLateInterval: TimeInterval = 6
    static let launchReadLimit: TimeInterval = 450
    var scheduleLaunchRead: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }
    // Told what a targeted read found, with the sections it settled, for the
    // catalog behind Settings › Icons. Not an unrestricted read: it lists one app.
    var onLaunchRead: ((MenuBarLayout, [MenuBarInventoryItem]) -> Void)?
    // Told when a read gives an app that started with no pinned section its
    // first one, and that one is not visible (Settings: "When an app adds a new
    // icon" › Hide It): the arrow counts it as a new hidden icon.
    var onNewAppHidden: ((String) -> Void)?
    // The apps waited for, with the process that started and how long it has
    // been waited for. One timer serves them all (`launchTickPending`).
    private struct LaunchWait {
        let pid: pid_t
        var waited: TimeInterval
    }
    private var launchReads: [String: LaunchWait] = [:]
    private var launchTickPending = false
    // The section a launched app with no pinned section gets once a read lists it.
    private let newAppSection: () -> MenuBarSection

    // An overflowing read lists only the icons that fit the whole bar: macOS
    // keeps the rest out of Accessibility until a collapse makes room. An app
    // Hidden Bar never placed whose icon sat in that overflow was then left out
    // of the table and the catalog for good: it did not start since, so no
    // launch read follows, and every later collapse overflows the same way. So
    // once the collapse holds its restriction the bar is read again, at these
    // waits after the overflowing read (one read, the later waits only while
    // the restriction is not in place yet), and each app no read placed yet
    // that now shows an item goes through `launchRead`.
    static let overflowReadWaits: [TimeInterval] = [1, 2, 7]
    private var overflowReadToken = 0

    // Pinned sections (beta): with it on, the table decides each app's section
    // and a read only edits it (PinnedSectionResolver). Off, sections come from
    // positions as in v1.11.2.
    private let pinnedSections: MenuBarSectionMemory
    private let ignoredDrags: () -> Set<String>
    private let pinsSections: () -> Bool
    // Reports a ⌘-drag in the menu bar, read at once (`menuBarRearranged`).
    private let rearrange: MenuBarRearrangeWatching

    // Items right of the arrow that the allow-list cannot keep visible: an item
    // whose owner has no bundle id, or a system extra no system item id covers
    // (Focus, Now Playing, User...) that macOS hid although Control Center's
    // bundle was allowed; those extras are remembered here. By default they are
    // hidden along with the rest, as before (Preferences lists them). Opting in
    // (`pausesHidingForUnkeepableItems`) keeps the whole bar shown instead.
    private var unkeepableSystemItems: Set<String> = []
    private let pausesHidingForUnkeepableItems: () -> Bool
    // The switch as `pauseHidingDidChange` last saw it, so an unrelated
    // preference change is told apart from a flip of this one.
    private var pauseWasOn: Bool
    // True while an alert of the app is on screen: the system's Accessibility
    // prompt would cover it, and the app has no Dock icon to bring it back.
    private let defersAuthorizationPrompt: () -> Bool
    // Hidden extras leave Accessibility only once the bar has reflowed.
    var scheduleVisibilityCheck: (@escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: $0)
    }

    init(items: MenuBarItemProvider,
         inventory: MenuBarInventoryProviding = AccessibilityMenuBarInventory(),
         visibility: NativeVisibilityProviding = NativeVisibilityBridge(),
         clock: MenuBarClockProviding = SystemMenuBarClock(),
         captureActivity: CaptureActivityMonitoring = NoCaptureActivity(),
         ownBundleIdentifier: String? = Bundle.main.bundleIdentifier,
         itemFrame: @escaping (NSStatusItem) -> CGRect? = { $0.button?.window?.frame },
         displays: @escaping () -> [MenuBarDisplay] = MenuBarDisplay.current,
         runningBundleIdentifiers: @escaping () -> Set<String> = { [] },
         isLTR: @escaping () -> Bool = { Constant.isUsingLTRLanguage },
         runsFromApplicationsFolder: @escaping () -> Bool = { true },
         pausesHidingForUnkeepableItems: @escaping () -> Bool = { false },
         defersAuthorizationPrompt: @escaping () -> Bool = { false },
         expandsWhenCaptureStarts: @escaping () -> Bool = { true },
         sensitiveApps: @escaping () -> Set<String> = { [] },
         terminationNotifications: NotificationCenter = .default,
         sectionMemory: MenuBarSectionMemory = InMemorySectionMemory(),
         workspaceNotifications: NotificationCenter? = nil,
         pinnedSections: MenuBarSectionMemory = InMemorySectionMemory(),
         pinsSections: @escaping () -> Bool = { false },
         ignoredDrags: @escaping () -> Set<String> = { [] },
         agentLaunches: NotificationCenter? = nil,
         rearrange: MenuBarRearrangeWatching = NoRearrangeWatching(),
         newAppSection: @escaping () -> MenuBarSection = { PinnedSectionResolver.newAppSection }) {
        self.items = items
        self.newAppSection = newAppSection
        self.ignoredDrags = ignoredDrags
        self.rearrange = rearrange
        self.agentLaunches = agentLaunches
        self.pinnedSections = pinnedSections
        self.pinsSections = pinsSections
        self.pausesHidingForUnkeepableItems = pausesHidingForUnkeepableItems
        pauseWasOn = pausesHidingForUnkeepableItems()
        self.defersAuthorizationPrompt = defersAuthorizationPrompt
        self.inventory = inventory
        self.visibility = visibility
        self.clock = clock
        self.captureActivity = captureActivity
        isCaptureActive = captureActivity.isActive
        self.expandsWhenCaptureStarts = expandsWhenCaptureStarts
        self.sensitiveApps = sensitiveApps
        self.ownBundleIdentifier = ownBundleIdentifier
        self.itemFrame = itemFrame
        self.displays = displays
        self.runningBundleIdentifiers = runningBundleIdentifiers
        self.isLTR = isLTR
        self.runsFromApplicationsFolder = runsFromApplicationsFolder
        self.sectionMemory = sectionMemory
        self.workspaceNotifications = workspaceNotifications
        items.separatorItem.isVisible = false
        observeLaunches()
        captureActivity.onChange = { [weak self] in
            self?.captureActivityDidChange()
        }
        rearrange.onRearrange = { [weak self] in
            self?.menuBarRearranged()
        }
        // Quit lifts the restriction explicitly as well as by process exit.
        terminationObserver = (terminationNotifications, terminationNotifications.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
                self?.releaseAssertion()
            })
    }

    deinit {
        terminationObserver.map { $0.0.removeObserver($0.1) }
        workspaceObservers.forEach { center, observer in center.removeObserver(observer) }
    }

    func collapse(completion report: @escaping (CollapseResult) -> Void) {
        // Presentation mode shows "could not hide" when a collapse that should
        // have hidden everything did not.
        let completion: (CollapseResult) -> Void = { [weak self] result in
            self?.collapseFinished(result)
            report(result)
        }
        // A permanent refusal answers at once: no layout read, no second request.
        if isHidingBlockedByOS {
            return completion(.refused(.macOSBlocksHiding))
        }
        switch state {
        case .collapsed:
            return completion(.collapsed)
        case .calibrating:
            // The activation in flight answers the request that started it.
            return
        case .expanded, .unavailable:
            break
        }
        // A collapse during the camera or microphone pause is the user choosing to
        // hide again (as on the main bar, where a collapse during capture hides as
        // usual): presentation mode resumes and the collapse holds the strict list.
        if presentation.isOn, currentPhase() == .paused {
            NSLog("NativeVisibility: a collapse while presentation mode is paused; hiding again")
            resumePresentationHiding(collapsing: false)
        }
        if !hidesAlwaysHiddenSection {
            setSeparatorsVisible(true)
        }

        guard visibility.isAvailable else {
            logUnavailableOnce("NativeVisibility: hiding unavailable: the native menu-bar visibility API is not available in this build or on this macOS")
            state = .unavailable
            return completion(.unavailable)
        }
        guard runsFromApplicationsFolder() else {
            logUnavailableOnce("NativeVisibility: hiding unavailable: Hidden Bar runs from outside an Applications folder, so macOS 27 would also hide its arrow",
                               detail: "macOS 27 would also hide Hidden Bar's own arrow: it hides only apps it knows by bundle id, and Hidden Bar runs from outside an Applications folder (\((Bundle.main.bundlePath as NSString).abbreviatingWithTildeInPath))")
            state = .unavailable
            return completion(.refused(.outsideApplications))
        }
        guard inventory.isAuthorized else {
            // The strict presentation list names no app from a read, so it holds
            // without Accessibility.
            if holdsPresentationList {
                return holdPresentationListUnread(completion)
            }
            // Without Accessibility the sections cannot be read, and guessing would
            // hide icons the user kept visible. Not latched: it works as soon as
            // the permission is granted. Skipped while an alert is up, so the
            // next collapse asks instead.
            if !defersAuthorizationPrompt() {
                inventory.requestAuthorization()
            }
            logUnavailableOnce("NativeVisibility: hiding unavailable: Accessibility permission is needed to read the menu-bar sections")
            return completion(.refused(.accessibilityNeeded))
        }
        state = .calibrating
        startCollapseTimeout(completion)
        withLayout { [weak self] layout in
            guard let self = self else { return }
            guard let layout = layout else {
                // The strict presentation list needs no layout.
                if self.holdsPresentationList {
                    return self.holdPresentationListUnread(completion)
                }
                self.logUnavailableOnce("NativeVisibility: hiding unavailable: the arrow's position cannot be read yet")
                self.state = .expanded
                return completion(.unavailable)
            }
            if let blocker = self.pauseBlocker(in: layout) {
                self.logUnavailableOnce("NativeVisibility: hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole", detail: blocker.reason)
                // An expanded bar can hold a restriction for the always-hidden
                // section; left held, macOS would go on hiding the blocker.
                self.revealAll()
                self.state = .expanded
                return completion(.refused(.unkeepableIcons(names: blocker.names)))
            }
            guard let wanted = self.hold(whenBar: .collapsed, layout: layout) else {
                self.state = .expanded
                return completion(.unavailable)
            }
            self.activate(wanted) { [weak self] succeeded in
                guard let self = self else { return }
                guard succeeded else {
                    if self.isHidingBlockedByOS { return completion(.refused(.macOSBlocksHiding)) }
                    self.state = .expanded
                    return completion(.unavailable)
                }
                self.checkStillShown(self.holdsPresentationList ? [] : layout.unprovenVisibleSystemItems) { [weak self] shown, hiddenByMacOS in
                    guard let self = self else { return }
                    self.state = shown ? .collapsed : .expanded
                    if shown {
                        self.setSeparatorsVisible(false)
                    }
                    // The strict presentation list hides every app whatever the sections say.
                    let hidesNothing = !self.holdsPresentationList && layout.hasNothingToHide
                    if shown {
                        completion(hidesNothing ? .collapsedNothingHidden : .collapsed)
                    } else if hiddenByMacOS.isEmpty {
                        completion(.unavailable)
                    } else {
                        completion(.refused(.unkeepableIcons(names: hiddenByMacOS.map(Self.displayName(ofSystemItem:)))))
                    }
                    if shown {
                        self.settleHold()
                    }
                }
            }
        }
    }

    func expand() {
        // Nothing is hidden and nothing can be: stay unavailable, ask macOS nothing.
        if isHidingBlockedByOS { return revealAll() }
        state = .expanded
        applyExpandedPresentation()
    }

    func updateAlwaysHiddenSection(enabled: Bool, separatorHidden: Bool) {
        alwaysHiddenEnabled = enabled
        alwaysHiddenSeparatorHidden = separatorHidden
        switch state {
        case .collapsed:
            // A separator created while collapsed arrives visible.
            setSeparatorsVisible(false)
        case .expanded:
            applyExpandedPresentation()
        case .calibrating, .unavailable:
            setSeparatorsVisible(true)
        }
    }

    // With pinned sections an app can be always hidden without the separator
    // (Preferences sets it), so a pinned always-hidden app counts too.
    private var hidesAlwaysHiddenSection: Bool {
        let hasSection = alwaysHiddenEnabled
            || (pinsSections() && pinnedSections.sections.values.contains(.alwaysHidden))
        return hasSection && alwaysHiddenSeparatorHidden
    }

    // Pinned sections hide the always-hidden section again at every collapse,
    // so an expand never shows it unless Option-click revealed it since (#224).
    func separatorsHiddenForCollapse(current: Bool) -> Bool {
        return pinsSections() ? true : current
    }

    // Where macOS 27 knows an app by its bundle id: /Applications (and folders
    // in it, such as Setapp's). Not ~/Applications: run from there, the arrow
    // still disappears on collapse. Symlinks are resolved first.
    static func isInApplicationsFolder(_ bundleURL: URL,
                                       applicationFolders: [URL] = FileManager.default.urls(for: .applicationDirectory,
                                                                                            in: .localDomainMask)) -> Bool {
        let path = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        return applicationFolders.contains { folder in
            path.hasPrefix(folder.resolvingSymlinksInPath().standardizedFileURL.path + "/")
        }
    }

    // Sections are per app and come from the arrangement, which a display change
    // does not alter, so a held restriction stays right and the bar stays
    // collapsed. Only an unused cache is dropped; the next read from an
    // unrestricted bar measures against the displays connected then.
    func invalidateLayout() {
        if assertion == nil {
            layout = nil
        }
    }

    // Expanded shows the hidden section; the always-hidden section stays hidden
    // while "hide separators" is on, otherwise everything is revealed by dropping
    // the restriction altogether. Its separator goes and comes back with it, only
    // once the icons are hidden, so it never disappears on its own.
    //
    // While presenting, the expanded bar keeps a restriction too: the hidden
    // section shows except the sensitive apps. A missing layout never falls back
    // to revealing then; the strict list needs none.
    private func applyExpandedPresentation() {
        if isHidingBlockedByOS { return revealAll() }
        let presenting = holdsPresentationList
        guard hidesAlwaysHiddenSection || presenting, visibility.isAvailable, runsFromApplicationsFolder() else {
            return revealAll()
        }
        guard inventory.isAuthorized else {
            guard presenting, let wanted = hold(whenBar: .expanded, layout: nil) else { return revealAll() }
            return activate(wanted) { [weak self] succeeded in
                self?.setSeparatorsVisible(!succeeded)
            }
        }
        withLayout { [weak self] layout in
            guard let self = self else { return }
            if let blocker = self.pauseBlocker(in: layout) {
                self.logUnavailableOnce("NativeVisibility: hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole", detail: blocker.reason)
                return self.revealAll()
            }
            guard let wanted = self.hold(whenBar: .expanded, layout: layout) else {
                return self.revealAll()
            }
            self.activate(wanted) { [weak self] succeeded in
                self?.setSeparatorsVisible(!succeeded)
                if succeeded {
                    self?.settleHold()
                }
            }
        }
    }

    private func revealAll() {
        releaseAssertion()
        setSeparatorsVisible(true)
    }

    // Why nothing may be hidden now, when the pause switch is on and an icon
    // right of the arrow cannot be kept visible. The one answer for a collapse
    // and for an expanded bar that would hide the always-hidden section; the
    // strict presentation list outranks it.
    private func pauseBlocker(in layout: MenuBarLayout?) -> (reason: String, names: [String])? {
        guard !holdsPresentationList, pausesHidingForUnkeepableItems(), let layout = layout else { return nil }
        return layout.keepWholeBlocker(unkeepableSystemItems: unkeepableSystemItems)
    }

    // The pause switch may have flipped (the controller calls this for every
    // preference change, so it compares). On an expanded bar the held
    // restriction for the always-hidden section is re-decided at once: dropped
    // while an icon cannot be kept visible, taken again when the switch is off.
    // A collapsed bar is left to its next collapse.
    func pauseHidingDidChange() {
        let pauses = pausesHidingForUnkeepableItems()
        guard pauses != pauseWasOn else { return }
        pauseWasOn = pauses
        guard state == .expanded else { return }
        applyExpandedPresentation()
    }

    // The sections as the user arranged them. Read fresh only from an
    // unrestricted bar; while a restriction is active the cached ones stand in.
    // Superseded by any later expand or activation, like an activation is.
    private func withLayout(_ body: @escaping (MenuBarLayout?) -> Void) {
        if assertion != nil {
            return body(layout)
        }
        guard let arrow = items?.toggleItem,
              var boundary = itemFrame(arrow) else { return body(nil) }
        var alwaysHiddenFrame = alwaysHiddenEnabled ? items?.alwaysHiddenItem.flatMap(itemFrame) : nil
        #if DEBUG
        if let x = Self.debugBoundaryX {
            boundary.origin.x = x - boundary.width / 2
        }
        if alwaysHiddenEnabled, let x = Self.debugAlwaysHiddenX {
            alwaysHiddenFrame = CGRect(x: x, y: boundary.minY, width: 1, height: boundary.height)
        }
        #endif
        // Measured from an arrow macOS has not placed, every icon is right of it:
        // nothing would hide, and the read would be cached and remembered.
        guard Self.isPlaced(arrow: boundary, displays: displays()) else {
            NSLog("NativeVisibility: the arrow at \(NSStringFromRect(boundary)) is not placed in the menu bar yet; sections not read")
            return body(nil)
        }
        let isLTR = self.isLTR()
        // The always-hidden boundary comes from the separator's frame, which AppKit
        // can report wrongly while the item is out of the bar or just put back.
        // Read from such a frame, every always-hidden app would count as hidden,
        // and with pinned sections as dragged there.
        var alwaysHiddenBoundaryKnown = true
        var separatorNote = ""
        // No item means the section was turned off (its frame is nil by design); the
        // controller removes the item without telling the engine until the next update.
        if alwaysHiddenEnabled, items?.alwaysHiddenItem != nil {
            let separatorItem = items?.alwaysHiddenItem
            let inBar = separatorItem != nil && !alwaysHiddenSeparatorTakenOut
            let distrust = Self.alwaysHiddenSeparatorDistrust(frame: alwaysHiddenFrame, isInBar: inBar, arrow: boundary,
                                                              displays: displays(), isLTR: isLTR)
            // On every read, so a report shows the frame a wrong read came from
            // even when it passed the check.
            let verdict = distrust.map { "NOT trusted: " + $0 } ?? "trusted"
            let frameText = alwaysHiddenFrame.map { NSStringFromRect($0) } ?? "none"
            let visibleText = separatorItem.map { String($0.isVisible) } ?? "none"
            let lengthText = separatorItem.map { String(describing: $0.length) } ?? "none"
            separatorNote = "always-hidden separator \(verdict) at \(frameText), item visible \(visibleText) length \(lengthText), taken out \(alwaysHiddenSeparatorTakenOut), arrow \(NSStringFromRect(boundary))"
            if distrust != nil {
                alwaysHiddenFrame = nil
                alwaysHiddenBoundaryKnown = false
            }
        }
        generation += 1
        let generation = self.generation
        inventory.snapshot { [weak self] inventory in
            guard let self = self, generation == self.generation else { return }
            // Read after the snapshot, which takes about a second: a display
            // attached meanwhile is then known. An arrow on no display has no
            // edge to measure the sections from.
            let displays = self.displays()
            guard displays.isEmpty || MenuBarDisplay.containing(appKitFrame: boundary, in: displays) != nil else {
                NSLog("NativeVisibility: the arrow at \(NSStringFromRect(boundary)) is on no display \(displays.map { NSStringFromRect($0.appKitFrame) })")
                return body(nil)
            }
            // Taken while the menu bar was auto-hidden, the read lists no app at
            // all. Cached, it would leave every app out of the allow list until
            // the next unrestricted read, which an always-hidden section held
            // on expand never allows: a click on the arrow showed nothing. The
            // last read stands in, and nothing is remembered from this one.
            let menuBarHidden = self.inventory.menuBarWasHiddenAtLastSnapshot
            if menuBarHidden, let previous = self.layout ?? self.lastCompleteLayout {
                var kept = previous
                if self.pinsSections() {
                    let table = self.pinnedSections.sections
                    for bundle in kept.sections.keys {
                        if let pinned = table[bundle] { kept.sections[bundle] = pinned }
                    }
                }
                let filled = self.fillRunningAppsTheReadMissed(&kept)
                NSLog("NativeVisibility: the menu bar is hidden, so the read lists no app; keeping the last read (hidden \(kept.bundles(in: [.hidden])), always hidden \(kept.bundles(in: [.alwaysHidden])), filled in \(filled))")
                self.layout = kept
                return body(kept)
            }
            var layout = MenuBarLayoutResolver.resolve(inventory: inventory,
                                                       separatorFrame: boundary,
                                                       alwaysHiddenSeparatorFrame: alwaysHiddenFrame,
                                                       displays: displays,
                                                       isLTR: isLTR,
                                                       excludingBundle: self.ownBundleIdentifier)
            if !alwaysHiddenBoundaryKnown {
                layout.sections = MenuBarLayoutResolver.keepingAlwaysHidden(layout.sections,
                                                                            remembered: self.sectionMemory.sections)
            }
            if layout.isIncomplete {
                if let complete = self.lastCompleteLayout {
                    layout = layout.fillingIn(from: complete)
                }
                NSLog("NativeVisibility: the active menu bar overflows or is full up to the notch; apps it does not list keep their last known section")
            } else if !menuBarHidden {
                self.lastCompleteLayout = layout
            }
            var tableChanged = false
            if self.pinsSections() {
                var observed = self.sectionMemory.sections
                var table = self.pinnedSections.sections
                let tableBefore = table
                layout.sections = PinnedSectionResolver.resolve(read: layout.sections,
                                                                launchedSinceRead: self.launchedSinceRead,
                                                                ignoringDrags: self.ignoredDrags(),
                                                                knowsAlwaysHidden: alwaysHiddenBoundaryKnown,
                                                                newAppSection: self.newAppSection(),
                                                                observed: &observed, table: &table)
                let edited = table.filter { tableBefore[$0.key] != nil && tableBefore[$0.key] != $0.value }
                if !edited.isEmpty {
                    NSLog("NativeVisibility: the read moved pinned sections: \(edited.keys.sorted().map { "\($0) \(tableBefore[$0]!) to \(table[$0]!)" })")
                }
                // Pinned to Visible, the macOS extras row decides for every extra, also one
                // macOS put left of the arrow: the pause switch keeps the bar whole for it (#610).
                if layout.sections[MenuBarLayoutResolver.systemExtrasBundle] == .visible {
                    layout.countSystemExtrasAsVisible()
                }
                self.sectionMemory.sections = observed
                self.pinnedSections.sections = table
                tableChanged = table != tableBefore
                self.reportNewAppsHidden(before: tableBefore, after: table)
            } else {
                self.sectionMemory.sections.merge(layout.sections) { _, read in read }
            }
            self.launchedSinceRead.subtract(layout.sections.keys)
            // What the read listed, before apps that only started are filled in:
            // those may have no menu-bar icon at all. A read from a hidden menu
            // bar lists nothing worth recording.
            if !menuBarHidden {
                self.onUnrestrictedRead?(layout, inventory)
            }
            // The table grew or moved: an open Settings › Icons lists it at once.
            // The controller skips what the engine posts, having applied it.
            if tableChanged {
                NotificationCenter.default.post(name: .pinnedSectionsChanged, object: self)
            }
            let filledIn = self.fillRunningAppsTheReadMissed(&layout)
            if !filledIn.isEmpty {
                NSLog("NativeVisibility: running apps the read did not list keep their saved section: \(filledIn)\(menuBarHidden ? " (the menu bar is hidden)" : "")")
            }
            var missing = self.launchedSinceRead
            if layout.isIncomplete {
                missing.formUnion(self.runningBundleIdentifiers())
            }
            for bundle in missing where layout.sections[bundle] == nil
                && bundle != self.ownBundleIdentifier
                && !MenuBarLayoutResolver.systemItemOwners.contains(bundle) {
                // A launch or overflow can leave an app out of the read. Its
                // saved section wins; unknown apps stay visible.
                layout.sections[bundle] = self.rememberedSection(of: bundle)
            }
            let logSuffix = separatorNote.isEmpty ? "" : "; \(separatorNote), read incomplete \(layout.isIncomplete)"
            NSLog("NativeVisibility: arrow at x=\(boundary.midX); visible \(layout.bundles(in: [.visible])), hidden \(layout.bundles(in: [.hidden])), always hidden \(layout.bundles(in: [.alwaysHidden]))\(logSuffix)")
            if !layout.unnameableVisibleItems.isEmpty || !layout.unprovenVisibleSystemItems.isEmpty {
                NSLog("NativeVisibility: visible without a bundle id \(layout.unnameableVisibleItems); visible system extras to check \(layout.unprovenVisibleSystemItems)")
            }
            let unkeepableApps = layout.unkeepableVisibleApps
            if !unkeepableApps.isEmpty, !Set(unkeepableApps).isSubset(of: Self.knownUnkeepableApps) {
                NSLog("NativeVisibility: macOS hides \(unkeepableApps) although they are allowed: they run from outside an Applications folder")
                Self.knownUnkeepableApps = Array(Set(Self.knownUnkeepableApps).union(unkeepableApps)).sorted()
                NotificationCenter.default.post(name: .unkeepableSystemItemsChanged, object: nil)
            }
            self.layout = layout
            body(layout)
            if layout.isIncomplete {
                self.scheduleOverflowReads()
            }
        }
    }

    // Reads the bar again once a restriction makes room for the icons an
    // overflowing read could not see (`overflowReadWaits`). Superseded by the
    // next overflowing read. A read that finds the restriction gone, or a swap
    // in flight, waits for the next one: with nothing held the next collapse
    // reads every app anyway. Once macOS refuses the restriction for good no
    // restriction will make room, so none is scheduled and pending ones stop.
    private func scheduleOverflowReads() {
        guard inventory.isAuthorized, !holdsPresentationList, !isHidingBlockedByOS else { return }
        overflowReadToken += 1
        attemptOverflowRead(token: overflowReadToken, attempt: 0)
    }

    private func attemptOverflowRead(token: Int, attempt: Int) {
        guard attempt < Self.overflowReadWaits.count else { return }
        scheduleLaunchRead(Self.overflowReadWaits[attempt]) { [weak self] in
            guard let self = self, token == self.overflowReadToken, !self.isHidingBlockedByOS else { return }
            guard self.assertion != nil, self.state != .calibrating, self.inFlightHold == nil,
                  self.generation == self.assertionGeneration, !self.holdsPresentationList,
                  self.inventory.isAuthorized,
                  let arrow = self.items?.toggleItem, let boundary = self.itemFrame(arrow),
                  Self.isPlaced(arrow: boundary, displays: self.displays()) else {
                return self.attemptOverflowRead(token: token, attempt: attempt + 1)
            }
            self.inventory.snapshot { [weak self] inventory in
                guard let self = self, token == self.overflowReadToken, self.assertion != nil,
                      !self.inventory.menuBarWasHiddenAtLastSnapshot else { return }
                var found: [String: [MenuBarInventoryItem]] = [:]
                for item in inventory where !item.isUnreadable {
                    guard let bundle = item.bundleIdentifier, bundle != self.ownBundleIdentifier,
                          !MenuBarLayoutResolver.systemItemOwners.contains(bundle),
                          !self.isRemembered(bundle), self.launchReads[bundle] == nil else { continue }
                    found[bundle, default: []].append(item)
                }
                if !found.isEmpty {
                    NSLog("NativeVisibility: apps an overflowing read missed showed their status items once the restriction made room: \(found.keys.sorted())")
                }
                for bundle in found.keys.sorted() {
                    self.launchRead(bundle, items: found[bundle]!, boundary: boundary)
                }
            }
        }
    }

    // Activates the new restriction before dropping the old one, so switching
    // between collapsed and expanded never flashes the whole bar visible.
    // `keepingHeldOnFailure`: a swap that only updates the list (a launch, a lift)
    // leaves the old restriction in place when macOS refuses the new one, since
    // that one still hides what the user asked to hide. Not while presenting: the
    // old list may show an app the presentation must hide, so that fails open.
    private func activate(_ hold: NativeHold, keepingHeldOnFailure: Bool = false,
                          completion: @escaping (Bool) -> Void) {
        guard !isHidingBlockedByOS else { return completion(false) }
        generation += 1
        let generation = self.generation
        inFlightHold = hold
        let allowed = (ownBundleIdentifier.map { [$0] } ?? []) + hold.bundles
        visibility.activate(allowedSystemItems: hold.systemItems,
                            allowedBundleIdentifiers: allowed) { [weak self] result in
            guard let self = self, generation == self.generation else {
                if case .success(let stale) = result { stale.invalidate() }
                return
            }
            self.inFlightHold = nil
            switch result {
            case .success(let newAssertion):
                let old = self.assertion
                self.assertion = newAssertion
                self.assertionBundles = hold.bundles
                self.assertionSystemItems = hold.systemItems
                self.assertionGeneration = generation
                // Any activation that does not carry it replaces what the palette
                // allowed; a re-activation that keeps the app (a launch, a
                // presentation starting) leaves its session open.
                if let allowed = self.temporaryAllow, !hold.bundles.contains(allowed.bundle) {
                    self.temporaryAllow = nil
                }
                old?.invalidate()
                self.watchClock()
                completion(true)
                self.scheduleHeldClockClick()
            case .failure(let error):
                if VisibilityRestrictionRefusal.matches(error) {
                    NSLog("NativeVisibility: activation refused for good: \(error.localizedDescription)")
                    self.latchBlockedByOS()
                    return completion(false)
                }
                AppLog.publicLine("NativeVisibility: macOS refused the new hide list")
                NSLog("NativeVisibility: activation failed: \(error.localizedDescription)")
                if keepingHeldOnFailure, self.assertion != nil, !self.presentation.isOn {
                    // The old restriction is still the newest one, so the guards
                    // that wait for "nothing newer in flight" keep passing.
                    self.assertionGeneration = generation
                    completion(false)
                    return self.scheduleHeldClockClick()
                }
                // Fail open: never leave icons hidden after an error.
                self.releaseAssertion()
                self.presentationHideFailed()
                completion(false)
            }
        }
    }

    // macOS refused the restriction for good: this version of macOS does not let
    // Hidden Bar hide icons. Fails open, then stays unavailable so no later
    // collapse, expand or auto-collapse asks again. Settings hears it live.
    private func latchBlockedByOS() {
        guard !isHidingBlockedByOS else { return }
        isHidingBlockedByOS = true
        AppLog.publicLine("NativeVisibility: this version of macOS blocked the menu-bar visibility restriction, so Hidden Bar cannot hide icons")
        releaseAssertion()
        presentationHideFailed()
        // A bar that was collapsed when the refusal came is shown to the controller as expanded.
        barOpenedAfterFailedHold()
        state = .unavailable
        Self.hidingBlockedByOS = true
        NotificationCenter.default.post(name: .visibilityBlockedByOSChanged, object: nil)
    }

    // True once any engine in this process latched a refusal; Settings reads it.
    static private(set) var hidingBlockedByOS = false

    // The always-hidden separator is taken out of the bar while its section is
    // hidden; a zero-width item would still be there and clickable.
    private func setSeparatorsVisible(_ visible: Bool) {
        alwaysHiddenSeparatorTakenOut = !visible
        items?.separatorItem.isVisible = false
        let shown = visible && alwaysHiddenEnabled
        items?.alwaysHiddenItem?.length = shown ? expandedLength : 0
        items?.alwaysHiddenItem?.isVisible = shown
    }

    // Any arrangement works: whatever sits left of the arrow is the hidden section.
    var isArrangementValid: Bool {
        return true
    }

    // The launch collapse waits until macOS has put the arrow in the bar.
    var isArrangementKnown: Bool {
        guard let arrow = items?.toggleItem, let frame = itemFrame(arrow) else { return false }
        return Self.isPlaced(arrow: frame, displays: displays())
    }

    // macOS reports a status item it has not put in the bar yet at the left edge
    // of the display: (0, 0) on macOS 26 (#336), midX 16 at launch on a crowded
    // 27.2 bar (#584). No status item sits within its own width of that edge in
    // either direction: the Apple menu holds it left to right, macOS's own items
    // right to left. An arrow on no display is left to the caller.
    static func isPlaced(arrow frame: CGRect, displays: [MenuBarDisplay]) -> Bool {
        let leftEdge: CGFloat
        if let display = MenuBarDisplay.containing(appKitFrame: frame, in: displays) {
            leftEdge = display.appKitFrame.minX
        } else if displays.isEmpty {
            leftEdge = 0
        } else {
            return true
        }
        return frame.minX >= leftEdge + max(frame.width, 1)
    }

    // Why the always-hidden separator's frame cannot place the always-hidden
    // boundary; nil when it can. It must be in the bar, on a display, placed like
    // the arrow, and on the hidden side of the arrow.
    static func alwaysHiddenSeparatorDistrust(frame: CGRect?, isInBar: Bool, arrow: CGRect,
                                              displays: [MenuBarDisplay], isLTR: Bool) -> String? {
        guard let frame = frame else { return "no frame" }
        guard isInBar else { return "the item is not in the bar" }
        if !displays.isEmpty, MenuBarDisplay.containing(appKitFrame: frame, in: displays) == nil {
            return "on no display"
        }
        guard isPlaced(arrow: frame, displays: displays) else { return "not placed in the menu bar yet" }
        // Frames on two displays do not compare: the arrow's display is the one read from.
        if let arrowDisplay = MenuBarDisplay.containing(appKitFrame: arrow, in: displays),
           MenuBarDisplay.containing(appKitFrame: frame, in: displays) != arrowDisplay {
            return "on another display than the arrow"
        }
        let towardHiddenSide = isLTR ? arrow.midX - frame.midX : frame.midX - arrow.midX
        guard towardHiddenSide > 0 else { return "not on the hidden side of the arrow" }
        return nil
    }

    var isAlwaysHiddenSeparatorPlaced: Bool {
        return MenuBarOrder.isItem(items?.alwaysHiddenItem, onHiddenSideOf: items?.toggleItem)
    }

    private func releaseAssertion() {
        temporaryAllow = nil
        // The restriction is gone, so the clock works on its own again.
        if heldClockClick != nil {
            heldClockClick = nil
            logClockNote(.noRestriction)
        }
        generation += 1
        inFlightHold = nil
        assertion?.invalidate()
        assertion = nil
        watchClock()
    }

    // A start expands the bar the way the arrow does (state, arrow, auto-hide),
    // without bringing Hidden Bar forward, and an expanded bar that still hides the always-hidden section shows it
    // too. A collapse in flight is left to land. Nothing else follows capture.
    private func captureActivityDidChange() {
        let isActive = captureActivity.isActive
        // Presentation mode reads the level at this moment and pauses at once.
        presentationInputsChanged()
        guard isActive != isCaptureActive else { return }
        isCaptureActive = isActive
        guard isActive, expandsWhenCaptureStarts() else { return }
        NSLog("NativeVisibility: a microphone or camera turned on; showing the whole menu bar once")
        if state == .collapsed {
            if let expandBar = expandBarForCapture { expandBar() } else { expand() }
        }
        if state == .expanded {
            revealAll()
        }
    }

    // Any held restriction, collapsed or expanded with the always-hidden section
    // hidden, stops the clock from opening Notification Center.
    private func watchClock() {
        clock.onClick = assertion == nil ? nil : { [weak self] location in
            self?.clockClicked(at: location)
        }
    }

    // Set by the controller to its own expand and collapse, so a clock click
    // changes the bar exactly as a click on the arrow does (state, arrow,
    // auto-collapse, activation policy). Without them the engine's own are used.
    var expandBar: (() -> Void)?
    var collapseBar: (() -> Void)?
    // The controller's expand for a microphone or camera turning on, which must
    // not take focus from the app that turned it on.
    var expandBarForCapture: (() -> Void)?
    // A collapse in flight ignores every other collapse, so one macOS never
    // answers (the section read or the restriction) would leave the arrow and
    // auto-collapse dead (#523, #524). Past this the engine gives up and shows
    // the bar; a healthy collapse takes a second or two.
    static let collapseTimeout: TimeInterval = 10
    var scheduleCollapseTimeout: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }
    private var collapseAttempt = 0

    // Leaves the bar as an activation failure does: nothing held, expanded. The
    // dropped generation makes a late answer invalidate itself.
    private func startCollapseTimeout(_ completion: @escaping (CollapseResult) -> Void) {
        collapseAttempt += 1
        let attempt = collapseAttempt
        scheduleCollapseTimeout(Self.collapseTimeout) { [weak self] in
            guard let self = self, attempt == self.collapseAttempt, self.state == .calibrating else { return }
            AppLog.publicLine("NativeVisibility: macOS did not answer the hide request; showing the whole menu bar")
            NSLog("NativeVisibility: macOS did not answer the hide request within \(Int(Self.collapseTimeout)) s; showing the whole menu bar")
            self.revealAll()
            self.state = .expanded
            completion(.unavailable)
        }
    }
    var clockNow: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var scheduleClockStep: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }

    private lazy var notificationCenter = NotificationCenterSession(
        now: { [weak self] in self?.clockNow() ?? 0 },
        after: { [weak self] in self?.scheduleClockStep($0, $1) },
        panelIsOpen: { [weak self] in self?.clock.isNotificationCenterOpen ?? false },
        press: { [weak self] in self?.pressClock(at: $0, mode: $1, finished: $2) ?? true },
        expand: { [weak self] in
            guard let self = self else { return }
            if let expandBar = self.expandBar { expandBar() } else { self.expand() }
        },
        collapse: { [weak self] in
            guard let self = self else { return }
            if let collapseBar = self.collapseBar { collapseBar() } else { self.collapse { _ in } }
        })

    func allowTemporarily(_ bundle: String, completion: @escaping (PaletteLift) -> Void) {
        // A collapse or an activation in flight would be cancelled by another.
        guard state != .calibrating else { return completion(.unavailable) }
        // Nothing held means nothing is hidden.
        guard assertion != nil else { return completion(.alreadyShown) }
        guard generation == assertionGeneration, visibility.isAvailable else { return completion(.unavailable) }
        // Presentation mode keeps its sensitive apps hidden, whatever asks.
        guard !isSensitiveWhilePresenting(bundle) else { return completion(.sensitive) }
        guard !assertionBundles.contains(bundle) else { return completion(.alreadyShown) }
        let before = assertionBundles
        activate(NativeHold(systemItems: assertionSystemItems, bundles: before + [bundle]), keepingHeldOnFailure: true) { [weak self] succeeded in
            guard let self = self else { return }
            if succeeded {
                self.temporaryAllow = (bundle, before)
                return completion(.lifted)
            }
            // The old list is still held, so nothing changed; if activate had to
            // release it, nothing is hidden any more.
            if self.assertion == nil { self.barOpenedAfterFailedHold() }
            completion(.unavailable)
        }
    }

    func endTemporaryAllow() {
        guard let allowed = temporaryAllow else { return }
        temporaryAllow = nil
        // An expand, a collapse or a section edit since replaced the restriction;
        // what it set stands.
        guard assertion != nil, generation == assertionGeneration, assertionBundles.contains(allowed.bundle) else { return }
        // What is wanted now, which also follows a presentation that started
        // while the app was allowed; the list held before is the fallback.
        let wanted = hold(whenBar: state, layout: layout)
            ?? NativeHold(systemItems: assertionSystemItems, bundles: allowed.before)
        activate(wanted) { _ in }
    }

    private func isSensitiveWhilePresenting(_ bundle: String) -> Bool {
        return holdsPresentationList && sensitiveApps().contains(bundle)
    }

    // Auto-collapse waits while Notification Center, opened from the clock, is open.
    var defersAutoCollapse: Bool {
        return notificationCenter.isActive
    }

    // The last read, plus apps an overflowing menu bar left out of it.
    var menuBarItemOwners: Set<String> {
        let read = layout?.sections.keys.map { $0 } ?? []
        let complete = lastCompleteLayout?.sections.keys.map { $0 } ?? []
        // Overflow allows other running apps too; observed owners and apps
        // reported by launch notifications can hold auto-hide for a popup.
        return Set(read + complete).intersection(sectionMemory.sections.keys).union(launchedSinceRead)
    }

    var hiddenSectionBundles: Set<String> {
        return Set(layout?.bundles(in: [.hidden]) ?? [])
    }

    // Set by the controller: the palette's reveal session also keeps a bar the user changed.
    var onUserChangedBar: (() -> Void)?

    func userChangedBar() {
        // The user's own expand or collapse ends the palette's lift: its app must
        // not ride along in every list after this (the session, which stops
        // restoring, never calls endTemporaryAllow).
        temporaryAllow = nil
        notificationCenter.userChangedBar()
        onUserChangedBar?()
    }

    // How long a click held back for a swap stays good (#604, #616).
    static let heldClockClickLifetime: TimeInterval = 2
    // The public line for a click that was held, dropped or replayed; tests replace it.
    var logClockNote: (ClockClickNote) -> Void = { AppLog.publicLine($0.line) }
    // The one click waiting for a swap to land, with when the user made it. A newer
    // click replaces it: two clicks on the clock are one wish to open the panel.
    private var heldClockClick: (location: CGPoint, madeAt: TimeInterval)?

    private func clockClicked(at location: CGPoint, madeAt: TimeInterval? = nil) {
        guard assertion != nil else { return logClockNote(.noRestriction) }
        // Presenting: no lift (a flash on the shared screen) and no expand (it
        // would show Notification Center to the room).
        guard !holdsPresentationList else { return logClockNote(.presenting) }
        // Not while an activation, a section read or a collapse's visibility
        // check is in flight: expanding or lifting now would cancel it, and a
        // cancelled collapse never reports back, leaving the bar stuck calibrating.
        // The click waits for it, then goes out (`replayHeldClockClick`).
        guard generation == assertionGeneration, state != .calibrating else {
            if madeAt == nil { logClockNote(.queuedDuringSwap) }
            heldClockClick = (location, madeAt ?? clockNow())
            return
        }
        NSLog("NativeVisibility: a click on the clock while \(state == .collapsed ? "collapsed; expanding" : "expanded")")
        notificationCenter.clockClicked(at: location, barCollapsed: state == .collapsed)
    }

    // After the swap's own completion has returned, so a replay that expands or
    // collapses the bar never runs inside the collapse that just finished.
    private func scheduleHeldClockClick() {
        guard heldClockClick != nil else { return }
        scheduleClockStep(0) { [weak self] in self?.replayHeldClockClick() }
    }

    private func replayHeldClockClick() {
        guard let held = heldClockClick else { return }
        // Another swap began meanwhile: it replays this one when it lands.
        guard generation == assertionGeneration, state != .calibrating else { return }
        heldClockClick = nil
        guard clockNow() - held.madeAt <= Self.heldClockClickLifetime else { return logClockNote(.expired) }
        logClockNote(.replayed)
        clockClicked(at: held.location, madeAt: held.madeAt)
    }

    // The longest the restriction may stay lifted for one press, whatever the
    // press does: the lift, the AX lookup and the panel timeout fit well inside.
    static let clockLiftHardCap: TimeInterval = 0.6
    var scheduleRestoreWatchdog: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }

    // Replays one click on the clock. Unrestricted (the bar was expanded), the
    // clock works and is simply pressed. A restriction still held, which only
    // the expanded bar with the always-hidden section hidden keeps, is lifted
    // just long enough for the press to land and then put back; the
    // always-hidden icons can show for that moment. False while an activation
    // is in flight (the one an expand starts, say): lifting would cancel it.
    private func pressClock(at location: CGPoint, mode: ClockPressMode,
                            finished: @escaping (ClockPressOutcome) -> Void) -> Bool {
        guard assertion != nil else {
            clock.press(at: location, mode: mode, restore: {}, finished: finished)
            return true
        }
        guard generation == assertionGeneration, state != .calibrating else { return false }
        NSLog("NativeVisibility: lifting the restriction for a click on the clock")
        #if DEBUG
        ClockFlashTimeline.mark(mode == .restoreAfterPress ? "liftRequested" : "retryLiftRequested")
        #endif
        let lifted = currentHold
        releaseAssertion()
        let generation = self.generation
        var restored = false
        let restore = { [weak self] in
            guard !restored else { return }
            restored = true
            // An expand or collapse meanwhile already applied what the user wants.
            guard let self = self, generation == self.generation else { return }
            #if DEBUG
            ClockFlashTimeline.mark("reapplyRequested")
            #endif
            // What is wanted now, not what was held: presentation mode may have
            // started while the restriction was lifted.
            guard let wanted = self.hold(whenBar: self.state, layout: self.layout) ?? lifted else { return }
            self.activate(wanted) { [weak self] succeeded in
                #if DEBUG
                ClockFlashTimeline.mark("reapplyEffective")
                #endif
                guard let self = self, !succeeded else { return }
                self.barOpenedAfterFailedHold()
            }
        }
        // Never leave the bar unrestricted, even if the press never reports back.
        scheduleRestoreWatchdog(Self.clockLiftHardCap) {
            #if DEBUG
            if !restored { ClockFlashTimeline.mark("watchdog") }
            #endif
            restore()
        }
        clock.press(at: location, mode: mode, restore: restore, finished: finished)
        return true
    }

    private func observeLaunches() {
        func app(_ note: Notification) -> NSRunningApplication? {
            return note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        }
        for center in [workspaceNotifications, agentLaunches].compactMap({ $0 }) {
            workspaceObservers += [
                (center, center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                    guard let app = app(note), let bundle = app.bundleIdentifier else { return }
                    self?.applicationLaunched(bundle, pid: app.processIdentifier, bundleURL: app.bundleURL)
                }),
                (center, center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                    app(note)?.bundleIdentifier.map { self?.applicationTerminated($0) }
                })
            ]
        }
    }

    // A held restriction allows only the apps it was given, so an app that
    // starts meanwhile would be hidden wherever macOS puts its icon (new icons,
    // login items that start after Hidden Bar, an app quit at the last read).
    // It gets the section it was last read in, or visible if it never was.
    // An app the last read listed keeps that section.
    //
    // `pid` and `bundleURL` come from the launch notification. An XPC service or
    // an extension cannot own a status item (the inventory skips them too), so it
    // changes nothing. A known pid lets an app nothing knows yet be read alone.
    func applicationLaunched(_ bundle: String, pid: pid_t? = nil, bundleURL: URL? = nil) {
        guard bundle != ownBundleIdentifier,
              !MenuBarLayoutResolver.systemItemOwners.contains(bundle) else { return }
        if let bundleURL, !AccessibilityMenuBarInventory.mayOwnStatusItems(bundleURL: bundleURL, bundleIdentifier: bundle) {
            return
        }
        let isNew = layout?.sections[bundle] == nil && !isRemembered(bundle)
        launchedSinceRead.insert(bundle)
        if isNew, let pid { scheduleLaunchReads(of: bundle, pid: pid) }
        guard var layout = layout, layout.sections[bundle] == nil else { return }
        layout.sections[bundle] = rememberedSection(of: bundle)
        self.layout = layout
        reconcileHold()
    }

    // Whether a section is saved for the app: its pinned one with the beta on,
    // else where it was last read.
    private func isRemembered(_ bundle: String) -> Bool {
        return (pinsSections() ? pinnedSections.sections[bundle] : sectionMemory.sections[bundle]) != nil
    }

    // The section of an app no read lists yet: its pinned one with the beta on,
    // else where it was last read; visible when neither knows it.
    private func rememberedSection(of bundle: String) -> MenuBarSection {
        if pinsSections() {
            return pinnedSections.sections[bundle] ?? PinnedSectionResolver.newAppSection
        }
        return sectionMemory.sections[bundle] ?? .visible
    }

    // A running app the read did not list, although Hidden Bar knows its section
    // (pinned, or where it was last read), keeps that section. An app is left
    // out of a read when its items are not in Accessibility at that moment: the
    // menu bar auto-hidden, or the app's icon not back yet after a launch or a
    // relaunch of Hidden Bar. Without this it was out of the allow list until
    // the next read, which an always-hidden section held on expand never
    // allows: the arrow showed nothing. Apps Hidden Bar never saw are left
    // out, as before. Returns the bundles filled in.
    @discardableResult
    private func fillRunningAppsTheReadMissed(_ layout: inout MenuBarLayout) -> [String] {
        let known = pinsSections() ? pinnedSections.sections : sectionMemory.sections
        var filled: [String] = []
        for bundle in runningBundleIdentifiers() where layout.sections[bundle] == nil
            && bundle != ownBundleIdentifier
            && !MenuBarLayoutResolver.systemItemOwners.contains(bundle) {
            guard let section = known[bundle] else { continue }
            layout.sections[bundle] = section
            filled.append(bundle)
        }
        return filled.sorted()
    }

    // Preferences changed the pinned sections: apply them to the held
    // restriction at once. A collapse or expand in flight applies them when it
    // lands. Apps no read listed yet keep the section they were given.
    // A ⌘-drag in the menu bar just ended, so the bar is on screen even when
    // macOS auto-hides it. Pinned sections only: without them every collapse
    // reads the positions anyway.
    // - Nothing held: a full read, cached for the next collapse, which keeps it
    //   when that collapse finds the menu bar hidden.
    // - A restriction held (collapsed, or expanded with the always-hidden
    //   section hidden): the apps it hides report stale frames, so only the
    //   apps it shows are read. Those sit where the user just put them, left or
    //   right of the arrow; the always-hidden separator is out of the bar then,
    //   so that section is changed by Option-click and a drag, or in Settings.
    func menuBarRearranged() {
        guard pinsSections(), inventory.isAuthorized, state != .calibrating,
              inFlightHold == nil, !holdsPresentationList else { return }
        guard assertion != nil else {
            guard state == .expanded else { return }
            return withLayout { _ in }
        }
        guard generation == assertionGeneration,
              let arrow = items?.toggleItem, let boundary = itemFrame(arrow),
              Self.isPlaced(arrow: boundary, displays: displays()) else { return }
        // An app the palette lifted shows only for now, wherever macOS put it.
        let shown = Set(assertionBundles).subtracting(temporaryAllow.map { [$0.bundle] } ?? [])
        let generation = self.generation
        inventory.snapshot { [weak self] inventory in
            guard let self = self, generation == self.generation, self.assertion != nil,
                  Set(self.assertionBundles).isSuperset(of: shown) else { return }
            guard !self.inventory.menuBarWasHiddenAtLastSnapshot else {
                NSLog("NativeVisibility: the menu bar was hidden when the drag was read; sections unchanged")
                return
            }
            let read = MenuBarLayoutResolver.resolve(inventory: inventory,
                                                     separatorFrame: boundary,
                                                     alwaysHiddenSeparatorFrame: nil,
                                                     displays: self.displays(),
                                                     isLTR: self.isLTR(),
                                                     excludingBundle: self.ownBundleIdentifier)
            let positions = read.sections.filter { shown.contains($0.key) }
            guard !positions.isEmpty else { return }
            var observed = self.sectionMemory.sections
            var table = self.pinnedSections.sections
            let before = table
            // Read with the always-hidden separator out of the bar.
            _ = PinnedSectionResolver.resolve(read: positions,
                                              launchedSinceRead: self.launchedSinceRead,
                                              ignoringDrags: self.ignoredDrags(),
                                              knowsAlwaysHidden: !self.alwaysHiddenEnabled,
                                              newAppSection: self.newAppSection(),
                                              observed: &observed, table: &table)
            self.sectionMemory.sections = observed
            let newlyHidden = self.newAppsHidden(before: before, after: table)
            self.launchedSinceRead.subtract(positions.keys)
            let changed = table.filter { before[$0.key] != $0.value }
            guard !changed.isEmpty else { return }
            NSLog("NativeVisibility: a ⌘-drag moved \(changed.keys.sorted().map { "\($0) to \(table[$0]!)" })")
            self.pinnedSections.sections = table
            newlyHidden.forEach { self.onNewAppHidden?($0) }
            self.pinnedSectionsDidChange()
            // Settings › Icons and the catalog follow the table; the controller,
            // which passes this notification on to the engine, skips its own.
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: self)
        }
    }

    func pinnedSectionsDidChange() {
        guard pinsSections() else { return }
        let table = pinnedSections.sections
        // An app removed from the table must not come back through an earlier
        // read: an overflowing read borrows from the last complete one, and the
        // resolver would add the app to the table again. A launched app stays.
        let listed = { [launchedSinceRead] (bundle: String) in table[bundle] != nil || launchedSinceRead.contains(bundle) }
        if var complete = lastCompleteLayout {
            complete.sections = complete.sections.filter { listed($0.key) }
            lastCompleteLayout = complete
        }
        guard var layout = layout else { return }
        layout.sections = layout.sections.filter { listed($0.key) }
        for bundle in layout.sections.keys {
            if let pinned = table[bundle] { layout.sections[bundle] = pinned }
        }
        self.layout = layout
        NSLog("NativeVisibility: pinned sections changed; visible \(layout.bundles(in: [.visible])), hidden \(layout.bundles(in: [.hidden])), always hidden \(layout.bundles(in: [.alwaysHidden]))")
        switch state {
        case .collapsed:
            reconcileHold()
        case .expanded:
            applyExpandedPresentation()
        case .calibrating, .unavailable:
            break
        }
    }

    func applicationTerminated(_ bundle: String) {
        launchedSinceRead.remove(bundle)
        launchReads[bundle] = nil
    }

    private func scheduleLaunchReads(of bundle: String, pid: pid_t) {
        guard inventory.isAuthorized else { return }
        // A relaunch starts the wait again, for its new process.
        launchReads[bundle] = LaunchWait(pid: pid, waited: 0)
        scheduleLaunchTick()
    }

    // One timer for every app waited for; none while nothing is.
    private func scheduleLaunchTick() {
        guard !launchTickPending, !launchReads.isEmpty else { return }
        let early = launchReads.values.contains { $0.waited < Self.launchReadFastPeriod }
        let interval = early ? Self.launchReadInterval : Self.launchReadLateInterval
        launchTickPending = true
        scheduleLaunchRead(interval) { [weak self] in
            guard let self = self else { return }
            self.launchTickPending = false
            self.launchTick(after: interval)
        }
    }

    private func launchTick(after interval: TimeInterval) {
        // Every wait counts, also one spent without a read.
        for bundle in Array(launchReads.keys) {
            launchReads[bundle]?.waited += interval
        }
        let lapsed = launchReads.filter { $0.value.waited > Self.launchReadLimit }.keys.sorted()
        if !lapsed.isEmpty {
            lapsed.forEach { launchReads[$0] = nil }
            NSLog("NativeVisibility: no status item found for \(lapsed.count) launched app(s) within \(Int(Self.launchReadLimit)) s; the next collapse reads them")
        }
        // A whole read placed it meanwhile.
        launchReads = launchReads.filter { !isRemembered($0.key) }
        guard !launchReads.isEmpty else { return }
        // Nothing held (the next collapse reads every app), a swap, collapse or
        // presentation in flight, or a bar that is not placed: wait for the next
        // tick rather than give up.
        guard assertion != nil, state != .calibrating, inFlightHold == nil, generation == assertionGeneration,
              !holdsPresentationList, inventory.isAuthorized,
              let arrow = items?.toggleItem, let boundary = itemFrame(arrow),
              Self.isPlaced(arrow: boundary, displays: displays()) else {
            return scheduleLaunchTick()
        }
        let waiting = launchReads
        // The read in flight holds the next tick back.
        launchTickPending = true
        inventory.snapshot(pids: waiting.values.map(\.pid)) { [weak self] found in
            guard let self = self else { return }
            self.launchTickPending = false
            for (bundle, wait) in waiting.sorted(by: { $0.key < $1.key }) {
                // Quit or relaunched meanwhile.
                guard self.launchReads[bundle]?.pid == wait.pid else { continue }
                let ours = (found[wait.pid] ?? []).filter { $0.bundleIdentifier == bundle }
                guard !ours.isEmpty, self.assertion != nil else { continue }
                self.launchReads[bundle] = nil
                self.launchRead(bundle, items: ours, boundary: boundary)
            }
            self.scheduleLaunchTick()
        }
    }

    // Launched apps a read just gave their first pinned section, when that one
    // hides them: the Settings default for new icons said Hide It.
    private func newAppsHidden(before: [String: MenuBarSection], after table: [String: MenuBarSection]) -> [String] {
        return table.filter { before[$0.key] == nil && $0.value != .visible && launchedSinceRead.contains($0.key) }
            .keys.sorted()
    }

    private func reportNewAppsHidden(before: [String: MenuBarSection], after table: [String: MenuBarSection]) {
        newAppsHidden(before: before, after: table).forEach { onNewAppHidden?($0) }
    }

    // Takes in the items one launched app showed. Its position says little: macOS
    // puts a new icon far left, and an app the restriction hides reports a stale
    // one. With pinned sections the position only feeds the resolver, which keeps
    // a start from counting as a drag (`launchedSinceRead`) and gives a new app
    // the section new apps get. Without them nothing places an app by position
    // before the next whole read, so it keeps the section it had and stays shown.
    // Settings › Icons and the catalog hear of it either way.
    private func launchRead(_ bundle: String, items found: [MenuBarInventoryItem], boundary: CGRect) {
        var section = rememberedSection(of: bundle)
        var tableChanged = false
        if pinsSections() {
            var read: [String: MenuBarSection] = [bundle: section]
            // Only an app the held list allows reports a fresh position.
            if assertionBundles.contains(bundle) {
                let resolved = MenuBarLayoutResolver.resolve(inventory: found, separatorFrame: boundary,
                                                             alwaysHiddenSeparatorFrame: nil, displays: displays(),
                                                             isLTR: isLTR(), excludingBundle: ownBundleIdentifier)
                read = resolved.sections.isEmpty ? read : resolved.sections
            }
            var observed = sectionMemory.sections
            var table = pinnedSections.sections
            let before = table
            // Read with the always-hidden separator out of the bar.
            section = PinnedSectionResolver.resolve(read: read, launchedSinceRead: launchedSinceRead,
                                                    ignoringDrags: ignoredDrags(),
                                                    knowsAlwaysHidden: !alwaysHiddenEnabled,
                                                    newAppSection: newAppSection(),
                                                    observed: &observed, table: &table)[bundle] ?? section
            sectionMemory.sections = observed
            pinnedSections.sections = table
            tableChanged = table != before
            reportNewAppsHidden(before: before, after: table)
        }
        var merged = layout ?? MenuBarLayout(sections: [:])
        merged.sections[bundle] = section
        layout = merged
        NSLog("NativeVisibility: a launched app showed its status item while a restriction is held; it is \(section)")
        onLaunchRead?(MenuBarLayout(sections: [bundle: section]), found)
        if tableChanged {
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: self)
        }
        reconcileHold()
    }

    // Swaps the held restriction for the one wanted now: it also allows apps
    // placed since it was activated, and follows presentation mode and the
    // sensitive apps. Not while anything is in flight; the collapse or expand
    // that lands calls this again. Every re-activation comes through here, so
    // the list is always computed from the current state, never from the event.
    //
    // Presentation mode supersedes an activation in flight (a swap is safe to
    // replace: the older list is invalidated when it lands); a launch waits.
    private func reconcileHold(superseding: Bool = false) {
        guard assertion != nil, state != .calibrating else { return }
        guard superseding || generation == assertionGeneration else { return }
        // An expanded bar holds a restriction only for the always-hidden section.
        if state == .expanded, pauseBlocker(in: layout) != nil {
            return revealAll()
        }
        guard let wanted = hold(whenBar: state, layout: layout), wanted != (inFlightHold ?? currentHold) else { return }
        NSLog("NativeVisibility: holding \(wanted.bundles.count) apps (was \(assertionBundles.count)); newly allowed \(Set(wanted.bundles).subtracting(assertionBundles).sorted())")
        activate(wanted, keepingHeldOnFailure: true) { [weak self] succeeded in
            guard let self = self else { return }
            guard !succeeded else {
                // What is wanted may have changed while this was in flight.
                return self.reconcileHold()
            }
            // Kept: the apps already held stay hidden, and the next launch tries again.
            if self.assertion == nil { self.barOpenedAfterFailedHold() }
        }
    }

    // A re-activation failed and nothing is held, so the whole bar shows. The
    // controller hears it as an expand (arrow, auto-hide timer and its retry
    // budget); changing the state alone would leave a collapsed arrow and no timer.
    private func barOpenedAfterFailedHold() {
        if state == .collapsed {
            if let notify = expandBarForCapture ?? expandBar { notify() } else { expand() }
        }
        state = isHidingBlockedByOS ? .unavailable : .expanded
        setSeparatorsVisible(true)
    }

    // What a hold in progress or one that has just landed may still owe
    // presentation mode: paused means the bar must not stay collapsed.
    private func settleHold() {
        if presentation.isOn, currentPhase() == .paused, state == .collapsed {
            return liftForCapture()
        }
        reconcileHold()
    }

    var currentHold: NativeHold? {
        return assertion == nil ? nil : NativeHold(systemItems: assertionSystemItems, bundles: assertionBundles)
    }

    // The one place that says what a restriction allows, besides Hidden Bar
    // itself. nil: nothing to hold (no layout read yet, or nothing settled).
    //
    // The app the palette lets show for its open session stays in the list through
    // every re-activation (a launch, a presentation starting), unless it is a
    // sensitive app while presenting.
    private func hold(whenBar bar: MenuBarEngineState, layout: MenuBarLayout?) -> NativeHold? {
        guard let base = baseHold(whenBar: bar, layout: layout) else { return nil }
        guard let allowed = temporaryAllow, !isSensitiveWhilePresenting(allowed.bundle),
              !base.bundles.contains(allowed.bundle) else { return base }
        return NativeHold(systemItems: base.systemItems, bundles: base.bundles + [allowed.bundle])
    }

    private func baseHold(whenBar bar: MenuBarEngineState, layout: MenuBarLayout?) -> NativeHold? {
        let presenting = holdsPresentationList
        switch bar {
        case .collapsed:
            if presenting {
                return NativeHold(systemItems: Self.presentationSystemItems, bundles: [])
            }
            return layout.map { NativeHold(systemItems: Self.systemItemsToKeep, bundles: $0.bundles(in: [.visible])) }
        case .expanded:
            let shown = layout?.bundles(in: [.visible, .hidden])
            if presenting {
                // The sensitive apps stay hidden, also when the user put one in
                // the visible section.
                let sensitive = sensitiveApps()
                guard let shown = shown else { return NativeHold(systemItems: Self.presentationSystemItems, bundles: []) }
                return NativeHold(systemItems: Self.presentationSystemItems, bundles: shown.filter { !sensitive.contains($0) })
            }
            return shown.map { NativeHold(systemItems: Self.systemItemsToKeep, bundles: $0) }
        case .calibrating, .unavailable:
            return nil
        }
    }

    // MARK: - Presentation mode

    // Starts and stops come from the user (shortcut, arrow menu, capsule), the
    // mirror trigger from the display notice, and the pause from the capture
    // monitor. Each only records its input; the phase decides the rest.
    var isPresentationOn: Bool { return presentation.isOn }
    var presentationCause: PresentationCause? { return presentation.cause }

    func startPresentation() {
        presentation.startManually()
        presentationInputsChanged()
    }

    func stopPresentation() {
        presentation.stop()
        presentationInputsChanged()
    }

    // "Hide again" on the paused capsule: the camera or microphone is still on and
    // the user wants the list held anyway. A later capture start pauses again.
    func resumePresentationHiding() {
        guard presentation.isOn, currentPhase() == .paused else { return }
        resumePresentationHiding(collapsing: true)
    }

    private func resumePresentationHiding(collapsing: Bool) {
        presentation.resumeHiding()
        if collapsing {
            presentationInputsChanged()
        } else {
            notePhaseChange()
        }
    }

    func presentationMirrorChanged(_ mirror: PresentationMirror?) {
        guard mirror != presentation.mirror else { return }
        presentation.mirrorChanged(mirror)
        presentationInputsChanged()
    }

    // The sensitive set changed in Preferences: apply it to the held list.
    func sensitiveAppsDidChange() {
        // Only a presentation holds a list that depends on them; every other
        // preference change reaches this too and must leave the hold alone.
        guard holdsPresentationList else { return }
        reconcileHold(superseding: true)
    }

    // The phase, with the capture level read at this moment.
    func currentPhase() -> PresentationPhase {
        // Off is the common case: read the monitor only while a mode is on.
        // The pause follows the same switch as the main bar (1.12): "show the whole
        // bar when a camera or microphone turns on". Off, it never pauses.
        return presentation.resolve(captureActive: presentation.isOn && captureActivity.isActive,
                                    pausesForCapture: expandsWhenCaptureStarts(), now: clockNow())
    }

    // Presenting and still trying to hide (also after a refusal, so the next
    // collapse tries the strict list again).
    private var holdsPresentationList: Bool {
        let phase = currentPhase()
        return phase == .presenting || phase == .couldNotHide
    }

    // Apps a restriction held now keeps hidden although Hidden Bar knows them.
    var presentationHiddenBundles: [String] {
        guard assertion != nil, let layout = layout else { return [] }
        return layout.sections.keys.filter { !assertionBundles.contains($0) }.sorted()
    }

    private func presentationInputsChanged() {
        let previous = seenPhase
        // Reads the capture level first: the resume wait counts from it.
        let phase = currentPhase()
        scheduleResumeCheck()
        guard phase != previous else { return }
        seenPhase = phase
        NSLog("NativeVisibility: presentation mode \(previous) -> \(phase)")
        onPresentationChange?(phase)
        switch phase {
        case .paused:
            liftForCapture()
        case .presenting, .couldNotHide:
            // On, or on again after a pause: the bar goes back to hidden.
            if state == .collapsed {
                reconcileHold(superseding: true)
            } else if state == .expanded || state == .unavailable {
                if let collapseBar = collapseBar { collapseBar() } else { collapse { _ in } }
            }
        case .off:
            if state == .expanded {
                hidesAlwaysHiddenSection ? reconcileHold(superseding: true) : revealAll()
            } else if state == .collapsed, hold(whenBar: .collapsed, layout: layout) == nil {
                // No read to take the normal list from: show the bar rather than
                // leave the strict list held with the mode off.
                if let expandBar = expandBar { expandBar() } else { expand() }
            } else {
                reconcileHold(superseding: true)
            }
        }
    }

    // A microphone or camera turned on: the restriction hides the capsule naming
    // the app that uses it, so it is lifted once.
    private func liftForCapture() {
        NSLog("NativeVisibility: presentation mode paused: a microphone or camera is on; showing the whole menu bar")
        if state == .collapsed {
            if let expandBar = expandBarForCapture { expandBar() } else { expand() }
        }
        if state == .expanded {
            revealAll()
        }
    }

    // Capture goes quiet before the resume delay ends, so no event follows it.
    private func scheduleResumeCheck() {
        guard let wait = presentation.resumeWait(now: clockNow()) else { return }
        scheduleClockStep(wait + 0.05) { [weak self] in
            self?.presentationInputsChanged()
        }
    }

    // A hold that was meant to hide everything did not land: icons are showing,
    // and the capsule must say so instead of "Presenting".
    private func presentationHideFailed() {
        guard holdsPresentationList else { return }
        presentation.hideDidFail()
        notePhaseChange()
    }

    private func collapseFinished(_ result: CollapseResult) {
        guard presentation.isOn else { return }
        switch result {
        case .collapsed, .collapsedNothingHidden:
            presentation.hideDidSucceed()
        case .unavailable, .refused:
            if holdsPresentationList { presentation.hideDidFail() }
        }
        notePhaseChange()
    }

    private func notePhaseChange() {
        let phase = currentPhase()
        guard phase != seenPhase else { return }
        seenPhase = phase
        onPresentationChange?(phase)
    }

    // No Accessibility, so no layout: the strict list needs only Hidden Bar's own
    // bundle, so a presentation still hides.
    private func holdPresentationListUnread(_ completion: @escaping (CollapseResult) -> Void) {
        guard let wanted = hold(whenBar: .collapsed, layout: nil) else { return completion(.unavailable) }
        state = .calibrating
        startCollapseTimeout(completion)
        activate(wanted) { [weak self] succeeded in
            guard let self = self else { return }
            if !succeeded, self.isHidingBlockedByOS { return completion(.refused(.macOSBlocksHiding)) }
            self.state = succeeded ? .collapsed : .expanded
            if succeeded { self.setSeparatorsVisible(false) }
            completion(succeeded ? .collapsed : .unavailable)
        }
    }

    // Logged when the reason changes, so a retried collapse does not spam.
    // `line` is the public line (static, so no user data); `detail`, when the
    // reason carries data such as a path or app names, stays in the private line.
    private func logUnavailableOnce(_ line: StaticString, detail: String? = nil) {
        let reason = detail ?? "\(line)"
        guard reason != lastUnavailableReason else { return }
        lastUnavailableReason = reason
        AppLog.publicLine(line)
        if let detail {
            NSLog("NativeVisibility: hiding unavailable: \(detail)")
        }
    }

    // Checks whether macOS hid a system extra the allow-list could only try to
    // keep, and remembers the ones it did. By default the bar stays collapsed
    // and the check only feeds the Preferences note. With the opt-in, the
    // restriction is dropped and later collapses keep the bar whole while such an
    // extra is right of the arrow, instead of flashing it hidden.
    // `completion` also names the extras macOS hid when it fails open for them.
    private func checkStillShown(_ expected: [String], completion: @escaping (Bool, [String]) -> Void) {
        let unchecked = expected.filter { !unkeepableSystemItems.contains($0) }
        guard !unchecked.isEmpty else { return completion(true, []) }
        let pauses = pausesHidingForUnkeepableItems()
        if !pauses {
            completion(true, [])
        }
        let generation = self.generation
        scheduleVisibilityCheck { [weak self] in
            guard let self = self, generation == self.generation else { return }
            self.inventory.snapshot { [weak self] inventory in
                guard let self = self, generation == self.generation else { return }
                let missing = MenuBarLayoutResolver.missingSystemItems(unchecked, in: inventory)
                if !missing.isEmpty {
                    self.rememberUnkeepable(missing)
                }
                guard pauses else {
                    if !missing.isEmpty {
                        NSLog("NativeVisibility: macOS also hides \(missing) although they sit right of the arrow")
                    }
                    return
                }
                guard missing.isEmpty else {
                    NSLog("NativeVisibility: macOS hid \(missing) although they sit right of the arrow; keeping the bar whole while they are there")
                    self.releaseAssertion()
                    return completion(false, missing)
                }
                completion(true, [])
            }
        }
    }

    // What Preferences shows as "macOS 27 also hides".
    static private(set) var knownUnkeepableSystemItems: [String] = []
    // Same, for apps run from outside an Applications folder, by name.
    static private(set) var knownUnkeepableApps: [String] = []

    private func rememberUnkeepable(_ identifiers: [String]) {
        unkeepableSystemItems.formUnion(identifiers)
        Self.knownUnkeepableSystemItems = unkeepableSystemItems.sorted()
        NotificationCenter.default.post(name: .unkeepableSystemItemsChanged, object: nil)
    }

    // "com.apple.menuextra.now-playing" -> "Now Playing".
    static func displayName(ofSystemItem identifier: String) -> String {
        // "live-activity-pill-com.apple.ClockAngel": the app part is not a name to show.
        if identifier.hasPrefix("live-activity-pill") { return "Live Activity" }
        let known = ["focusmode": "Focus", "now-playing": "Now Playing", "user": "User",
                     "siri": "Siri", "stagemanager": "Stage Manager", "timemachine": "Time Machine"]
        let name = identifier.components(separatedBy: ".").last ?? identifier
        return known[name] ?? name.replacingOccurrences(of: "-", with: " ").capitalized
    }
}

// NSWorkspace posts didLaunch/didTerminateApplication only for apps with a
// Dock icon, and most menu-bar apps are agents (LSUIElement) it skips. Watching
// runningApplications sees every app; this posts the agents' starts and quits
// as those same notifications. Apps with a Dock icon are left to NSWorkspace,
// so no start is reported twice or out of order.
final class AgentLaunchNotifications: NotificationCenter, @unchecked Sendable {
    private var observation: NSKeyValueObservation?

    init(workspace: NSWorkspace = .shared, isActive: @escaping () -> Bool) {
        super.init()
        observation = workspace.observe(\.runningApplications, options: [.old, .new]) { [weak self] _, change in
            guard let self = self, isActive() else { return }
            let notes = Self.notifications(kind: change.kind, inserted: change.newValue ?? [], removed: change.oldValue ?? [],
                                           isAgent: {
                                               Self.reports(activationPolicy: $0.activationPolicy, bundleURL: $0.bundleURL,
                                                            bundleIdentifier: $0.bundleIdentifier)
                                           })
            DispatchQueue.main.async {
                for (name, app) in notes {
                    self.post(name: name, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: app])
                }
            }
        }
    }

    // Reported with or without pinned sections: without them, the launch
    // handling for apps that start while collapsed (#446) misses every agent.
    static func isActive(pinnedSectionsEnabled: Bool) -> Bool {
        return true
    }

    // An agent that can own a status item. XPC services and extensions (WebKit
    // helpers, widgets) start by the dozen and own none; the inventory skips
    // them, and reporting them swapped the held list and read the bar for nothing
    // (#604, #618). Same test as the inventory's, so the two never disagree.
    static func reports(activationPolicy: NSApplication.ActivationPolicy, bundleURL: URL?, bundleIdentifier: String?) -> Bool {
        return activationPolicy != .regular
            && AccessibilityMenuBarInventory.mayOwnStatusItems(bundleURL: bundleURL, bundleIdentifier: bundleIdentifier)
    }

    static func notifications<App>(kind: NSKeyValueChange, inserted: [App], removed: [App],
                                   isAgent: (App) -> Bool) -> [(Notification.Name, App)] {
        switch kind {
        case .insertion:
            return inserted.filter(isAgent).map { (NSWorkspace.didLaunchApplicationNotification, $0) }
        case .removal:
            return removed.filter(isAgent).map { (NSWorkspace.didTerminateApplicationNotification, $0) }
        default:
            return []
        }
    }
}

extension Notification.Name {
    // Posted on the main queue when NativeVisibilityEngine.knownUnkeepableSystemItems changes.
    static let unkeepableSystemItemsChanged = Notification.Name("unkeepableSystemItemsChanged")
    // Posted on the main queue once macOS refuses the restriction for good.
    static let visibilityBlockedByOSChanged = Notification.Name("visibilityBlockedByOSChanged")
}

#if DEBUG
// Test hooks (Debug builds only); see StatusBarController's debug extension.
extension NativeVisibilityEngine {
    // Section boundaries to use instead of the items' real positions, so a
    // harness can place sections without ⌘-dragging anything.
    static var debugBoundaryX: CGFloat?
    static var debugAlwaysHiddenX: CGFloat?
    static var debugChecksInstallLocation = false
    // Tests clear the process-wide latch Settings reads.
    static func debugResetHidingBlockedByOS() { hidingBlockedByOS = false }

    var debugState: [String: Any] {
        var sections: [String: String] = [:]
        layout?.sections.forEach { sections[$0.key] = String(describing: $0.value) }
        return [
            "assertionHeld": assertion != nil,
            "allowedBundles": assertion == nil ? [] : assertionBundles,
            "sections": sections,
            "clockWatched": clock.onClick != nil,
            "captureActive": captureActivity.isActive,
            "unprovenVisibleSystemItems": layout?.unprovenVisibleSystemItems ?? [],
            "unnameableVisibleItems": layout?.unnameableVisibleItems ?? [],
            "unkeepableSystemItems": unkeepableSystemItems.sorted(),
            "pausesHidingForUnkeepableItems": pausesHidingForUnkeepableItems(),
            "lastUnavailableReason": lastUnavailableReason ?? NSNull(),
            "displays": displays().map { NSStringFromRect($0.appKitFrame) },
            "debugBoundaryX": Self.debugBoundaryX.map { Double($0) } ?? NSNull(),
            "debugAlwaysHiddenX": Self.debugAlwaysHiddenX.map { Double($0) } ?? NSNull(),
            "clockTimeline": ClockFlashTimeline.snapshot,
            "notificationCenterSession": ["active": notificationCenter.isActive,
                                          "expandedBar": notificationCenter.expandedBar],
            "temporaryAllow": temporaryAllow?.bundle ?? NSNull(),
            "pinsSections": pinsSections(),
            "pinnedSections": pinnedSections.sections.mapValues { String(describing: $0) },
            "observedSections": sectionMemory.sections.mapValues { String(describing: $0) },
            "ignoredDrags": ignoredDrags().sorted(),
            "launchedSinceRead": launchedSinceRead.sorted(),
            "presentationPhase": String(describing: seenPhase),
            "presentationOn": presentation.isOn,
            "presentationCause": presentation.cause.map { String(describing: $0) } ?? NSNull(),
            "allowedSystemItemCount": assertion == nil ? 0 : assertionSystemItems.count
        ]
    }

    // Runs the clock-click handler the global mouse monitor would run, with the
    // replayed press posted to MenuBarAgent's process instead of the HID stream.
    func debugClockClicked(at location: CGPoint, postingTo pid: pid_t, pressingWithAX: Bool = false) {
        SystemMenuBarClock.debugPostToPid = pid
        SystemMenuBarClock.debugPressWithAX = pressingWithAX
        clock.onClick?(location)
    }
}
#endif
