//
//  AccessibilityMenuBarInventory.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices

// Lists other apps' status items through public Accessibility API: every running
// app's AXExtrasMenuBar children, with the owning bundle from the process.
// Needs the Accessibility permission, and does not work inside the App Sandbox
// (the sandbox denies the mach-lookup to com.apple.axserver even when the
// permission is granted), so only the non-sandboxed direct build uses it.
final class AccessibilityMenuBarInventory: MenuBarInventoryProviding {
    private static let messagingTimeout: Float = 0.1
    // Apps that time out in the concurrent pass get one more read, alone and with
    // more time, so a busy app is not dropped from the allow list and hidden.
    private static let retryTimeout: Float = 0.5

    private typealias App = (pid: pid_t, bundleIdentifier: String?, name: String?, runsOutsideApplicationsFolder: Bool)

    private var hasRequestedAuthorization = false

    var isAuthorized: Bool {
        return AXIsProcessTrusted()
    }

    // Shows the system prompt once per launch; asking on every collapse would
    // nag while the user is still in System Settings.
    func requestAuthorization() {
        guard !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    // Accessibility round-trips to every app take about a second in total, so the
    // walk runs off the main thread.
    func snapshot(completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps: [App] = NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier != ownPID && Self.mayOwnStatusItems(bundleURL: $0.bundleURL, bundleIdentifier: $0.bundleIdentifier) }
            .map { (pid: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier, name: $0.localizedName,
                    runsOutsideApplicationsFolder: Self.runsOutsideApplicationsFolder($0.bundleURL)) }
        DispatchQueue.global(qos: .userInitiated).async {
            let start = Date()
            let items = Self.statusItems(of: apps)
            let ownItemsListed = Self.listsStatusItems(pid: ownPID)
            let menuBarHidden = MenuBarHiddenRead.isHidden(items: items, ownItemsListed: ownItemsListed)
            NSLog("NativeVisibility: inventory of \(apps.count) apps took \(Int(Date().timeIntervalSince(start) * 1000)) ms; own items listed \(ownItemsListed.map(String.init) ?? "unknown"), menu bar hidden \(menuBarHidden)")
            DispatchQueue.main.async { [weak self] in
                self?.menuBarWasHiddenAtLastSnapshot = menuBarHidden
                completion(items)
            }
        }
    }

    private(set) var menuBarWasHiddenAtLastSnapshot = false

    // The same read for one app that just started, with the longer timeout. A
    // timeout answers empty so the caller reads again; an app that shows
    // Accessibility nothing answers one unreadable item, as the full read does.
    func snapshot(pid: pid_t, completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        guard let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated,
              Self.mayOwnStatusItems(bundleURL: running.bundleURL, bundleIdentifier: running.bundleIdentifier) else {
            return completion([])
        }
        let app: App = (pid: pid, bundleIdentifier: running.bundleIdentifier, name: running.localizedName,
                        runsOutsideApplicationsFolder: Self.runsOutsideApplicationsFolder(running.bundleURL))
        DispatchQueue.global(qos: .userInitiated).async {
            let items: [MenuBarInventoryItem]
            switch Self.read(app, timeout: Self.retryTimeout) {
            case .items(let read):
                items = read
            case .timedOut:
                items = []
            case .refused:
                items = app.bundleIdentifier.map {
                    [MenuBarInventoryItem(bundleIdentifier: $0, frame: .zero, isUnreadable: true, ownerName: app.name,
                                          runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)]
                } ?? []
            }
            DispatchQueue.main.async { completion(items) }
        }
    }

