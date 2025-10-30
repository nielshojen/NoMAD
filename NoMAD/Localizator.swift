//
//  Localizator.swift
//  NoMAD
//
//  Created by Boushy, Phillip on 10/6/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import Foundation

/// Concurrency-safe, immutable localizer that reads `Languages.plist` once.
struct Localizator: Sendable {
    static let shared = Localizator()

    private let table: [String: String]

    private init(bundle: Bundle = .main) {
        // Expected plist shape: { "SomeKey": { "value": "Localized text" }, ... }
        if let url = bundle.url(forResource: "Languages", withExtension: "plist"),
           let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {

            var flat: [String: String] = [:]
            flat.reserveCapacity(plist.count)

            for (k, v) in plist {
                if let dict = v as? [String: Any],
                   let value = dict["value"] as? String {
                    flat[k] = value
                }
            }
            self.table = flat
        } else {
            // If the file is missing, keep the table empty.
            self.table = [:]
            // Optionally: print or send to your logger here.
            // Task { await myLogger.log(.base, "Languages.plist not found") }
        }
    }

    /// Returns the localized string, or the key itself if missing.
    func translate(_ key: String) -> String {
        table[key] ?? key
    }
} 
