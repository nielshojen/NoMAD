//
//  PKINITER.swift
//  NoMAD
//
//  Created by Joel Rennich on 2/11/17.
//  Copyright © 2017 Trusource Labs. All rights reserved.
//

import Foundation
import AppKit   // needed for NSWorkspace

// Find out if PKINITER is stashed in the app bundle
func findPKINITer() -> Bool {
    let fm = FileManager.default
    guard let bundlePath = Bundle.main.resourcePath else {
        myLogger.log(.base, "Unable to get bundle resource path.")
        return false
    }
    let appPath = (bundlePath as NSString).appendingPathComponent("PKINITer.app")
    let exists = fm.fileExists(atPath: appPath)
    if exists {
        myLogger.log(.info, "Enabling PKINIT functionality")
    }
    return exists
}

// Launch PKINITer with the -nomad flag to slightly change behavior
func launchPKINITer() {
    guard let bundlePath = Bundle.main.resourcePath else {
        myLogger.log(.base, "Unable to get bundle resource path.")
        return
    }

    let userPrincipal = UserDefaults.standard.string(forKey: Preferences.userPrincipal) ?? ""
    let pkinitPathURL = URL(fileURLWithPath: bundlePath).appendingPathComponent("PKINITer.app")

    let config = NSWorkspace.OpenConfiguration()
    config.arguments = ["-nomad", "-n", userPrincipal]
    config.activates = true   // set to false if you want it hidden

    NSWorkspace.shared.openApplication(at: pkinitPathURL, configuration: config) { app, error in
        if let error = error {
            myLogger.log(.base, "Unable to launch PKINITer. Error: \(error)")
        } else {
            myLogger.log(.info, "Successfully launched PKINITer (\(app?.localizedName ?? "unknown")).")
        }
    }
}
