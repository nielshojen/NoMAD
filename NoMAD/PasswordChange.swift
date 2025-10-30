//
//  PasswordChange.swift
//  NoMAD
//
//  Created by Joel Rennich on 7/25/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

//
// Class to manage what the Password Change menu option does
// Mostly cloned from the GetHelp class
//

import Foundation
import AppKit

final class PasswordChange {

    /// Runs the configured password-change action.
    @MainActor
    func passwordChange() {
        let ud = UserDefaults.standard

        guard
            let kind = ud.string(forKey: Preferences.changePasswordType),
            let options = ud.string(forKey: Preferences.changePasswordOptions)
        else {
            myLogger.log(.debug, "Invalid PasswordChangeType or PasswordChangeOptions, defaulting to change via Kerberos.")
            return
        }

        switch kind {
        case "Task":
            let result = cliTask(options)
            myLogger.log(.base, "Password change task result: \(result)")

        case "URL":
            guard let expanded = subVariables(options) else {
                myLogger.log(.base, "Could not create password change URL (variables missing).")
                return
            }
            guard let url = URL(string: expanded) else {
                myLogger.log(.base, "Could not create password change URL (invalid string).")
                return
            }
            NSWorkspace.shared.open(url)

        case "App":
            // Fire-and-forget open of an app path (basic space escaping)
            let escaped = options.replacingOccurrences(of: " ", with: "\\ ")
            _ = cliTask("/usr/bin/open \(escaped)")

        case "None":
            myLogger.log(.base, "No password changes allowed.")

        default:
            if let url = URL(string: "https://www.apple.com/support") {
                NSWorkspace.shared.open(url)
            } else {
                myLogger.log(.base, "Could not create default support URL.")
            }
        }
    }

    /// Expands variables like `<<domain>>`, `<<fullname>>`, `<<serial>>`, `<<shortname>>` in a URL template.
    private func subVariables(_ template: String) -> String? {
        let ud = UserDefaults.standard

        guard
            let domain = ud.string(forKey: Preferences.aDDomain),
            let fullNameRaw = ud.string(forKey: Preferences.displayName),
            let shortName = ud.string(forKey: Preferences.userShortName)
        else {
            myLogger.log(.base, "Missing required preferences for password change URL.")
            return nil
        }

        // Percent-encode values for use in URL query context.
        let allowed = CharacterSet.urlQueryAllowed
        guard
            let fullName = fullNameRaw.addingPercentEncoding(withAllowedCharacters: allowed),
            let serial = getSerial().addingPercentEncoding(withAllowedCharacters: allowed)
        else {
            myLogger.log(.base, "Failed to percent-encode URL variables.")
            return nil
        }

        var url = template
        url = url.replacingOccurrences(of: "<<domain>>", with: domain)
        url = url.replacingOccurrences(of: "<<fullname>>", with: fullName)
        url = url.replacingOccurrences(of: "<<serial>>", with: serial)
        url = url.replacingOccurrences(of: "<<shortname>>", with: shortName)
        return url
    }
}