    // The apps that just started, read together: one walk of MenuBarAgent, which
    // finds an allowed app's items also while the menu bar is auto-hidden (the
    // app's own AXExtrasMenuBar is empty then, measured on 27.2). Only an app
    // run from outside an Applications folder, which macOS hides although it is
    // allowed (#521), so MenuBarAgent never lists it, is also read on its own:
    // an app that starts a dozen helpers would otherwise cost a dozen reads,
    // some of them timeouts, on every tick.
    func snapshot(pids: [pid_t], completion: @escaping ([pid_t: [MenuBarInventoryItem]]) -> Void) {
        let apps: [App] = pids.compactMap { pid in
            guard let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated,
                  Self.mayOwnStatusItems(bundleURL: running.bundleURL, bundleIdentifier: running.bundleIdentifier) else { return nil }
            return (pid: pid, bundleIdentifier: running.bundleIdentifier, name: running.localizedName,
                    runsOutsideApplicationsFolder: Self.runsOutsideApplicationsFolder(running.bundleURL))
        }
        guard !apps.isEmpty else { return completion([:]) }
        DispatchQueue.global(qos: .utility).async {
            let drawn = MenuBarAgentItems.read(owners: Set(apps.map(\.pid)))
            var found: [pid_t: [MenuBarInventoryItem]] = [:]
            for app in apps {
                if let frames = drawn[app.pid], !frames.isEmpty {
                    found[app.pid] = frames.map {
                        MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: $0, ownerName: app.name,
                                             runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)
                    }
                    continue
                }
                guard app.runsOutsideApplicationsFolder else {
                    found[app.pid] = []
                    continue
                }
                switch Self.read(app, timeout: Self.messagingTimeout) {
                case .items(let read):
                    found[app.pid] = read
                case .timedOut:
                    found[app.pid] = []
                case .refused:
                    found[app.pid] = app.bundleIdentifier.map {
                        [MenuBarInventoryItem(bundleIdentifier: $0, frame: .zero, isUnreadable: true, ownerName: app.name,
                                              runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)]
                    } ?? []
                }
            }
            DispatchQueue.main.async { completion(found) }
        }
    }

    // Whether a process's status items are in Accessibility right now. Read off
    // the main thread, so asking about Hidden Bar itself cannot wait on itself.
    // nil when the process did not answer.
    private static func listsStatusItems(pid: pid_t) -> Bool? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, retryTimeout)
        var barValue: CFTypeRef?
        let barError = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &barValue)
        if barError == .cannotComplete || barError == .apiDisabled { return nil }
        guard barError == .success, let bar = barValue else { return false }
        var childrenValue: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenValue)
        if childrenError == .cannotComplete { return nil }
        return !((childrenValue as? [AXUIElement])?.isEmpty ?? true)
    }

    // macOS 27 hides an app run from outside an Applications folder although its
    // bundle id is allowed (#521), as it does Hidden Bar's own arrow. Measured
    // with iStat Menus 7, whose LaunchAgent runs it from ~/Library/Application
    // Support: hidden on 27.0.1 and 27.2.1, kept when run from /Applications.
    // macOS's own processes are left out: SystemUIServer's extras are kept by
    // bundle, and sharingd (/usr/libexec) lists an item no one sees.
    static func runsOutsideApplicationsFolder(_ bundleURL: URL?,
                                              applicationFolders: [URL] = FileManager.default.urls(for: .applicationDirectory,
                                                                                                   in: .localDomainMask)) -> Bool {
        guard let url = bundleURL else { return false }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if ["/System/", "/usr/", "/Library/Apple/"].contains(where: path.hasPrefix) { return false }
        return !NativeVisibilityEngine.isInApplicationsFolder(url, applicationFolders: applicationFolders)
    }

    // Apps and bare executables (scripts, helpers without an Info.plist) can own
    // status items. Skipping XPC services and extensions (dozens of WebKit
    // helpers, each of which would sit out the timeout) cuts the walk from ~2.8s
    // to ~1s.
    static func mayOwnStatusItems(bundleURL: URL?, bundleIdentifier: String?) -> Bool {
        guard let url = bundleURL else { return bundleIdentifier == nil }
        return !["xpc", "appex"].contains(url.pathExtension)
    }

    // What one app's Accessibility read returned.
    enum AppRead: Equatable {
        case items([MenuBarInventoryItem])
        // The app did not answer within the messaging timeout.
        case timedOut
        // The app answers but exposes no Accessibility tree, so its items and
        // their positions cannot be read. Not read again.
        case refused
    }

    // An app element that lists attributes but not even a role has turned its
    // Accessibility off (Little Snitch on 27.2 lists only a frame); any AppKit or
    // SwiftUI app lists its role, whether or not it has menu-bar items.
    static func refusesAccessibility(attributeNames: [String]?) -> Bool {
        guard let names = attributeNames else { return false }
        return !names.contains(kAXRoleAttribute as String)
    }

    // Each app is an independent IPC round-trip, so they run concurrently; serial
    // walking made collapse lag by the sum of every app's latency. Results keep
    // the running-app order.
    private static func statusItems(of apps: [App]) -> [MenuBarInventoryItem] {
        return collect(count: apps.count,
                       read: { index, timeout in read(apps[index], timeout: timeout) },
                       unanswered: { index in
                           // Unknown items stay visible, wherever they sit: an app that
                           // never answered, or one that answers but shows Accessibility
                           // nothing (Little Snitch, #502), which otherwise is left out of
                           // the allow list and hidden on every collapse. Without a bundle
                           // id nothing could be allowed anyway, and such processes are
                           // mostly daemons.
                           let app = apps[index]
                           guard app.bundleIdentifier != nil else { return [] }
                           return [MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: .zero,
                                                        isUnreadable: true, ownerName: app.name,
                                                        runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)]
                       })
    }

    // Reads every app concurrently with the short timeout, then reads the apps
    // that timed out once more with the longer one. Under concurrent load a slow
    // app can miss the short timeout; dropping it would hide it on collapse even
    // when it sits in the visible section. An app that times out twice, or that
    // refuses Accessibility, gets the items `unanswered` returns for it.
    static func collect(count: Int, read: (Int, Float) -> AppRead,
                        unanswered: (Int) -> [MenuBarInventoryItem]) -> [MenuBarInventoryItem] {
        var results = [AppRead](repeating: .items([]), count: count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let result = read(index, messagingTimeout)
            lock.lock()
            results[index] = result
            lock.unlock()
        }
        let retry = results.indices.filter { results[$0] == .timedOut }
        if !retry.isEmpty {
            DispatchQueue.concurrentPerform(iterations: retry.count) { position in
                let index = retry[position]
                let result = read(index, retryTimeout)
                lock.lock()
                results[index] = result
                lock.unlock()
            }
            let stillMissing = retry.filter { results[$0] == .timedOut }.count
            NSLog("NativeVisibility: re-read \(retry.count) apps that timed out, \(stillMissing) still missing")
        }
        return results.indices.flatMap { index -> [MenuBarInventoryItem] in
            if case .items(let items) = results[index] { return items }
            return unanswered(index)
        }
    }

    private static func read(_ app: App, timeout: Float) -> AppRead {
        let element = AXUIElementCreateApplication(app.pid)
        // The default timeout is several seconds per app, and one busy or hung
        // app then stalls the collapse (measured: ~18s on a normal session).
        AXUIElementSetMessagingTimeout(element, timeout)
        var barValue: CFTypeRef?
        let barError = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &barValue)
        if barError == .cannotComplete { return .timedOut }
        guard barError == .success, let bar = barValue else {
            var names: CFArray?
            let namesError = AXUIElementCopyAttributeNames(element, &names)
            return refusesAccessibility(attributeNames: namesError == .success ? names as? [String] : nil) ? .refused : .items([])
        }
        var childrenValue: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenValue)
        if childrenError == .cannotComplete { return .timedOut }
        guard childrenError == .success, let children = childrenValue as? [AXUIElement] else { return .items([]) }
        let isSystemOwner = app.bundleIdentifier.map(MenuBarLayoutResolver.systemItemOwners.contains) ?? false
        return .items(children.map { child in
            guard let frame = frame(of: child) else {
                return MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: .zero,
                                            isUnreadable: true, ownerName: app.name,
                                            runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)
            }
            return MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: frame,
                                        systemIdentifier: isSystemOwner ? identifier(of: child) : nil,
                                        ownerName: app.name,
                                        runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)
        })
    }

    // On 27.2 a system extra is a hosting view whose one child, the menu bar
    // item, carries the identifier (com.apple.menuextra.clock...).
    private static func identifier(of element: AXUIElement) -> String? {
        if let identifier = string(element, "AXIdentifier") {
            return identifier
        }
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let child = (childrenValue as? [AXUIElement])?.first else { return nil }
        return string(child, "AXIdentifier")
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    // Accessibility frames use a top-left origin, AppKit's bottom-left. Only the
    // horizontal position matters for sections, and x is the same in both.
    static func frame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }
}

