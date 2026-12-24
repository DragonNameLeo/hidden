//
//  MenuBarLayout.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// Which of Hidden Bar's sections a menu-bar item belongs to, read from where the
// user ⌘-dragged it relative to the separators:
//
//     LTR:  [ always hidden ] | [ hidden ] | > [ visible ]
//                             ^            ^
//                  always-hidden separator  separator (beside the arrow)
enum MenuBarSection: Int, Comparable {
    case visible
    case hidden
    case alwaysHidden

    static func < (lhs: MenuBarSection, rhs: MenuBarSection) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
}

// One status item another app owns. Apps' items expose no title or identifier
// on macOS 27, so the owning bundle and the frame are all there is. macOS's own
// extras do name themselves (com.apple.menuextra.focusmode...).
struct MenuBarInventoryItem: Equatable {
    let bundleIdentifier: String?
    let frame: CGRect
    // Set only for items of systemItemOwners.
    var systemIdentifier: String? = nil
    // The owner did not answer Accessibility in time, so the frame is unknown.
    var isUnreadable: Bool = false
    var ownerName: String? = nil
    // Run from outside an Applications folder (iStat Menus 7 runs its menu bar
    // from Application Support, #521) on a macOS that then hides it although
    // its bundle id is allowed. Set by the inventory only where that holds.
    var runsOutsideApplicationsFolder: Bool = false
}

// One connected display. Every display has its own menu bar, but AppKit hands
// over the arrow's frame on whichever display it is drawn on right now, while
// Accessibility may list the other apps' items on another one. AppKit frames
// start at the primary display's bottom-left, Accessibility frames at its
// top-left, so each display carries both.
struct MenuBarDisplay: Equatable {
    let appKitFrame: CGRect
    let accessibilityFrame: CGRect
    // The notch's left and right edges (x, the same in AppKit and Accessibility
    // frames), nil on a display without one.
    let notch: ClosedRange<CGFloat>?

    init(appKitFrame: CGRect, primaryDisplayHeight: CGFloat, notch: ClosedRange<CGFloat>? = nil) {
        self.appKitFrame = appKitFrame
        accessibilityFrame = CGRect(x: appKitFrame.minX, y: primaryDisplayHeight - appKitFrame.maxY,
                                    width: appKitFrame.width, height: appKitFrame.height)
        self.notch = notch
    }

    static func current() -> [MenuBarDisplay] {
        let screens = NSScreen.screens
        return displays(screenFrames: screens.map(\.frame), notches: screens.map { screen in
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
                  left.maxX <= right.minX else { return nil }
            return left.maxX...right.minX
        })
    }

    // The primary display is the first screen. It is not always the topmost
    // one: a display arranged above it has a negative Accessibility y.
    static func displays(screenFrames: [CGRect], notches: [ClosedRange<CGFloat>?] = []) -> [MenuBarDisplay] {
        guard let primary = screenFrames.first else { return [] }
        return screenFrames.enumerated().map { index, frame in
            MenuBarDisplay(appKitFrame: frame, primaryDisplayHeight: primary.height,
                           notch: index < notches.count ? notches[index] : nil)
        }
    }

    static func containing(appKitFrame frame: CGRect, in displays: [MenuBarDisplay]) -> MenuBarDisplay? {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.appKitFrame.contains(point) }
    }

    static func containing(accessibilityFrame frame: CGRect, in displays: [MenuBarDisplay]) -> MenuBarDisplay? {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.accessibilityFrame.contains(point) }
    }
}

protocol MenuBarInventoryProviding: AnyObject {
    var isAuthorized: Bool { get }
    func requestAuthorization()
    // Every other app's status items, delivered on the main queue. Only meaningful
    // while nothing is hidden: once a native visibility assertion is active,
    // hidden items report stale frames.
    func snapshot(completion: @escaping ([MenuBarInventoryItem]) -> Void)
    // True when the last snapshot was taken while the menu bar itself was hidden
    // (System Settings › Menu Bar › "Automatically hide and show the menu bar").
    // macOS then parks every app's status items, Hidden Bar's own included, and
    // they leave Accessibility, so that read lists none of them (#584 follow-up,
    // measured on 27.2.1).
    var menuBarWasHiddenAtLastSnapshot: Bool { get }
    // One process's status items, delivered on the main queue; empty when it
    // lists none yet or did not answer. An app the restriction allows reports
    // fresh frames even while other apps are hidden, which is what the read of
    // an app that just started relies on (#618).
    func snapshot(pid: pid_t, completion: @escaping ([MenuBarInventoryItem]) -> Void)
    // The same for several processes at once, by pid, delivered on the main
    // queue: the apps that started and have not shown an icon yet are read
    // together. The live inventory asks MenuBarAgent first, which lists every
    // item the restriction shows also while the menu bar is auto-hidden.
    func snapshot(pids: [pid_t], completion: @escaping ([pid_t: [MenuBarInventoryItem]]) -> Void)
}

