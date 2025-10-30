//
//  Extensions.swift
//  NoMAD
//
//  Created by Boushy, Phillip on 10/4/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import AppKit
import Foundation

extension NSWindow {
    func forceToFrontAndFocus(_ sender: AnyObject?) {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(sender)
    }
}

extension String {
    var translate: String {
        Localizator.shared.translate(self)   // <- shared (not sharedInstance)
    }

    func trim() -> String {
        trimmingCharacters(in: .whitespaces) // or .whitespacesAndNewlines if you prefer
    }

    func containsIgnoringCase(_ find: String) -> Bool {
        range(of: find, options: .caseInsensitive) != nil
    }
}