// The status items MenuBarAgent draws, by owning process. macOS 27 draws every
// app's item itself, in one window per display and Space, and lists them while
// the menu bar is auto-hidden too. Only the apps the held restriction shows
// have an item there: an app it hides has none, also while the bar is on
// screen (measured on 27.2). Frames are Accessibility frames (top-left origin,
// global). A walk takes about 15 ms (ten windows, 110 items, measured).
enum MenuBarAgentItems {
    static let bundleIdentifier = "com.apple.MenuBarAgent"
    // MenuBarAgent can stall while it relays out; every element gets this
    // short timeout instead of the multi-second default.
    static let messagingTimeout: Float = 0.5

    // `owners`: the processes to report, nil for every one. `everyBar` false
    // keeps each owner's items from the first window that lists it, which is
    // enough to know an app has an icon; true keeps one copy per distinct frame
    // (one per display), for drawing over them. Walks Accessibility
    // synchronously: call it off the main thread.
    static func read(owners: Set<pid_t>? = nil, everyBar: Bool = false) -> [pid_t: [CGRect]] {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else { return [:] }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var found: [pid_t: [CGRect]] = [:]
        for window in children(of: app, attribute: kAXWindowsAttribute) {
            var bar: [pid_t: [CGRect]] = [:]
            for item in children(of: window, attribute: kAXChildrenAttribute) {
                guard let pid = owner(of: item), owners?.contains(pid) ?? true,
                      everyBar || found[pid] == nil,
                      let frame = AccessibilityMenuBarInventory.frame(of: item),
                      frame.width > 0, frame.height > 0 else { continue }
                bar[pid, default: []].append(frame)
            }
            for (pid, frames) in bar {
                let kept = found[pid] ?? []
                found[pid] = kept + frames.filter { !kept.contains($0) }
            }
            if !everyBar, let owners, owners.isSubset(of: Set(found.keys)) { break }
        }
        return found
    }

    private static func children(of element: AXUIElement, attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return [] }
        children.forEach { AXUIElementSetMessagingTimeout($0, messagingTimeout) }
        return children
    }

    // An app's item holds the owning app as a remote AXApplication child;
    // macOS's own extras hold a hosting view instead and have no owner here.
    private static func owner(of item: AXUIElement) -> pid_t? {
        for child in children(of: item, attribute: kAXChildrenAttribute) {
            var role: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &role) == .success,
                  role as? String == kAXApplicationRole as String else { continue }
            var pid: pid_t = 0
            guard AXUIElementGetPid(child, &pid) == .success, pid > 0 else { continue }
            return pid
        }
        return nil
    }
}