extension MenuBarInventoryProviding {
    var menuBarWasHiddenAtLastSnapshot: Bool { return false }
    func snapshot(pid: pid_t, completion: @escaping ([MenuBarInventoryItem]) -> Void) { completion([]) }

    // One read per process, in turn.
    func snapshot(pids: [pid_t], completion: @escaping ([pid_t: [MenuBarInventoryItem]]) -> Void) {
        guard !pids.isEmpty else { return completion([:]) }
        var found: [pid_t: [MenuBarInventoryItem]] = [:]
        var left = pids.count
        for pid in pids {
            snapshot(pid: pid) { items in
                found[pid] = items
                left -= 1
                if left == 0 { completion(found) }
            }
        }
    }
}

// A read lists no app's item although macOS's own extras are there: what a read
// taken while the menu bar is auto-hidden returns (27.2.1). `ownItemsListed` is
// whether Hidden Bar's own status items were in Accessibility at the same time;
// nil when that could not be read, which never counts as hidden.
enum MenuBarHiddenRead {
    static func isHidden(items: [MenuBarInventoryItem], ownItemsListed: Bool?) -> Bool {
        guard ownItemsListed == false else { return false }
        return !items.contains { item in
            guard !item.isUnreadable, let bundle = item.bundleIdentifier else { return false }
            return !MenuBarLayoutResolver.systemItemOwners.contains(bundle)
        }
    }
}

// The section each app was last read in, per bundle.
protocol MenuBarSectionMemory: AnyObject {
    var sections: [String: MenuBarSection] { get set }
}

final class InMemorySectionMemory: MenuBarSectionMemory {
    var sections: [String: MenuBarSection] = [:]
}

// Kept across launches of Hidden Bar, so login items that start after it
// return to the section they were in.
final class UserDefaultsSectionMemory: MenuBarSectionMemory {
    static let key = "nativeVisibilityLastSections"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var sections: [String: MenuBarSection] {
        get {
            let stored = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
            return stored.compactMapValues(MenuBarSection.init(rawValue:))
        }
        set {
            defaults.set(newValue.mapValues(\.rawValue), forKey: Self.key)
        }
    }
}

// Pinned sections (beta, macOS 27 direct build): the section the user chose
// for each app, which macOS's placement of a new or relaunched icon no longer
// changes. Until it is first written it reads as the sections each app was
// last read in, so turning the beta on keeps every app where it was.
final class UserDefaultsPinnedSections: MenuBarSectionMemory {
    static let key = "pinnedSections"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var sections: [String: MenuBarSection] {
        get {
            guard let stored = defaults.dictionary(forKey: Self.key) as? [String: Int] else {
                return UserDefaultsSectionMemory(defaults: defaults).sections
            }
            return stored.compactMapValues(MenuBarSection.init(rawValue:))
        }
        set {
            defaults.set(newValue.mapValues(\.rawValue), forKey: Self.key)
        }
    }
}

// Apps that recreate their status item without relaunching (BitBar, SwiftBar)
// read as dragged on every recreation; a bundle in this set keeps its pinned
// section whatever position is observed.
final class UserDefaultsDragLocks {
    static let key = "pinnedDragLocks"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var bundles: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.key) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.key) }
    }
}

enum PinnedSectionResolver {
    // Where an app that starts with no pinned section goes, unless the caller
    // passes the Settings default ("When an app adds a new icon": Hide It).
    static let newAppSection: MenuBarSection = .visible

