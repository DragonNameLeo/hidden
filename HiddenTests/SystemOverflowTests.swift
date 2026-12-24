import XCTest
@testable import Hidden_Bar

#if HIDDENBAR_NATIVE_VISIBILITY

/// Contract: on macOS 27 the system « button (MenuBarAgent) swallows status items
/// that do not fit, and there is one « per display. These tests pin how the
/// buttons are found, converted to Cocoa coordinates, and when an item counts as
/// swallowed, using the signals and the two-display layout measured on 27.2,
/// and which « a double press opens: only a closed one under the menu bar in
/// use, at most once per request.
/// Mock boundary: fake tree nodes stand in for live Accessibility and count
/// AXPress calls; the check is a pure function over caller-supplied frames and flags.
final class SystemOverflowTests: XCTestCase {

    private final class FakeNode: SystemOverflowNode {
        let identifier: String?
        let frame: CGRect?
        let children: [SystemOverflowNode]
        // openWhenShown presses on the main queue; tests wait on onPress and
        // read `presses` after that wait.
        var presses = 0
        var onPress: (() -> Void)?
        // What AXPress returns: false stands for MenuBarAgent refusing it.
        let pressResult: Bool

        init(identifier: String? = nil, frame: CGRect? = nil, children: [SystemOverflowNode] = [], pressResult: Bool = true) {
            self.identifier = identifier
            self.frame = frame
            self.children = children
            self.pressResult = pressResult
        }

        func press() -> Bool {
            presses += 1
            onPress?()
            return pressResult
        }
    }

    private static let closed = "menu-bar-overflow-indicator"
    private static let open = "menu-bar-overflow-indicator-expanded"

    // Main display, plus a portrait display to its right whose top sits above the main one.
    private let main = CGRect(x: 0, y: 0, width: 1600, height: 900)
    private let portrait = CGRect(x: 1600, y: -342, width: 900, height: 1600)
    private let primaryMaxY: CGFloat = 900

    // Accessibility frames (top-left origin, global).
    private let portraitAXFrame = CGRect(x: 2207.5, y: -357, width: 18, height: 27)
    private let mainAXFrame = CGRect(x: 640, y: 0, width: 18, height: 24)

    private var portraitButton: SystemOverflowButton {
        SystemOverflowButton(state: .closed, frame: CGRect(x: 2207.5, y: 1230, width: 18, height: 27))
    }
    private var mainButton: SystemOverflowButton {
        SystemOverflowButton(state: .closed, frame: CGRect(x: 640, y: 876, width: 18, height: 24))
    }

    // MARK: identifier to state

    func test_identifierMapsToState() {
        XCTAssertEqual(SystemOverflowMatcher.state(forIdentifier: "menu-bar-overflow-indicator"), .closed)
        XCTAssertEqual(SystemOverflowMatcher.state(forIdentifier: "menu-bar-overflow-indicator-expanded"), .open)
        XCTAssertEqual(SystemOverflowMatcher.state(forIdentifier: "menu-bar-overflow-indicator-other"), .absent)
        XCTAssertEqual(SystemOverflowMatcher.state(forIdentifier: nil), .absent)
    }

    // MARK: tree search

    func test_findAllReturnsOneButtonPerDisplay() {
        let tree = FakeNode(children: [
            FakeNode(identifier: "unrelated"),
            FakeNode(children: [FakeNode(children: [FakeNode(identifier: Self.closed, frame: portraitAXFrame)])]),
            FakeNode(children: [FakeNode(identifier: "menu-bar-overflow-indicator-expanded", frame: mainAXFrame)])
        ])
        let found = SystemOverflowMatcher.findAll(in: tree)
        XCTAssertEqual(found.map { $0.state }, [.closed, .open])
        XCTAssertEqual(found.map { $0.node.frame }, [portraitAXFrame, mainAXFrame])
    }

    func test_buttonReachableThroughTwoParentsIsReturnedOnce() {
        let button = FakeNode(identifier: Self.closed, frame: portraitAXFrame)
        let tree = FakeNode(children: [FakeNode(children: [button]), FakeNode(children: [FakeNode(children: [button])])])
        XCTAssertEqual(SystemOverflowMatcher.findAll(in: tree).count, 2)
        XCTAssertEqual(SystemOverflowMatcher.findUnique(in: tree).count, 1)
        XCTAssertEqual(SystemOverflowIndicator(root: { tree }, primaryScreenMaxY: { 900 }).buttons, [portraitButton])
    }

