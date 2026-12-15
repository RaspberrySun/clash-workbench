//
//  TerminalCleanUpAction.swift
//  ClashX
//
//  Created by yicheng on 2023/9/5.
//  Copyright © 2023 west2online. All rights reserved.
//

import AppKit
import Foundation
import RxSwift

enum TerminalConfirmAction {
    static func run() -> NSApplication.TerminateReply {
        guard AppDelegate.shared.ownsRuntimeControl else { return .terminateNow }
        guard !AppDelegate.shared.isTerminating else { return .terminateLater }
        guard confirmAction() else {
            return .terminateCancel
        }
        // A remembered switch or another client's listener on the same port
        // does not establish ownership for an unprivileged local session.
        let localOnly = Paths.isWorkbenchEdition && WorkbenchProxySession.current == nil &&
            !PrivilegedHelperManager.shared.isHelperCheckFinished.value &&
            !UserDefaults.standard.bool(forKey: SystemProxyOperationPolicy.savedSnapshotValidityKey)
        let policy = TerminationCleanupPolicy.make(observation: TerminationCleanupObservation(
            enhancedModeActive: AppDelegate.shared.isEnhancedModeCleanupRequired,
            proxyPortAutoSet: ConfigManager.shared.proxyPortAutoSet,
            isProxySetByOther: ConfigManager.shared.isProxySetByOtherVariable.value,
            currentSystemSetToClash: NetworkChangeNotifier.isCurrentSystemSetToClash(looser: true),
            hasInterfaceProxySetToClash: NetworkChangeNotifier.hasInterfaceProxySetToClash(),
            preserveSystemProxyForFailClosed: Settings.claudeProxyLockEnabled || localOnly
        ))
        AppDelegate.shared.prepareForTerminationCleanup()
        if !policy.shouldWait {
            Logger.log("Clash Workbench quit without clean waiting")
            return .terminateNow
        }

        DispatchQueue.main.async {
            if let statusItem = AppDelegate.shared.statusItem, statusItem.menu != nil {
                let quittingMenu = NSMenu()
                let quittingItem = NSMenuItem(
                    title: NSLocalizedString("Quitting…", comment: ""),
                    action: nil,
                    keyEquivalent: ""
                )
                quittingItem.isEnabled = false
                quittingMenu.addItem(quittingItem)
                statusItem.menu = quittingMenu
            }
        }

        performCleanup(policy)
        return .terminateLater
    }

    // Retry within the original AppKit request. Calling terminate() from a
    // main-queue block can trap the queue in AppKit's termination loop, so
    // neither helper callbacks nor the timeout can reach the pending reply.
    private static func performCleanup(_ policy: TerminationCleanupPolicy) {
        let group = DispatchGroup()
        var proxyCleanupSucceeded = !policy.cleanSystemProxy
        var enhancedCleanupSucceeded = !policy.cleanEnhancedMode

        if policy.cleanEnhancedMode {
            Logger.log("Clash Workbench quit need clean Enhanced Mode")
            group.enter()
            AppDelegate.shared.cleanupEnhancedModeForTermination { error in
                enhancedCleanupSucceeded = error == nil
                if let error {
                    Logger.log("Clash Workbench quit could not confirm core cleanup: \(error)", level: .error)
                }
                group.leave()
            }
        }

        if policy.cleanSystemProxy {
            Logger.log("Clash Workbench quit need clean proxy setting")
            group.enter()

            SystemProxyManager.shared.restoreForTermination { success in
                proxyCleanupSucceeded = success
                group.leave()
            }
        }

        let terminationSettlement = ManagedOperationSettlement<Bool> { succeeded in
            DispatchQueue.main.async {
                if succeeded || (enhancedCleanupSucceeded && proxyCleanupSucceeded) {
                    NSApp.reply(toApplicationShouldTerminate: true)
                    return
                }
                switch confirmFailureChoice() {
                case .retry:
                    let remaining = policy.remaining(
                        enhancedModeRestored: enhancedCleanupSucceeded,
                        systemProxyRestored: proxyCleanupSucceeded
                    )
                    // A helper may have finished while the warning was open.
                    if remaining.shouldWait {
                        performCleanup(remaining)
                    } else {
                        NSApp.reply(toApplicationShouldTerminate: true)
                    }
                case .quitAnyway:
                    NSApp.reply(toApplicationShouldTerminate: true)
                case .stayOpen:
                    AppDelegate.shared.cancelTerminationCleanup()
                    NSApp.reply(toApplicationShouldTerminate: false)
                }
            }
        }
        // Include an in-flight capture/enable followed by restore and readback.
        // These XPC stages each have their own eight-second deadline.
        terminationSettlement.scheduleTimeout(after: 40, queue: .main, outcome: { false })
        group.notify(queue: .main) {
            Logger.log("Clash Workbench quit cleanup completed: proxy success=\(proxyCleanupSucceeded), core success=\(enhancedCleanupSucceeded)")
            _ = terminationSettlement.finish(proxyCleanupSucceeded && enhancedCleanupSucceeded)
        }

        Logger.log("Clash Workbench quit wait for clean up")
    }

    /// Asked on the main queue after cleanup could not be confirmed. The app is
    /// activated first: as a menu-bar app its modal would otherwise open behind
    /// other windows and look like a hang.
    private static func confirmFailureChoice() -> TerminationCleanupFailureChoice {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.icon = NSApp.applicationIconImage
        alert.alertStyle = .warning
        alert.messageText = NSLocalizedString("Clash Workbench could not finish restoring network settings.", comment: "")
        alert.informativeText = NSLocalizedString(
            "You can retry, or quit anyway. If you quit anyway, Clash Workbench will continue restoring on the next launch.",
            comment: ""
        )
        alert.addButton(withTitle: NSLocalizedString("Retry", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Quit Anyway", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Keep Clash Workbench Open", comment: ""))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .retry
        case .alertSecondButtonReturn: return .quitAnyway
        default: return .stayOpen
        }
    }

    static func confirmAction() -> Bool {
        if NSApp.activationPolicy() == .regular {
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("Quit Clash Workbench?", comment: "")
            alert.informativeText = NSLocalizedString("The active connections will be interrupted.", comment: "")
            alert.alertStyle = .informational
            alert.addButton(withTitle: NSLocalizedString("Quit", comment: ""))
            alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
            return alert.runModal() == .alertFirstButtonReturn
        }
        return true
    }
}