    // Turns one read of the bar into the sections to apply, and edits the table
    // from it. A position is the user's choice only when it changed since the
    // app was last read and the app did not start meanwhile: macOS puts a new
    // or relaunched icon far left, wherever the user had it. `observed` is the
    // section each app was last read in; it follows every read. An app in
    // `ignoringDrags` never takes a moved position.
    //
    // `knowsAlwaysHidden` is false for a read taken without the always-hidden
    // boundary (a launch or drag read while a restriction holds the separator
    // out of the bar, or a separator frame not trusted): its `.hidden` only
    // says "left of the arrow", hidden or always hidden. Recorded as hidden, an
    // icon that sits in the always-hidden section was later read there and
    // taken for a drag, which moved the user's pinned choice (ziniao: pinned
    // Hidden, flipped to Always Hidden by the next full read). Such a read
    // keeps an observed section left of the arrow, forgets one right of it
    // (the side is known, the section is not), and a move it shows only
    // crosses the arrow: an app pinned left of it keeps its section.
    static func resolve(read: [String: MenuBarSection],
                        launchedSinceRead: Set<String>,
                        ignoringDrags: Set<String> = [],
                        knowsAlwaysHidden: Bool = true,
                        newAppSection: MenuBarSection = PinnedSectionResolver.newAppSection,
                        observed: inout [String: MenuBarSection],
                        table: inout [String: MenuBarSection]) -> [String: MenuBarSection] {
        var resolved: [String: MenuBarSection] = [:]
        for (bundle, position) in read {
            let launched = launchedSinceRead.contains(bundle)
            let leftOfArrowOnly = !knowsAlwaysHidden && position == .hidden
            let seen = observed[bundle]
            let moved = leftOfArrowOnly ? seen == .visible : (seen.map { $0 != position } ?? false)
            // A section first taken from this very read is a guess the next full
            // read may correct, so it is recorded as observed, as before.
            let seededFromRead = table[bundle] == nil && !launched
            switch table[bundle] {
            case nil:
                table[bundle] = launched ? newAppSection : position
            case .some(let pinned) where moved && !launched && !ignoringDrags.contains(bundle):
                table[bundle] = leftOfArrowOnly && pinned != .visible ? pinned : position
            case .some:
                break
            }
            if !leftOfArrowOnly || seededFromRead {
                observed[bundle] = position
            } else if seen == nil || seen == .visible {
                observed.removeValue(forKey: bundle)
            }
            resolved[bundle] = table[bundle]
        }
        return resolved
    }

    static func resetAllToVisible(_ table: [String: MenuBarSection]) -> [String: MenuBarSection] {
        return table.mapValues { _ in .visible }
    }
}

// Edits from Preferences (and the debug hooks). The engine applies them when
// the controller passes on `.pinnedSectionsChanged`.
enum PinnedSectionEdits {
    static func set(_ section: MenuBarSection, for bundle: String, in table: MenuBarSectionMemory) {
        table.sections[bundle] = section
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }

    static func resetAllToVisible(in table: MenuBarSectionMemory) {
        table.sections = PinnedSectionResolver.resetAllToVisible(table.sections)
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }

    // Forgets an app that is gone: its section and its drag lock. If it runs
    // again it comes back as a new app (`newAppSection`).
    static func remove(_ bundle: String, in table: MenuBarSectionMemory, locks: UserDefaultsDragLocks = UserDefaultsDragLocks()) {
        table.sections.removeValue(forKey: bundle)
        locks.bundles.remove(bundle)
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }
}

// The rows of the Preferences "Menu bar apps" list: every app the table
// knows, by name. `name` is nil for an app that is not installed any more.
enum PinnedSectionsList {
    struct Entry: Equatable {
        let bundle: String
        let name: String
        let section: MenuBarSection
        var ignoresDrags = false
        // Waiting for an answer in the arrivals inbox: listed first, tagged NEW.
        var isNew = false
    }

    static func entries(table: [String: MenuBarSection], name: (String) -> String?,
                        ignoringDrags: Set<String> = [], pending: Set<String> = []) -> [Entry] {
        return table.map { bundle, section in
            let label = bundle == MenuBarLayoutResolver.systemExtrasBundle ? "macOS extras (Focus, Now Playing...)" : (name(bundle) ?? bundle)
            return Entry(bundle: bundle, name: label, section: section, ignoresDrags: ignoringDrags.contains(bundle),
                         isNew: pending.contains(bundle))
        }.sorted {
            if $0.isNew != $1.isNew { return $0.isNew }
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.bundle < $1.bundle : order == .orderedAscending
        }
    }
}