    func test_buttonsOnDifferentDisplaysAreKept() {
        let tree = FakeNode(children: [FakeNode(identifier: Self.closed, frame: portraitAXFrame),
                                       FakeNode(identifier: Self.closed, frame: mainAXFrame)])
        XCTAssertEqual(SystemOverflowMatcher.findUnique(in: tree).count, 2)
    }

    func test_noButtonMeansAbsent() {
        let tree = FakeNode(children: [FakeNode(identifier: "AXMenuBarItem"), FakeNode()])
        XCTAssertTrue(SystemOverflowMatcher.findAll(in: tree).isEmpty)
        XCTAssertEqual(SystemOverflowIndicator(root: { tree }).state, .absent)
        XCTAssertTrue(SystemOverflowIndicator(root: { nil }).buttons.isEmpty)
    }

    func test_searchStopsAtMaxDepth() {
        var node: SystemOverflowNode = FakeNode(identifier: Self.closed)
        for _ in 0...SystemOverflowMatcher.maxDepth { node = FakeNode(children: [node]) }
        XCTAssertTrue(SystemOverflowMatcher.findAll(in: node).isEmpty)
    }

    // MARK: Accessibility to Cocoa frames

    func test_portraitButtonFrameConvertsToCocoa() {
        let cocoa = SystemOverflowMatcher.cocoaFrame(fromAccessibilityFrame: portraitAXFrame, primaryScreenMaxY: primaryMaxY)
        XCTAssertEqual(cocoa, CGRect(x: 2207.5, y: 1230, width: 18, height: 27))
        XCTAssertTrue(portrait.contains(CGPoint(x: cocoa.midX, y: cocoa.midY)))
    }

    func test_indicatorReportsButtonsInCocoaFramesAndAggregateState() {
        let tree = FakeNode(children: [
            FakeNode(identifier: Self.closed, frame: portraitAXFrame),
            FakeNode(identifier: "menu-bar-overflow-indicator-expanded", frame: mainAXFrame)
        ])
        let indicator = SystemOverflowIndicator(root: { tree }, primaryScreenMaxY: { 900 })
        XCTAssertEqual(indicator.buttons, [portraitButton,
                                           SystemOverflowButton(state: .open, frame: mainButton.frame)])
        XCTAssertEqual(indicator.state, .open)
    }

