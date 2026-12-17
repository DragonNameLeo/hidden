//
//  PalettePlacementTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

/// Contract: the palette opens under the arrow on the display with the pointer,
/// inside that display's usable area.
/// Serves: PalettePlacement.
/// Mock boundary: none. Screens are rectangles.
final class PalettePlacementTests: XCTestCase {

    private let main = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 975))
    private let side = PaletteScreen(frame: CGRect(x: 1600, y: 0, width: 1200, height: 800),
                                     visibleFrame: CGRect(x: 1600, y: 0, width: 1200, height: 775))
    private let size = CGSize(width: 380, height: 200)
    private let defaultThickness: CGFloat = 22

    // Given the arrow on the display with the pointer
    // When placing
    // Then the panel is centred under the arrow, just below the menu bar
    func test_centredUnderTheArrow() throws {
        let arrow = CGRect(x: 1300, y: 975, width: 20, height: 25)
        let frame = try XCTUnwrap(PalettePlacement.frame(size: size, arrow: arrow, pointer: CGPoint(x: 100, y: 500), screens: [main, side], defaultThickness: defaultThickness))
        XCTAssertEqual(frame.midX, 1310)
        XCTAssertEqual(frame.maxY, 975 - PalettePlacement.gapBelowMenuBar)
        XCTAssertEqual(frame.size, size)
    }

    // Given the pointer on the second display
    // When placing
    // Then the panel opens on that display, not under the arrow's
    func test_followsThePointerDisplay() throws {
        let arrow = CGRect(x: 1300, y: 975, width: 20, height: 25)
        let frame = try XCTUnwrap(PalettePlacement.frame(size: size, arrow: arrow, pointer: CGPoint(x: 2000, y: 400), screens: [main, side], defaultThickness: defaultThickness))
        XCTAssertTrue(side.visibleFrame.contains(frame))
        XCTAssertEqual(frame.maxX, side.visibleFrame.maxX - PalettePlacement.edgeMargin, "the arrow is elsewhere: right end of this menu bar")
        XCTAssertEqual(frame.maxY, 775 - PalettePlacement.gapBelowMenuBar)
    }

    // Given an arrow at the very edge
    // When placing
    // Then the panel stays inside the screen
    func test_clampsToTheScreenEdges() throws {
        let right = try XCTUnwrap(PalettePlacement.frame(size: size, arrow: CGRect(x: 1590, y: 975, width: 10, height: 25),
                                                         pointer: CGPoint(x: 5, y: 5), screens: [main], defaultThickness: defaultThickness))
        XCTAssertEqual(right.maxX, 1600 - PalettePlacement.edgeMargin)
        let left = try XCTUnwrap(PalettePlacement.frame(size: size, arrow: CGRect(x: 0, y: 975, width: 10, height: 25),
                                                        pointer: CGPoint(x: 5, y: 5), screens: [main], defaultThickness: defaultThickness))
        XCTAssertEqual(left.minX, PalettePlacement.edgeMargin)
    }

    // Given no arrow, or no display
    // When placing
    // Then the right end of the bar, or nothing
    func test_noArrowAndNoScreen() throws {
        let frame = try XCTUnwrap(PalettePlacement.frame(size: size, arrow: nil, pointer: CGPoint(x: 5, y: 5), screens: [main], defaultThickness: defaultThickness))
        XCTAssertEqual(frame.maxX, 1600 - PalettePlacement.edgeMargin)
        XCTAssertNil(PalettePlacement.frame(size: size, arrow: nil, pointer: .zero, screens: [], defaultThickness: defaultThickness))
    }

    // Given a pointer outside every display
    // When picking the screen
    // Then the first display
    func test_pointerOffScreen_usesTheFirstDisplay() {
        XCTAssertEqual(PalettePlacement.screen(for: CGPoint(x: -500, y: -500), in: [main, side]), main)
    }

    func test_autoHideMenuBar_staysBelowMenuBarUsingArrowHeight() throws {
        let autoHide = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 960, height: 600),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 960, height: 600))
        let arrow = CGRect(x: 660, y: 570, width: 32, height: 30)
        let frame = try XCTUnwrap(PalettePlacement.frame(size: CGSize(width: 380, height: 178),
                                                         arrow: arrow,
                                                         pointer: CGPoint(x: 400, y: 300),
                                                         screens: [autoHide],
                                                         defaultThickness: 22))
        XCTAssertEqual(frame.maxY, 570 - PalettePlacement.gapBelowMenuBar)
        XCTAssertEqual(frame.midX, 676)
    }

    func test_autoHideMenuBarWithParkedArrow_staysBelowMenuBarAndCenteredUnderArrow() throws {
        let autoHide = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 960, height: 600),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 960, height: 600))
        let parkedArrow = CGRect(x: 660, y: 605, width: 32, height: 30)
        let frame = try XCTUnwrap(PalettePlacement.frame(size: CGSize(width: 380, height: 178),
                                                         arrow: parkedArrow,
                                                         pointer: CGPoint(x: 400, y: 300),
                                                         screens: [autoHide],
                                                         defaultThickness: 22))
        XCTAssertEqual(frame.maxY, 570 - PalettePlacement.gapBelowMenuBar)
        XCTAssertEqual(frame.midX, 676)
    }

    func test_notchDisplayAutoHide_clearsNotchSafeArea() throws {
        let notchAutoHide = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                          visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                          safeAreaTop: 37)
        let arrow = CGRect(x: 1100, y: 985, width: 24, height: 37)
        let frame = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                         arrow: arrow,
                                                         pointer: CGPoint(x: 500, y: 500),
                                                         screens: [notchAutoHide],
                                                         defaultThickness: 22))
        XCTAssertEqual(frame.maxY, 982 - 37 - PalettePlacement.gapBelowMenuBar)
        XCTAssertEqual(frame.midX, 1112)
    }

    func test_autoHideWithNoArrow_floorsByDefaultThicknessAndSafeArea() throws {
        let plainAutoHide = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                                          visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let plainFrame = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                              arrow: nil,
                                                              pointer: CGPoint(x: 5, y: 5),
                                                              screens: [plainAutoHide],
                                                              defaultThickness: 24))
        XCTAssertEqual(plainFrame.maxY, 1000 - 24 - PalettePlacement.gapBelowMenuBar)

        let notchAutoHide = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                                          visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                                          safeAreaTop: 37)
        let notchFrame = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                              arrow: nil,
                                                              pointer: CGPoint(x: 5, y: 5),
                                                              screens: [notchAutoHide],
                                                              defaultThickness: 24))
        XCTAssertEqual(notchFrame.maxY, 1000 - 37 - PalettePlacement.gapBelowMenuBar)
    }

    func test_stackedDisplays_parkedArrowStaysOnItsOwnDisplay() throws {
        let lower = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                  visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 982))
        let upper = PaletteScreen(frame: CGRect(x: 0, y: 982, width: 1920, height: 1080),
                                  visibleFrame: CGRect(x: 0, y: 982, width: 1920, height: 1056))
        let upperArrow = CGRect(x: 1200, y: 2038, width: 24, height: 24)
        let lowerPointerFrame = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                                     arrow: upperArrow,
                                                                     pointer: CGPoint(x: 500, y: 500),
                                                                     screens: [lower, upper],
                                                                     defaultThickness: 24))
        XCTAssertEqual(lowerPointerFrame.maxX, lower.visibleFrame.maxX - PalettePlacement.edgeMargin,
                       "arrow on the upper screen must not steer placement on the lower screen")
        XCTAssertEqual(lowerPointerFrame.maxY, 982 - 24 - PalettePlacement.gapBelowMenuBar)

        let parkedLowerArrow = CGRect(x: 1200, y: 985, width: 24, height: 30)
        let parkedLowerFrame = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                                    arrow: parkedLowerArrow,
                                                                    pointer: CGPoint(x: 500, y: 500),
                                                                    screens: [lower, upper],
                                                                    defaultThickness: 22))
        XCTAssertEqual(parkedLowerFrame.midX, 1212)
        XCTAssertEqual(parkedLowerFrame.maxY, 982 - 30 - PalettePlacement.gapBelowMenuBar)

        let upperPointerWithParkedLower = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                                               arrow: parkedLowerArrow,
                                                                               pointer: CGPoint(x: 500, y: 1500),
                                                                               screens: [lower, upper],
                                                                               defaultThickness: 24))
        XCTAssertEqual(upperPointerWithParkedLower.maxX, upper.visibleFrame.maxX - PalettePlacement.edgeMargin,
                       "arrow parked above the lower screen must not steer placement on the upper screen")
        XCTAssertEqual(upperPointerWithParkedLower.maxY, 2038 - PalettePlacement.gapBelowMenuBar)
    }

    func test_arrowLowerThanBarFloor_clampsBelowArrowMinY() throws {
        let screen = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                   visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 958))
        let lowArrow = CGRect(x: 1200, y: 950, width: 24, height: 24)
        let frame = try XCTUnwrap(PalettePlacement.frame(size: size,
                                                         arrow: lowArrow,
                                                         pointer: CGPoint(x: 500, y: 500),
                                                         screens: [screen],
                                                         defaultThickness: 24))
        XCTAssertEqual(frame.maxY, 950 - PalettePlacement.gapBelowMenuBar)
    }
}