extension Notification.Name {
    // Posted on the main queue after Preferences edited the pinned sections.
    static let pinnedSectionsChanged = Notification.Name("pinnedSectionsChanged")
}

struct MenuBarLayout: Equatable {
    // One section per owning bundle, because hiding is per bundle.
    var sections: [String: MenuBarSection]
    // Visible-section items whose owner has no bundle id. The allow-list cannot
    // name them, so any restriction would hide them.
    var unnameableVisibleItems: [String] = []
    // Visible-section system extras that no system item identifier covers. Only
    // their bundle can try to keep them, so the engine checks they stay shown.
    var unprovenVisibleSystemItems: [String] = []
    // Every such system extra, wherever it sits. A new one (a Live Activity) lands
    // left of the arrow, and the reporter of #610 could not ⌘-drag it out (not
    // measured here: ⌘-drag does not register over VNC on 27.3), so where it sits
    // does not say whether the user wants it shown.
    var unprovenSystemItems: [String] = []
    // Apps macOS will not keep although their bundle id is allowed, by bundle,
    // with the name Preferences shows. Kept whatever section they are in, as
    // pinned sections may move them after the read.
    var appsMacOSHides: [String: String] = [:]
    // The active display's menu bar overflowed (a narrow display, or a bar
    // crowded up to the notch), and macOS lists only the items that fit, so
    // apps are missing from `sections`.
    var isIncomplete = false

    // An incomplete read with the apps it missed taken from an earlier read.
    func fillingIn(from earlier: MenuBarLayout) -> MenuBarLayout {
        var layout = self
        layout.sections.merge(earlier.sections) { current, _ in current }
        layout.appsMacOSHides.merge(earlier.appsMacOSHides) { current, _ in current }
        return layout
    }

    // The macOS extras row is pinned to Visible: every system extra counts as one
    // the user wants shown, whichever side of the arrow macOS put it on.
    mutating func countSystemExtrasAsVisible() {
        for identifier in unprovenSystemItems where !unprovenVisibleSystemItems.contains(identifier) {
            unprovenVisibleSystemItems.append(identifier)
        }
    }

    func bundles(in wanted: Set<MenuBarSection>) -> [String] {
        return sections.filter { wanted.contains($0.value) }.map(\.key).sorted()
    }

    // Names of the visible-section apps macOS hides whatever the allow-list says.
    var unkeepableVisibleApps: [String] {
        return bundles(in: [.visible]).compactMap { appsMacOSHides[$0] }.sorted()
    }

    // Why nothing may be hidden with this layout: fail open rather than hide an
    // item the user put in the visible section. `names` are what the user would
    // recognise; empty when the items have none (no bundle id).
    func keepWholeBlocker(unkeepableSystemItems: Set<String>) -> (reason: String, names: [String])? {
        if !unnameableVisibleItems.isEmpty {
            return ("items right of the arrow have no bundle id, so macOS cannot be told to keep them: \(unnameableVisibleItems)", [])
        }
        let unkeepable = unprovenVisibleSystemItems.filter(unkeepableSystemItems.contains)
        if !unkeepable.isEmpty {
            return ("macOS hides these system items while hiding anything, and they sit right of the arrow: \(unkeepable)",
                    unkeepable.map(NativeVisibilityEngine.displayName(ofSystemItem:)))
        }
        if !unkeepableVisibleApps.isEmpty {
            return ("macOS hides these apps run from outside an Applications folder although they are allowed, and they sit right of the arrow: \(unkeepableVisibleApps)",
                    unkeepableVisibleApps)
        }
        return nil
    }

    func reasonToKeepBarWhole(unkeepableSystemItems: Set<String>) -> String? {
        return keepWholeBlocker(unkeepableSystemItems: unkeepableSystemItems)?.reason
    }

    // Apps sit right of the arrow and none left of it: a collapse hides nothing.
    var hasNothingToHide: Bool {
        return !bundles(in: [.visible]).isEmpty && bundles(in: [.hidden, .alwaysHidden]).isEmpty
    }
}

enum MenuBarLayoutResolver {
    // Bundles whose items are macOS's own controls protected by system item
    // identifiers (clock, Wi-Fi, Control Center...). They cannot be hidden by
    // bundle, so they are left out of the layout and kept visible separately.
    // SystemUIServer is not one of them: its legacy Menu Extras (Time
    // Machine...) carry no system item identifier and can only stay visible
    // through the per-bundle allow list, so they are sectioned by position like
    // any other app.
    static let systemItemOwners: Set<String> = ["com.apple.MenuBarAgent", "com.apple.controlcenter"]

