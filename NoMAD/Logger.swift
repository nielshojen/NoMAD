//
//  Logger.swift
//  NoMAD
//
//  Created by Joel Rennich on 9/6/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import Foundation
import os

enum LogLevel: Int { case base = 0, info, notice, debug }

actor Logger {
    private let osLog = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.nomad.app",
                                  category: "NoMAD")
    private(set) var loglevel: LogLevel

    init() {
        if UserDefaults.standard.bool(forKey: Preferences.verbose) || CommandLine.arguments.contains("-v") {
            loglevel = .debug
            Task { await logit(.debug, message: "Debug logging enabled") }
        } else {
            loglevel = .base
        }
    }

    func logit(_ level: LogLevel, message: String) {
        guard level.rawValue <= loglevel.rawValue else { return }
        switch level {
        case .base:   osLog.error("BASE: \(message, privacy: .public)")
        case .info:   osLog.info("INFO: \(message, privacy: .public)")
        case .notice: osLog.notice("NOTICE: \(message, privacy: .public)")
        case .debug:  osLog.debug("DEBUG: \(message, privacy: .public)")
        }
    }

    // Nonisolated wrapper; note @escaping on the autoclosure
    nonisolated func log(_ level: LogLevel, _ message: @autoclosure () -> String) {
        let msg = message()                 // evaluate now (non-escaping)
        Task { await self.logit(level, message: msg) }
    }
}

let myLogger = Logger()