    func test_readButtonsDeliversOnTheMainQueueFromABackgroundRead() {
        let tree = FakeNode(children: [FakeNode(identifier: Self.closed, frame: portraitAXFrame)])
        var readOnMain: Bool?
        let indicator = SystemOverflowIndicator(root: { readOnMain = Thread.isMainThread; return tree },
                                                primaryScreenMaxY: { 900 })
        let done = expectation(description: "read")
        indicator.readButtons { buttons in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(buttons, [self.portraitButton])
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(readOnMain, false)
    }

    // MARK: is the item swallowed

    private func swallowed(_ frame: CGRect, hasScreen: Bool = true, visible: Bool,
                           indicators: [SystemOverflowButton]) -> Bool {
        SystemOverflowMatcher.isItemInSystemOverflow(windowFrame: frame, hasScreen: hasScreen,
                                                     occlusionVisible: visible, indicators: indicators)
    }

    func test_noIndicatorIsNeverOverflow() {
        let parked = CGRect(x: 0, y: -30, width: 24, height: 24)
        XCTAssertFalse(swallowed(parked, hasScreen: false, visible: false, indicators: []))
        XCTAssertFalse(swallowed(CGRect(x: 640, y: 876, width: 24, height: 24), visible: false, indicators: []))
    }

    func test_itemParkedOffScreenIsOverflowWhenAnyIndicatorExists() {
        let parked = CGRect(x: 0, y: -30, width: 24, height: 24)
        XCTAssertTrue(swallowed(parked, hasScreen: false, visible: false, indicators: [portraitButton]))
        XCTAssertTrue(swallowed(parked, hasScreen: false, visible: false, indicators: [mainButton, portraitButton]))
    }

    func test_itemStackedUnderMainButtonIsOverflowWhileSecondButtonExists() {
        // Measured: window x around 625-668, occlusion not visible, the portrait « exists too.
        let stacked = CGRect(x: 625, y: 876, width: 43, height: 24)
        XCTAssertTrue(swallowed(stacked, visible: false, indicators: [portraitButton, mainButton]))
        XCTAssertTrue(swallowed(stacked, visible: false, indicators: [mainButton, portraitButton]))
    }

    func test_visibleItemOnMainBarIsNotOverflowWhenOnlyPortraitButtonExists() {
        let onBar = CGRect(x: 800, y: 876, width: 24, height: 24)
        XCTAssertFalse(swallowed(onBar, visible: true, indicators: [portraitButton]))
    }

    func test_hiddenItemAwayFromEveryButtonIsNotOverflow() {
        // An auto-hidden menu bar also clears occlusion; the item is not on a «.
        let away = CGRect(x: 800, y: 876, width: 24, height: 24)
        XCTAssertFalse(swallowed(away, visible: false, indicators: [portraitButton, mainButton]))
    }

    func test_visibleItemOnAButtonIsNotOverflow() {
        let onButton = CGRect(x: 625, y: 876, width: 43, height: 24)
        XCTAssertFalse(swallowed(onButton, visible: true, indicators: [mainButton]))
    }

    func test_itemNextToButtonButNotUnderItIsNotOverflow() {
        // A fullscreen Space with an auto-hidden bar clears occlusion; an arrow beside « is not under it.
        let beside = CGRect(x: 660, y: 876, width: 24, height: 24)
        XCTAssertTrue(beside.intersects(mainButton.frame!.insetBy(dx: -4, dy: -4)))
        XCTAssertFalse(swallowed(beside, visible: false, indicators: [mainButton, portraitButton]))
    }

    func test_buttonWithoutFrameNeverMatchesByPosition() {
        let unreadable = SystemOverflowButton(state: .closed, frame: nil)
        XCTAssertFalse(swallowed(CGRect(x: 625, y: 876, width: 43, height: 24), visible: false, indicators: [unreadable]))
    }

    // MARK: one-time notice

    func test_noticeShowsOnceThenRemembers() {
        let suite = "SystemOverflowTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = SystemOverflowNoticePolicy(defaults: defaults)
        XCTAssertTrue(policy.shouldShow())
        policy.recordShown()
        XCTAssertFalse(policy.shouldShow())
        XCTAssertFalse(SystemOverflowNoticePolicy(defaults: defaults).shouldShow())
    }

    // MARK: expand notice: the decision

    func test_expandNoticeShowsOnlyWhenExpandedAndItemInOverflowAndNotShown() {
        for isExpanded in [true, false] {
            for inOverflow in [true, false] {
                for alreadyShown in [true, false] {
                    let show = SystemOverflowNoticePolicy.shouldShowAfterExpand(
                        isExpanded: isExpanded, hiddenItemInOverflow: inOverflow, alreadyShown: alreadyShown)
                    XCTAssertEqual(show, isExpanded && inOverflow && !alreadyShown,
                                   "expanded \(isExpanded), in overflow \(inOverflow), shown \(alreadyShown)")
                }
            }
        }
    }

    func test_expandNoticeFlagIsSeparateFromTheCollapseNotice() {
        let suite = "SystemOverflowTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = SystemOverflowNoticePolicy(defaults: defaults)
        policy.recordShown()
        XCTAssertTrue(policy.shouldShowAfterExpand())
        policy.recordExpandShown()
        XCTAssertFalse(policy.shouldShowAfterExpand())
        XCTAssertFalse(SystemOverflowNoticePolicy(defaults: defaults).shouldShowAfterExpand())

        let other = UserDefaults(suiteName: suite + ".other")!
        defer { other.removePersistentDomain(forName: suite + ".other") }
        let fresh = SystemOverflowNoticePolicy(defaults: other)
        fresh.recordExpandShown()
        XCTAssertTrue(fresh.shouldShow(), "the expand notice does not silence the collapse notice")
    }

    // MARK: expand notice: which hidden apps are in «

    private func item(_ bundle: String, _ axFrame: CGRect, unreadable: Bool = false) -> MenuBarInventoryItem {
        MenuBarInventoryItem(bundleIdentifier: bundle, frame: axFrame, isUnreadable: unreadable)
    }

    private func overflowed(hidden: Set<String>, running: Set<String>? = nil,
                            inventory: [MenuBarInventoryItem], indicators: [SystemOverflowButton]) -> Set<String> {
        SystemOverflowExpandMatcher.bundlesInOverflow(
            hidden: hidden, running: running ?? hidden, inventory: inventory, indicators: indicators,
            displays: MenuBarDisplay.displays(screenFrames: [main, portrait]), primaryScreenMaxY: primaryMaxY)
    }

    private let onBar = CGRect(x: 900, y: 0, width: 24, height: 24)

    func test_hiddenAppMissingFromAccessibilityWhileButtonExistsIsInOverflow() {
        let result = overflowed(hidden: ["a.app", "b.app"], inventory: [item("a.app", onBar)], indicators: [mainButton])
        XCTAssertEqual(result, ["b.app"])
    }

    func test_nothingIsInOverflowWithoutAButton() {
        XCTAssertEqual(overflowed(hidden: ["a.app"], inventory: [], indicators: []), [])
    }

    func test_everyHiddenAppOnTheBarMeansNoOverflow() {
        let result = overflowed(hidden: ["a.app", "b.app"],
                                inventory: [item("a.app", onBar), item("b.app", onBar.offsetBy(dx: 30, dy: 0))],
                                indicators: [mainButton])
        XCTAssertEqual(result, [])
    }

    func test_hiddenAppListedUnderTheButtonIsInOverflow() {
        let result = overflowed(hidden: ["a.app"], inventory: [item("a.app", mainAXFrame)], indicators: [mainButton])
        XCTAssertEqual(result, ["a.app"])
    }

    func test_hiddenAppListedOnNoDisplayIsInOverflow() {
        let off = CGRect(x: 0, y: 5000, width: 24, height: 24)
        let result = overflowed(hidden: ["a.app"], inventory: [item("a.app", off)], indicators: [mainButton])
        XCTAssertEqual(result, ["a.app"])
    }

    func test_oneOverflowedItemOfSeveralCounts() {
        let result = overflowed(hidden: ["a.app"],
                                inventory: [item("a.app", onBar), item("a.app", mainAXFrame)],
                                indicators: [mainButton])
        XCTAssertEqual(result, ["a.app"])
    }

    func test_appThatDidNotAnswerAccessibilityIsNotJudged() {
        let result = overflowed(hidden: ["a.app"], inventory: [item("a.app", .zero, unreadable: true)], indicators: [mainButton])
        XCTAssertEqual(result, [])
    }

    func test_appThatIsNotRunningIsNotCounted() {
        let result = overflowed(hidden: ["a.app", "b.app"], running: ["a.app"],
                                inventory: [item("a.app", onBar)], indicators: [mainButton])
        XCTAssertEqual(result, [])
    }

    func test_systemExtrasAreNotCounted() {
        let result = overflowed(hidden: ["com.apple.controlcenter", "com.apple.MenuBarAgent"],
                                inventory: [], indicators: [mainButton])
        XCTAssertEqual(result, [])
    }

    func test_buttonWithoutFrameStillCountsAnAppMissingFromTheList() {
        let unreadable = SystemOverflowButton(state: .closed, frame: nil)
        XCTAssertEqual(overflowed(hidden: ["a.app"], inventory: [], indicators: [unreadable]), ["a.app"])
        XCTAssertEqual(overflowed(hidden: ["a.app"], inventory: [item("a.app", mainAXFrame)], indicators: [unreadable]), [])
    }

    // MARK: opening «

    func test_closedButtonToOpenReturnsTheClosedButton() {
        let closedNode = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let openNode = FakeNode(identifier: Self.open, frame: mainAXFrame)
        let tree = FakeNode(children: [closedNode, openNode])
        XCTAssertIdentical(SystemOverflowMatcher.closedButtonToOpen(in: tree) as? FakeNode, closedNode)
    }

    func test_closedButtonToOpenSkipsAnOpenButton() {
        let openNode = FakeNode(identifier: Self.open, frame: mainAXFrame)
        let tree = FakeNode(children: [openNode])
        XCTAssertNil(SystemOverflowMatcher.closedButtonToOpen(in: tree))
    }

    func test_closedButtonToOpenIsNilWithoutAButton() {
        let tree = FakeNode(children: [FakeNode(frame: mainAXFrame)])
        XCTAssertNil(SystemOverflowMatcher.closedButtonToOpen(in: tree))
    }

    func test_openWhenShownPressesTheClosedButton() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        node.onPress = { pressed.fulfill() }
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        XCTAssertEqual(node.presses, 1)
    }