    // The extras NativeVisibilityEngine.systemItemsToKeep covers. On 27.2 the
    // system item identifiers are battery, bluetooth, clock, displays, keyboard,
    // volume, wifi, primaryBentoBox (Control Center) and screenMirroring.
    static let extrasKeptBySystemItem: Set<String> = [
        "com.apple.menuextra.battery", "com.apple.menuextra.bluetooth", "com.apple.menuextra.clock",
        "com.apple.menuextra.display", "com.apple.menuextra.textinput", "com.apple.menuextra.sound",
        "com.apple.menuextra.wifi", "com.apple.menuextra.controlcenter", "com.apple.menuextra.screenmirroring",
    ]

    // Every other system extra (Focus, Now Playing, Siri, Stage Manager...) is
    // drawn by Control Center, so its bundle is the only name that can try to
    // keep them visible.
    static let systemExtrasBundle = "com.apple.controlcenter"

    // The chevron macOS 27 puts in a menu bar too narrow for every item.
    static let overflowIndicator = "menu-bar-overflow-indicator"

    // On a display with a notch, macOS 27 drops the items that no longer fit
    // right of it from Accessibility and shows no chevron: the read looks
    // complete although apps are missing. A full bar is told by its leftmost
    // item, which sits this close to the notch at most. Measured on a MacBook
    // Air (Mac17,3, 1710 x 1112 points), macOS 27.2.1, notch's right edge at
    // x = 959: with the bar full, the leftmost item started at x = 1003, 44
    // points from the notch, and adding Hidden Bar's arrow dropped the leftmost
    // app 0.2 s after launch, before the first read. The margin adds one more
    // slot (an item and its spacing), so a bar with no room for another item
    // counts as full. Counting a bar full that is not costs one more read
    // after the collapse.
    static let notchCrowdingMargin: CGFloat = 80

    static func resolve(inventory: [MenuBarInventoryItem],
                        separatorFrame: CGRect,
                        alwaysHiddenSeparatorFrame: CGRect?,
                        displays: [MenuBarDisplay] = [],
                        isLTR: Bool,
                        excludingBundle ownBundle: String?) -> MenuBarLayout {
        var layout = MenuBarLayout(sections: [:])
        // With no display list, or an arrow on none of them, every frame is
        // taken as being on the arrow's display, as on a single display.
        let arrowDisplay = MenuBarDisplay.containing(appKitFrame: separatorFrame, in: displays)
        for item in inventory {
            if let ownBundle = ownBundle, item.bundleIdentifier == ownBundle { continue }
            let section: MenuBarSection
            if item.isUnreadable {
                // Where an unreadable app's items sit is unknown: count them visible.
                section = .visible
            } else if let arrowDisplay = arrowDisplay {
                if let itemDisplay = MenuBarDisplay.containing(accessibilityFrame: item.frame, in: displays) {
                    section = self.section(of: item.frame,
                                           separatorFrame: projected(separatorFrame, from: arrowDisplay, to: itemDisplay, isLTR: isLTR),
                                           alwaysHiddenSeparatorFrame: alwaysHiddenSeparatorFrame.map {
                                               projected($0, from: arrowDisplay, to: itemDisplay, isLTR: isLTR)
                                           },
                                           isLTR: isLTR)
                } else {
                    // On no display (pushed off a narrow one, mid-reflow): its
                    // side is unknown, so it counts visible, like an unreadable one.
                    section = .visible
                }
            } else {
                section = self.section(of: item.frame,
                                       separatorFrame: separatorFrame,
                                       alwaysHiddenSeparatorFrame: alwaysHiddenSeparatorFrame,
                                       isLTR: isLTR)
            }
            guard var key = item.bundleIdentifier else {
                if section == .visible {
                    layout.unnameableVisibleItems.append("\(item.ownerName ?? "unknown owner") at x=\(Int(item.frame.midX))")
                }
                continue
            }
            if systemItemOwners.contains(key),
               item.systemIdentifier == overflowIndicator || item.systemIdentifier == "\(overflowIndicator)-expanded" {
                layout.isIncomplete = true
                continue
            }
            if systemItemOwners.contains(key) {
                // Unidentified ones are assumed covered by system item identifiers.
                guard let identifier = item.systemIdentifier,
                      !extrasKeptBySystemItem.contains(identifier) else { continue }
                layout.unprovenSystemItems.append(identifier)
                if section == .visible {
                    layout.unprovenVisibleSystemItems.append(identifier)
                }
                key = systemExtrasBundle
            } else if item.runsOutsideApplicationsFolder {
                layout.appsMacOSHides[key] = item.ownerName ?? key
            }
            // One app can own several items, but hiding applies to the whole
            // bundle. The most visible item wins so an icon the user kept visible
            // is never hidden because a sibling sits in the hidden section.
            layout.sections[key] = min(layout.sections[key] ?? section, section)
        }
        if let arrowDisplay = arrowDisplay,
           isCrowdedUpToNotch(inventory: inventory, display: arrowDisplay, isLTR: isLTR) {
            layout.isIncomplete = true
        }
        return layout
    }

