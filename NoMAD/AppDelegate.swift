//
//  AppDelegate.swift
//  NoMAD
//
//  Created by Joel Rennich on 7/8/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import Cocoa
import SystemConfiguration
import UserNotifications

// Keep only the name globally; construct Notification instances when needed.
extension Notification.Name {
    static let updateNow = Notification.Name("updateNow")
}

@main
class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {

    var refreshTimer: Timer?
    var refreshActivity: NSBackgroundActivityScheduler?

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        myLogger.log(.base, "---NoMAD Initialized---")

        let info = Bundle.main.infoDictionary ?? [:]
        let version = String(describing: info["CFBundleShortVersionString"] ?? "unknown")
        let build   = String(describing: info["CFBundleVersion"] ?? "unknown")
        myLogger.log(.base, "NoMAD version: \(version)")
        myLogger.log(.base, "NoMAD build: \(build)")
        myLogger.log(.debug, "Current app preferences: \(UserDefaults.standard.dictionaryRepresentation())")

        // Prepare UserNotifications (authorization + categories)
        configureUserNotifications()

        // Network state change callback
        let changed: SCDynamicStoreCallBack = { _, _, _ in
            myLogger.log(.base, "State change, checking things.")
            NotificationQueue.default.enqueue(Notification(name: .updateNow), postingStyle: .now)

            if #available(macOS 10.12, *) {
                Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { _ in
                    myLogger.log(.base, "State change, checking things again.")
                    NotificationQueue.default.enqueue(Notification(name: .updateNow), postingStyle: .now)
                }
            } else {
                // Fallback: block ~5s on the current runloop
                let start = Date()
                while abs(start.timeIntervalSinceNow) < 5 {
                    RunLoop.current.run(mode: .default, before: .distantFuture)
                }
                myLogger.log(.base, "State change, checking things again.")
                NotificationQueue.default.enqueue(Notification(name: .updateNow), postingStyle: .now)
            }

            // Optional external action
            if let action = UserDefaults.standard.string(forKey: Preferences.stateChangeAction),
               !action.isEmpty {
                myLogger.log(.base, "Firing State Change Action")
                _ = cliTask(action + " &") // explicitly ignore result
            }
        }

        var ctx = SCDynamicStoreContext(version: 0, info: nil, retain: nil, release: nil, copyDescription: nil)
        if let store = SCDynamicStoreCreate(kCFAllocatorDefault,
                                            "com.trusourcelabs.networknotification" as CFString,
                                            changed,
                                            &ctx) {
            let keys: [CFString] = ["State:/Network/Global/IPv4" as CFString,
                                    "State:/Network/Global/IPv6" as CFString]
            SCDynamicStoreSetNotificationKeys(store, nil, keys as CFArray)

            if let src = SCDynamicStoreCreateRunLoopSource(kCFAllocatorDefault, store, 0) {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .defaultMode)
                // No CFRunLoopRun(); AppKit already runs the main loop.
            }
        }

        scheduleTimer()
        awakeFromNib()
    }

    func applicationWillTerminate(_ aNotification: Notification) {
        refreshActivity?.invalidate()
        refreshTimer?.invalidate()
    }

    @MainActor @objc
    func sendUpdateMessage() {
        myLogger.log(.base, "It's been a while, checking things.")
        NotificationQueue.default.enqueue(Notification(name: .updateNow), postingStyle: .now)
    }

    /// Schedule our update notification to fire every ~15 minutes.
    func scheduleTimer() {
        if #available(macOS 10.12, *) {
            let scheduler = NSBackgroundActivityScheduler(identifier: "com.trusourcelabs.updatecheck")
            scheduler.repeats = true
            scheduler.interval = 15 * 60
            scheduler.tolerance = 1.5 * 60

            // `schedule` takes a @Sendable closure — avoid capturing self directly.
            scheduler.schedule { [weak self] completion in
                Task { @MainActor in
                    self?.sendUpdateMessage()
                    completion(.finished)
                }
            }
            self.refreshActivity = scheduler
        } else {
            let timer = Timer.scheduledTimer(timeInterval: 15 * 60,
                                             target: self,
                                             selector: #selector(sendUpdateMessage as () -> Void),
                                             userInfo: nil,
                                             repeats: true)
            timer.tolerance = 1.5 * 60
            self.refreshTimer = timer
        }
    }

    // MARK: - UserNotifications setup

    private func configureUserNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        // Define actions
        let changePasswordAction = UNNotificationAction(identifier: "ACTION_CHANGE_PASSWORD",
                                                        title: "NoMADMenuController-ChangePassword".translate,
                                                        options: [.foreground])
        let signInAction = UNNotificationAction(identifier: "ACTION_SIGN_IN",
                                                title: "SignIn".translate,
                                                options: [.foreground])
        let ignoreAction = UNNotificationAction(identifier: "ACTION_IGNORE",
                                                title: "UserInformation-Ignore".translate,
                                                options: [])

        // Category used for most NoMAD actionable notifications
        let nomadCategory = UNNotificationCategory(identifier: "NOMAD_CATEGORY",
                                                   actions: [changePasswordAction, signInAction, ignoreAction],
                                                   intentIdentifiers: [],
                                                   options: [])

        center.setNotificationCategories([nomadCategory])

        // Request authorization
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                myLogger.log(.base, "UNUserNotification authorization error: \(error.localizedDescription)")
            } else {
                myLogger.log(.debug, "UNUserNotification authorization granted: \(granted)")
            }
        }
    }

    // Show banners even when app is frontmost (optional but typical for menu bar apps)
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    // We keep action handling inside NoMADMenuController (where the UI windows live),
    // so we don’t do anything here beyond allowing presentation. The controller
    // also sets itself as delegate; UNUserNotificationCenter supports multiple delegates poorly,
    // but whichever sets last wins. This delegate is mainly for early app lifecycle.
}
