//
//  StatusMenuAnchor.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

/// One display, in AppKit screen coordinates (bottom-left origin).
struct ScreenGeometry: Equatable {
    var frame: NSRect
    var visibleFrame: NSRect
    var safeAreaTop: CGFloat

    init(frame: NSRect, visibleFrame: NSRect, safeAreaTop: CGFloat = 0) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
    }

    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top)
    }

    static func current() -> [ScreenGeometry] {
        return NSScreen.screens.map(ScreenGeometry.init)
    }

    /// True when macOS is configured to auto-hide the menu bar (`_HIHideMenuBar`
    /// in global preferences) and the active space is not a full-screen space.
    static func isSystemMenuBarAutoHidden() -> Bool {
        let raw = CFPreferencesCopyAppValue("_HIHideMenuBar" as CFString, kCFPreferencesAnyApplication)
        let autoHidePref = (raw as? Bool) ?? ((raw as? NSNumber)?.boolValue ?? false)
        guard autoHidePref else { return false }
        if let app = NSApp, app.currentSystemPresentationOptions.contains(.fullScreen) {
            return false
        }
        return true
    }

    /// Always-floored menu bar height on this display, even when
    /// `visibleFrame == frame` (auto-hide or a slid-down bar in full-screen).
    /// Used by callers that only act on an already-shown bar or popup
    /// (`StatusMenuAnchor`, `AutoCollapsePopupGuard`, `PaletteItemPresser`).
    func menuBarHeightFloor(windowHeight: CGFloat = 0,
                            defaultThickness: CGFloat = NSStatusBar.system.thickness) -> CGFloat {
        return max(frame.maxY - visibleFrame.maxY, safeAreaTop, windowHeight, defaultThickness)
    }

    /// The menu bar's height on this display for pointer hover and reveal bands.
    ///
    /// When the visible frame leaves a top gap (`>= 1 pt`), the bar is shown
    /// and returns `menuBarHeightFloor(...)`. When the gap is 0
    /// (`visibleFrame == frame`), that occurs both in a full-screen space and
    /// when macOS auto-hides the menu bar: only when `isMenuBarAutoHidden` is
    /// true does it fall back to the floor, otherwise it returns 0 so
    /// full-screen spaces never get a phantom menu bar band.
    func menuBarHeight(windowHeight: CGFloat = 0,
                       defaultThickness: CGFloat = NSStatusBar.system.thickness,
                       isMenuBarAutoHidden: Bool = false) -> CGFloat {
        let gap = frame.maxY - visibleFrame.maxY
        guard gap >= 1 || isMenuBarAutoHidden else { return 0 }
        return menuBarHeightFloor(windowHeight: windowHeight, defaultThickness: defaultThickness)
    }

    /// Top menu bar strip in AppKit coordinates (origin bottom-left).
    func menuBarBand(windowHeight: CGFloat = 0,
                     defaultThickness: CGFloat = NSStatusBar.system.thickness,
                     isMenuBarAutoHidden: Bool = false) -> NSRect {
        let height = menuBarHeight(windowHeight: windowHeight,
                                   defaultThickness: defaultThickness,
                                   isMenuBarAutoHidden: isMenuBarAutoHidden)
        return NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
    }

    /// True when `point` (in AppKit screen coordinates) lies inside any screen's
    /// menu bar strip. Under full-screen (`visibleFrame == frame` with
    /// `isMenuBarAutoHidden == false`) the band height is 0 and returns false.
    static func isPointInMenuBar(_ point: NSPoint,
                                 screens: [ScreenGeometry],
                                 windowHeight: CGFloat = 0,
                                 defaultThickness: CGFloat = NSStatusBar.system.thickness,
                                 isMenuBarAutoHidden: Bool = false) -> Bool {
        return screens.contains { screen in
            let band = screen.menuBarBand(windowHeight: windowHeight,
                                          defaultThickness: defaultThickness,
                                          isMenuBarAutoHidden: isMenuBarAutoHidden)
            return band.height >= 1
                && point.x >= band.minX && point.x <= band.maxX
                && point.y >= band.minY && point.y <= band.maxY
        }
    }
}

/// Where to open the status item's context menu, in screen coordinates.
///
/// A status item's window sits in the menu bar. With the menu bar set to hide,
/// macOS parks that window above the display, so its own frame no longer says
/// where the bar is, and the screen's visible frame reaches the top, so it does
/// not either. The anchor is the window's bottom-left corner, held at or below
/// the bar's lower edge of the display the click came from. The window's own
/// height joins the bar-height floor: it is the bar's height even while parked,
/// and NSStatusBar.system.thickness can read less than the bar (22 against 30
/// on macOS 27).
enum StatusMenuAnchor {
    /// AppKit draws the menu window this far above the point it is popped up
    /// at; the anchor drops by the same amount so the menu's top lands on the
    /// bar's lower edge.
    static let menuTopPadding: CGFloat = 5

    static func point(buttonWindowFrame: NSRect, screens: [ScreenGeometry], pointer: NSPoint,
                      defaultThickness: CGFloat = NSStatusBar.system.thickness) -> NSPoint {
        guard let screen = screen(for: buttonWindowFrame, in: screens, pointer: pointer) else {
            return NSPoint(x: buttonWindowFrame.minX, y: buttonWindowFrame.minY - menuTopPadding)
        }
        // A clicked status item only exists when the menu bar was shown, so
        // clamping always applies the floor.
        let barHeight = screen.menuBarHeightFloor(windowHeight: buttonWindowFrame.height,
                                                  defaultThickness: defaultThickness)
        let y = min(buttonWindowFrame.minY, screen.frame.maxY - barHeight) - menuTopPadding
        let x = min(max(buttonWindowFrame.minX, screen.frame.minX), screen.frame.maxX - 1)
        return NSPoint(x: x, y: y)
    }

    // The display whose x-range holds the button; the pointer's display settles
    // displays stacked in one column, else the pointer's display alone, else the
    // primary one (the first screen).
    private static func screen(for buttonWindowFrame: NSRect, in screens: [ScreenGeometry], pointer: NSPoint) -> ScreenGeometry? {
        let sameColumn = screens.filter { buttonWindowFrame.midX >= $0.frame.minX && buttonWindowFrame.midX < $0.frame.maxX }
        if let hit = sameColumn.first(where: { $0.frame.contains(pointer) }) ?? sameColumn.first { return hit }
        return screens.first(where: { $0.frame.contains(pointer) }) ?? screens.first
    }
}

/// Anchoring rules for popovers (`NSPopover`) attached to a status bar button
/// (`NSStatusBarButton`) or other `NSView`.
///
/// `NSPopover.show(relativeTo:of:preferredEdge:)` interprets `preferredEdge` in
/// `positioningView`'s coordinate space (respecting `isFlipped`). Because
/// `NSStatusBarButton` inherits `isFlipped == true` from `NSButton`, `.minY` is
/// its top edge (the top of the menu bar), not its bottom edge. Anchoring to
/// `.maxY` when flipped places the popover directly below the button without
/// relying on AppKit rejecting an above-bar frame and flipping it downward.
enum StatusPopoverAnchor {
    /// Edge of `positioningView` that opens downward (below the view).
    static func preferredEdge(isFlipped: Bool) -> NSRectEdge {
        return isFlipped ? .maxY : .minY
    }

    /// Shows `popover` anchored directly below `view` using its coordinate orientation.
    static func show(_ popover: NSPopover, from view: NSView) {
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: preferredEdge(isFlipped: view.isFlipped))
    }
}
