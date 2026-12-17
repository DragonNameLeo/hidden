//
//  StatusMenuAnchorTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import XCTest

final class StatusMenuAnchorTests: XCTestCase {
    private let thickness: CGFloat = 24

    // 1512x982 built-in display: 982 tall, menu bar 24 (visible frame ends at 958).
    private let plain = ScreenGeometry(frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                       visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 958))
    // The menu bar set to hide: the visible frame reaches the top.
    private let plainAutoHide = ScreenGeometry(frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                               visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 982))
    private let notch = ScreenGeometry(frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                       visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 945), safeAreaTop: 37)
    private let notchAutoHide = ScreenGeometry(frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                               visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 37)
    private let secondary = ScreenGeometry(frame: NSRect(x: -1920, y: 1080, width: 1920, height: 1080),
                                           visibleFrame: NSRect(x: -1920, y: 1080, width: 1920, height: 1056))

    // AppKit draws the menu window 5 pt above the popUp point, so every expected y
    // below is the bar's lower edge minus 5.
    private func anchor(_ window: NSRect, _ screens: [ScreenGeometry], pointer: NSPoint = .zero, thickness: CGFloat? = nil) -> NSPoint {
        return StatusMenuAnchor.point(buttonWindowFrame: window, screens: screens, pointer: pointer, defaultThickness: thickness ?? self.thickness)
    }

    // The anchor math assumes the real button's flip; the controller comment says so too.
    func testStatusBarButtonIsFlipped() {
        XCTAssertTrue(NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 24, height: 24)).isFlipped)
    }

    func testNormalMenuBarKeepsTheButtonCornerLessThePadding() {
        let point = anchor(NSRect(x: 1200, y: 958, width: 24, height: 24), [plain], pointer: NSPoint(x: 1210, y: 970))
        XCTAssertEqual(point, NSPoint(x: 1200, y: 953))
    }

    func testParkedWindowAboveTheScreenClampsBelowTheBar() {
        // Auto-hide: CG y = -27 reads as AppKit minY = 985, above screen.maxY (982).
        let point = anchor(NSRect(x: 1200, y: 985, width: 24, height: 24), [plainAutoHide], pointer: NSPoint(x: 1210, y: 981))
        XCTAssertEqual(point, NSPoint(x: 1200, y: 953))
    }

    func testParkedWindowOnAVisibleFrameThatStillReadsTheBar() {
        let point = anchor(NSRect(x: 1200, y: 985, width: 24, height: 24), [plain])
        XCTAssertEqual(point, NSPoint(x: 1200, y: 953))
    }

    func testNotchDisplayNormalAndParked() {
        XCTAssertEqual(anchor(NSRect(x: 1100, y: 945, width: 24, height: 37), [notch]), NSPoint(x: 1100, y: 940))
        XCTAssertEqual(anchor(NSRect(x: 1100, y: 985, width: 24, height: 37), [notch]), NSPoint(x: 1100, y: 940))
        XCTAssertEqual(anchor(NSRect(x: 1100, y: 985, width: 24, height: 37), [notchAutoHide]), NSPoint(x: 1100, y: 940))
    }

    func testSecondaryDisplayAboveAndLeftStaysOnThatDisplay() {
        // Secondary spans y 1080...2160; its bar's lower edge is 2136, the anchor 2131.
        let screens = [plain, secondary]
        let normal = anchor(NSRect(x: -400, y: 2136, width: 24, height: 24), screens, pointer: NSPoint(x: -390, y: 2150))
        XCTAssertEqual(normal, NSPoint(x: -400, y: 2131))
        let parked = anchor(NSRect(x: -400, y: 2165, width: 24, height: 24), screens, pointer: NSPoint(x: -390, y: 2159))
        XCTAssertEqual(parked, NSPoint(x: -400, y: 2131))
    }

    func testOffScreenButtonWindowUsesThePointersDisplay() {
        // Window x lies beyond every display; the pointer is on the external one.
        let screens = [plain, secondary]
        let point = anchor(NSRect(x: 9000, y: 3000, width: 24, height: 24), screens, pointer: NSPoint(x: -100, y: 2150))
        XCTAssertEqual(point.x, secondary.frame.maxX - 1)
        XCTAssertEqual(point.y, 2131)
    }

    func testRightEdgeAndLeftEdgeClampX() {
        XCTAssertEqual(anchor(NSRect(x: 1511, y: 958, width: 24, height: 24), [plain]).x, 1511)
        XCTAssertEqual(anchor(NSRect(x: 1500, y: 958, width: 40, height: 24), [plain], pointer: NSPoint(x: 1505, y: 960)).x, 1500)
        XCTAssertEqual(anchor(NSRect(x: 1511.5, y: 958, width: 24, height: 24), [plain], pointer: NSPoint(x: 1505, y: 960)).x, 1511)
        XCTAssertEqual(anchor(NSRect(x: -5, y: 958, width: 24, height: 24), [plain], pointer: NSPoint(x: 5, y: 960)).x, 0)
    }

    func testNoScreensFallsBackToTheWindowCorner() {
        XCTAssertEqual(anchor(NSRect(x: 10, y: 20, width: 24, height: 24), []), NSPoint(x: 10, y: 15))
    }

    // macOS 27: a 30 pt bar, thickness reads 22 and the frame gap reads 0 while the bar hides.
    // The status window's own height (30) is the bar height, so the menu top lands at 982 - 30.
    func testWindowHeightFloorsTheBarWhenThicknessReadsLow() {
        let parked = anchor(NSRect(x: 1200, y: 990, width: 24, height: 30), [plainAutoHide], pointer: NSPoint(x: 1210, y: 981), thickness: 22)
        XCTAssertEqual(parked, NSPoint(x: 1200, y: 947))
        let shown = anchor(NSRect(x: 1200, y: 952, width: 24, height: 30), [plain], pointer: NSPoint(x: 1210, y: 960), thickness: 22)
        XCTAssertEqual(shown, NSPoint(x: 1200, y: 947))
    }

    func testMenuBarHeightTakesTheLargestSignal() {
        XCTAssertEqual(plain.menuBarHeight(defaultThickness: thickness), 24)
        XCTAssertEqual(plainAutoHide.menuBarHeight(defaultThickness: thickness, isMenuBarAutoHidden: false), 0)
        XCTAssertEqual(plainAutoHide.menuBarHeight(defaultThickness: thickness, isMenuBarAutoHidden: true), 24)
        XCTAssertEqual(plainAutoHide.menuBarHeight(windowHeight: 30, defaultThickness: 22, isMenuBarAutoHidden: true), 30)
        XCTAssertEqual(notchAutoHide.menuBarHeight(defaultThickness: thickness, isMenuBarAutoHidden: false), 0)
        XCTAssertEqual(notchAutoHide.menuBarHeight(defaultThickness: thickness, isMenuBarAutoHidden: true), 37)
        XCTAssertEqual(secondary.menuBarHeight(defaultThickness: thickness), 24)
    }

    func testIsPointInMenuBarDetectsAutoHideTopBandAndRejectsBelowAndFullScreen() {
        // Full-screen space: visibleFrame == frame with isMenuBarAutoHidden == false has no band.
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 981), screens: [plainAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: false))
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 981), screens: [notchAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: false))
        // Auto-hide: visibleFrame == frame with isMenuBarAutoHidden == true falls back to defaultThickness (24).
        XCTAssertTrue(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 970), screens: [plainAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
        XCTAssertTrue(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 958), screens: [plainAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 957), screens: [plainAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 500), screens: [plainAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 1600, y: 970), screens: [plainAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
    }

    func testIsPointInMenuBarRespectsWindowHeightAndNotchUnderAutoHide() {
        // macOS 27: 30 pt status window height overrides 22 pt thickness even while auto-hidden.
        XCTAssertTrue(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 953), screens: [plainAutoHide], windowHeight: 30, defaultThickness: 22, isMenuBarAutoHidden: true))
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 951), screens: [plainAutoHide], windowHeight: 30, defaultThickness: 22, isMenuBarAutoHidden: true))
        // Notch display under auto-hide: safeAreaTop (37) keeps y = 946 inside the band.
        XCTAssertTrue(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 946), screens: [notchAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
        XCTAssertFalse(ScreenGeometry.isPointInMenuBar(NSPoint(x: 700, y: 944), screens: [notchAutoHide], defaultThickness: thickness, isMenuBarAutoHidden: true))
    }

    func testMenuBarHeightFloorAlwaysReturnsNonZeroBandEvenWithoutAutoHide() {
        // Popup guard, palette presser, and status menu anchor still need a non-zero
        // top band when the menu bar slides down in a full-screen space (frame == visibleFrame).
        XCTAssertEqual(plainAutoHide.menuBarHeightFloor(defaultThickness: thickness), 24)
        XCTAssertEqual(plainAutoHide.menuBarHeightFloor(windowHeight: 30, defaultThickness: 22), 30)
        XCTAssertEqual(notchAutoHide.menuBarHeightFloor(defaultThickness: thickness), 37)
    }

    func testStatusPopoverPreferredEdgeRespectsFlippedCoordinateSpace() {
        XCTAssertEqual(StatusPopoverAnchor.preferredEdge(isFlipped: true), .maxY)
        XCTAssertEqual(StatusPopoverAnchor.preferredEdge(isFlipped: false), .minY)
    }

    func testStatusPopoverPreferredEdgeForStatusBarButtonIsMaxY() {
        let button = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        XCTAssertTrue(button.isFlipped)
        XCTAssertEqual(StatusPopoverAnchor.preferredEdge(isFlipped: button.isFlipped), .maxY)
    }
}