    // Whether the items on `display` reach as close to its notch as a full bar
    // puts them (`notchCrowdingMargin`). Items extend away from the notch on the
    // side where the menu bar's extras are: right of it, or left of it in a
    // right-to-left layout. Unreadable items have no frame and say nothing.
    static func isCrowdedUpToNotch(inventory: [MenuBarInventoryItem], display: MenuBarDisplay, isLTR: Bool) -> Bool {
        guard let notch = display.notch else { return false }
        let frames = inventory.filter { !$0.isUnreadable && $0.frame.width > 0 }
            .map(\.frame)
            .filter { display.accessibilityFrame.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        if isLTR {
            guard let leftmost = frames.filter({ $0.minX >= notch.upperBound }).map(\.minX).min() else { return false }
            return leftmost - notch.upperBound <= notchCrowdingMargin
        }
        guard let rightmost = frames.filter({ $0.maxX <= notch.lowerBound }).map(\.maxX).max() else { return false }
        return notch.lowerBound - rightmost <= notchCrowdingMargin
    }

    // Status items line up from the arrow's edge of each display (the right
    // edge left to right), so the same item keeps its distance from that edge
    // on every display. Moves a separator frame from the display AppKit drew it
    // on to the one an item was listed on, keeping that distance.
    static func projected(_ frame: CGRect, from source: MenuBarDisplay, to target: MenuBarDisplay, isLTR: Bool) -> CGRect {
        guard source != target else { return frame }
        let dx = isLTR ? target.appKitFrame.maxX - source.appKitFrame.maxX
                       : target.appKitFrame.minX - source.appKitFrame.minX
        return frame.offsetBy(dx: dx, dy: 0)
    }

    // Read with no always-hidden boundary, every app left of the arrow is hidden.
    // An app last read always hidden keeps that section: only a read with a
    // boundary can move an app between hidden and always hidden.
    static func keepingAlwaysHidden(_ read: [String: MenuBarSection],
                                    remembered: [String: MenuBarSection]) -> [String: MenuBarSection] {
        var kept = read
        for (bundle, section) in read where section == .hidden && remembered[bundle] == .alwaysHidden {
            kept[bundle] = .alwaysHidden
        }
        return kept
    }

    // Hidden system extras drop out of Accessibility, unlike apps' items. With
    // no system extra listed at all (the clock always is), Accessibility is not
    // answering, for one while the screen is locked: nothing counts as missing.
    static func missingSystemItems(_ expected: [String], in inventory: [MenuBarInventoryItem]) -> [String] {
        let present = Set(inventory.compactMap(\.systemIdentifier))
        guard !present.isEmpty else { return [] }
        return expected.filter { !present.contains($0) }
    }

    static func section(of frame: CGRect,
                        separatorFrame: CGRect,
                        alwaysHiddenSeparatorFrame: CGRect?,
                        isLTR: Bool) -> MenuBarSection {
        // Distance toward the arrow side: positive means on the visible side.
        func towardArrow(_ x: CGFloat, from boundary: CGRect) -> CGFloat {
            return isLTR ? x - boundary.midX : boundary.midX - x
        }
        if towardArrow(frame.midX, from: separatorFrame) > 0 {
            return .visible
        }
        if let alwaysHidden = alwaysHiddenSeparatorFrame,
           towardArrow(frame.midX, from: alwaysHidden) < 0 {
            return .alwaysHidden
        }
        return .hidden
    }
}
