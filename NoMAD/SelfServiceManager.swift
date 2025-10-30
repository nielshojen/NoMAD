//
//  SelfServiceManager.swift
//  NoMAD
//
//  Created by Tom Nook on 11/29/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import Foundation

/// The software self-service apps that NoMAD can discover.
///
/// - casper: JAMF Software
/// - lanrev: HEAT Software
/// - munki: OpenSource Software
/// - custom: Filesystem path to a self-service app

enum SelfServiceType {
    case casper
    case lanrev
    case munki
    case custom
}

class SelfServiceManager {

    /// Checks for several Mac client management agents
    func discoverSelfService() -> SelfServiceType? {

        if let path = UserDefaults.standard.string(forKey: Preferences.selfServicePath),
           !path.isEmpty {
            myLogger.log(.info, "Using custom self-service path")
            return .custom
        } else if UserDefaults.standard.string(forKey: Preferences.selfServicePath) == "None" {
            return nil
        }

        let fm = FileManager.default

        if fm.fileExists(atPath: "/Applications/Self Service.app") {
            myLogger.log(.info, "Using Casper for Self Service")
            return .casper
        }
        if fm.fileExists(atPath: "/Library/Application Support/LANrev Agent/LANrev Agent.app/Contents/MacOS/LANrev Agent") {
            myLogger.log(.info, "Using LANRev for Self Service")
            return .lanrev
        }
        if fm.fileExists(atPath: "/Applications/Managed Software Center.app") {
            myLogger.log(.info, "Using Munki for Self Service")
            return .munki
        }
        return nil
    }
}
