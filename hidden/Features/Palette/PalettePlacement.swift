//
//  PalettePlacement.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

/// One display, as the placement sees it: AppKit coordinates (origin bottom
/// left), `visibleFrame` being the part below the menu bar when the bar is
/// always shown. `safeAreaTop` is `NSScreen.safeAreaInsets.top` on notched displays.
struct PaletteScreen: Equatable {
    var frame: CGRect
    var visibleFrame: CGRect
    var safeAreaTop: CGFloat = 0
}

/// Where the palette opens: under the arrow when the arrow is on the display
/// with the pointer, else at the right end of that display's menu bar, always
/// below the menu bar band even when macOS auto-hides the bar.
enum PalettePlacement {
    static let edgeMargin: CGFloat = 8
    static let gapBelowMenuBar: CGFloat = 6

    /// The screen holding `pointer`, else the first one.
    static func screen(for pointer: CGPoint, in screens: [PaletteScreen]) -> PaletteScreen? {
        return screens.first { $0.frame.contains(pointer) } ?? screens.first
    }

    /// True when `arrow` sits in `screen`'s top menu-bar band, or is parked
    /// directly above its top edge while macOS auto-hides the menu bar.
    static func isArrow(_ arrow: CGRect, on screen: PaletteScreen, menuBarHeight: CGFloat) -> Bool {
        let inColumn = arrow.midX >= screen.frame.minX && arrow.midX < screen.frame.maxX
        guard inColumn else { return false }
        let band = max(arrow.height, menuBarHeight, 44)
        return arrow.midY >= screen.frame.maxY - band && arrow.minY <= screen.frame.maxY + band
    }

    /// Lower edge of `screen`'s menu bar in AppKit coordinates, floored by the
    /// frame gap, notch inset, status window height, and system thickness so
    /// auto-hide (`visibleFrame == frame`) never lets the palette overlap the bar.
    static func menuBarBottomY(on screen: PaletteScreen,
                               arrowHeight: CGFloat = 0,
                               defaultThickness: CGFloat = NSStatusBar.system.thickness) -> CGFloat {
        let geometry = ScreenGeometry(frame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaTop)
        let barHeight = geometry.menuBarHeightFloor(windowHeight: arrowHeight, defaultThickness: defaultThickness)
        return min(screen.visibleFrame.maxY, screen.frame.maxY - barHeight)
    }

    /// The panel's frame. `arrow` is the arrow's window frame in AppKit coordinates.
    static func frame(size: CGSize,
                      arrow: CGRect?,
                      pointer: CGPoint,
                      screens: [PaletteScreen],
                      defaultThickness: CGFloat = NSStatusBar.system.thickness) -> CGRect? {
        guard let screen = screen(for: pointer, in: screens) else { return nil }
        let area = screen.visibleFrame
        let minX = area.minX + edgeMargin
        let maxX = max(area.maxX - edgeMargin - size.width, minX)
        let baseBarHeight = ScreenGeometry(frame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaTop)
            .menuBarHeightFloor(defaultThickness: defaultThickness)
        let localArrow = arrow.flatMap { isArrow($0, on: screen, menuBarHeight: baseBarHeight) ? $0 : nil }
        let x: CGFloat
        let barBottom: CGFloat
        let ceilingY: CGFloat
        if let localArrow {
            x = min(max(localArrow.midX - size.width / 2, minX), maxX)
            barBottom = menuBarBottomY(on: screen,
                                       arrowHeight: localArrow.height,
                                       defaultThickness: defaultThickness)
            ceilingY = min(barBottom, localArrow.minY)
        } else {
            x = maxX
            barBottom = menuBarBottomY(on: screen,
                                       arrowHeight: 0,
                                       defaultThickness: defaultThickness)
            ceilingY = barBottom
        }
        let y = ceilingY - gapBelowMenuBar - size.height
        return CGRect(x: x, y: max(y, area.minY + edgeMargin), width: size.width, height: size.height)
    }
}