    // A refused AXPress is logged once and not retried (#589). The wait limit
    // is still running during the second wait, so a retry would land in it.
    func test_openWhenShownDoesNotRetryWhenPressFails() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame, pressResult: false)
        let pressed = expectation(description: "pressed once")
        let pressedAgain = expectation(description: "pressed again")
        pressedAgain.isInverted = true
        node.onPress = { [unowned node] in
            if node.presses == 1 { pressed.fulfill() } else { pressedAgain.fulfill() }
        }
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) }, openWaitLimit: 0.5)
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        wait(for: [pressedAgain], timeout: 0.3)
        XCTAssertEqual(node.presses, 1)
    }

    func test_openWhenShownPressesTheButtonUnderOpenRoot() {
        let targetNode = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        targetNode.onPress = { pressed.fulfill() }
        let closedNode = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        // `root` lists another Space's « first, at the same frame, as MenuBarAgent
        // does. findUnique keeps the first of the buttons that share a frame, so
        // an implementation that searched `root` instead of `openRoot` would press
        // closedNode and fail here; with targetNode first it would pass anyway.
        let indicator = SystemOverflowIndicator(root: { FakeNode(children: [closedNode, targetNode]) },
                                                openRoot: { FakeNode(children: [targetNode]) })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        XCTAssertEqual(targetNode.presses, 1)
        XCTAssertEqual(closedNode.presses, 0)
    }

    func test_openWhenShownDoesNothingWhenOpenRootIsNil() {
        let limit = 0.1
        let indicator = SystemOverflowIndicator(openRoot: { nil }, openWaitLimit: limit)
        let tried = expectation(description: "tried")
        tried.isInverted = true
        func shouldPress() -> Bool {
            tried.fulfill()
            return true
        }
        indicator.openWhenShown(if: shouldPress)
        wait(for: [tried], timeout: limit + 0.1)
    }

    // The menu bar fits: MenuBarAgent answers, but shows no «.
    func test_openWhenShownDoesNothingWhenNoButtonAppears() {
        let limit = 0.1
        let item = FakeNode(frame: mainAXFrame)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [item]) }, openWaitLimit: limit)
        let tried = expectation(description: "tried")
        tried.isInverted = true
        func shouldPress() -> Bool {
            tried.fulfill()
            return true
        }
        indicator.openWhenShown(if: shouldPress)
        wait(for: [tried], timeout: limit + 0.1)
    }

    // By the time « shows up the request has given up, so a « that a later
    // expand or the user brings up is left alone.
    func test_openWhenShownDoesNotPressAButtonThatAppearsAfterTheWaitLimit() {
        let limit = 0.2
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        pressed.isInverted = true
        node.onPress = { pressed.fulfill() }
        // The margin past the limit covers the queue starting the wait late.
        let appearsAt = Date().addingTimeInterval(limit + 0.5)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: Date() < appearsAt ? [] : [node]) },
                                                openWaitLimit: limit)
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: limit + 1)
        XCTAssertEqual(node.presses, 0)
    }

    // The same late « within the limit is pressed, so the test above fails
    // because of the limit and not because of how the fake shows «.
    func test_openWhenShownPressesAButtonThatAppearsWithinTheWaitLimit() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        node.onPress = { pressed.fulfill() }
        let appearsAt = Date().addingTimeInterval(0.2)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: Date() < appearsAt ? [] : [node]) })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        XCTAssertEqual(node.presses, 1)
    }

    func test_openWhenShownDoesNotPressAnOpenButton() {
        let limit = 0.1
        let openNode = FakeNode(identifier: Self.open, frame: mainAXFrame)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [openNode]) }, openWaitLimit: limit)
        let tried = expectation(description: "tried")
        tried.isInverted = true
        func shouldPress() -> Bool {
            tried.fulfill()
            return true
        }
        indicator.openWhenShown(if: shouldPress)
        wait(for: [tried], timeout: limit + 0.1)
        XCTAssertEqual(openNode.presses, 0)
    }

    // Two double presses in quick succession: only the newer request presses,
    // so « is pressed once rather than opened and closed again.
    func test_openWhenShownIgnoresAnOlderRequest() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        node.onPress = { pressed.fulfill() }
        let olderAsked = expectation(description: "older request asked")
        olderAsked.isInverted = true
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) })

        indicator.openWhenShown(if: { olderAsked.fulfill(); return true })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        wait(for: [olderAsked], timeout: 0.3)
        XCTAssertEqual(node.presses, 1)
    }

    func test_openWhenShownDoesNothingWhenShouldPressIsFalse() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let asked = expectation(description: "asked")
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) })
        indicator.openWhenShown(if: { asked.fulfill(); return false })
        wait(for: [asked], timeout: 2)
        XCTAssertEqual(node.presses, 0)
    }
}

#endif
