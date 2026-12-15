//
//  AccessibilityPermission.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices

protocol AccessibilityTrustProviding {
    var isTrusted: Bool { get }
}

struct SystemAccessibilityTrust: AccessibilityTrustProviding {
    var isTrusted: Bool { return AXIsProcessTrusted() }
}

// macOS 27 native hiding reads the menu-bar sections through Accessibility.
// Without the permission a collapse hides nothing and the arrow looks broken, so
// this tells the UI when to explain it, and when a grant should retry the collapse.
final class AccessibilityPermission {
    // macOS posts this when any app's Accessibility grant changes.
    static let systemChangeNotification = Notification.Name("com.apple.accessibility.api")

    private let needsPermission: Bool
    private let trust: AccessibilityTrustProviding
    private let notifications: NotificationCenter
    private let recheckDelay: TimeInterval
    private var observer: NSObjectProtocol?
    private var wasTrusted: Bool

    // Called after every system notification, once the trust value has settled.
    var onChange: (() -> Void)?
    // Called only when this app's own permission went from missing to granted.
    var onRestored: (() -> Void)?

    // The legacy engine and the App Store build never need the permission.
    init(needsPermission: Bool,
         trust: AccessibilityTrustProviding = SystemAccessibilityTrust(),
         notifications: NotificationCenter = DistributedNotificationCenter.default(),
         recheckDelay: TimeInterval = 0.5) {
        self.needsPermission = needsPermission
        self.trust = trust
        self.notifications = notifications
        self.recheckDelay = recheckDelay
        wasTrusted = !needsPermission || trust.isTrusted
        guard needsPermission else { return }
        // The trust value lags the notification slightly, hence the delay.
        observer = notifications.addObserver(forName: Self.systemChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + self.recheckDelay) { [weak self] in
                self?.recheck()
            }
        }
    }

    deinit {
        if let observer = observer { notifications.removeObserver(observer) }
    }

    var isMissing: Bool {
        return needsPermission && !trust.isTrusted
    }

    // A click on the expanded arrow cannot hide anything without the permission;
    // opening Preferences, which explains it, beats a click that does nothing.
    func arrowClickOpensPreferences(isCollapsed: Bool) -> Bool {
        return !isCollapsed && isMissing
    }

    // Other apps' grant changes post the same notification; only a change of
    // this app's own permission from missing to granted retries the collapse.
    func recheck() {
        let isTrusted = !isMissing
        let restored = !wasTrusted && isTrusted
        wasTrusted = isTrusted
        onChange?()
        if restored { onRestored?() }
    }

    // The prompt adds Hidden Bar to the Accessibility list so the user only has to
    // flip the switch; the pane opens too, because the prompt shows at most once
    // per launch and is easy to dismiss.
    static func openSystemSettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Stale grant left by another signature

#if HIDDENBAR_SPARKLE
import Security

// macOS keeps an Accessibility grant together with the code requirement of the
// copy that was granted. After switching to a copy signed differently (the
// official release, then this build, or one ad-hoc build after another) the
// switch in System Settings still shows on, but AXIsProcessTrusted() stays false
// and flipping the switch does not help: only `tccutil reset` clears the record.
// This does that reset by itself, once per signature, so nobody has to open
// Terminal. The direct build is not sandboxed, so it may run tccutil.
enum StaleAccessibilityGrant {
    static let resetSignatureKey = "hb.accessibilityResetForSignature"

    // What a launch should do; a plain function so the rule is testable.
    static func shouldReset(isTrusted: Bool, signature: String?, lastResetSignature: String?) -> Bool {
        guard !isTrusted, let signature = signature else { return false }
        return signature != lastResetSignature
    }

    // Returns true when a stale record was reset, so the caller can ask again.
    @discardableResult
    static func resetIfNeeded(store: UserDefaults = AppDefaults.store) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        let signature = currentSignature()
        guard shouldReset(isTrusted: AXIsProcessTrusted(), signature: signature,
                          lastResetSignature: store.string(forKey: resetSignatureKey)) else { return false }
        guard let bundleID = Bundle.main.bundleIdentifier, runTCCUtilReset(bundleID: bundleID) else { return false }
        // Recorded only after a reset that worked: a later launch with the same
        // signature and still no grant is the user not having granted yet.
        store.set(signature, forKey: resetSignatureKey)
        NSLog("Accessibility: reset the grant left by another signature")
        return true
    }

    private static func runTCCUtilReset(bundleID: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", bundleID]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            NSLog("Accessibility: tccutil could not run: \(error)")
            return false
        }
    }

    // The designated requirement macOS stores with the grant: team and bundle id
    // for a signed copy, the code hash for an ad-hoc one.
    static func currentSignature() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code = code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode = staticCode else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess,
              let requirement = requirement else { return nil }
        var text: CFString?
        guard SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text = text else { return nil }
        return text as String
    }
}
#endif
