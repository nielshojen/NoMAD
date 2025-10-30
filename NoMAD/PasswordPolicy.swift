//
//  PasswordPolicy.swift
//  NoMAD Pro
//
//  Created by Joel Rennich on 5/5/17.
//  Copyright © 2017 NoMAD. All rights reserved.
//
//  Updated by Niels Højen on 9/19/25
//

import Foundation

// Immutable category sets are concurrency-safe
private let CAPS: Set<Character>    = Set("ABCDEFGHIJKLKMNOPQRSTUVWXYZ")
private let LOWERS: Set<Character>  = Set("abcdefghijklmnopqrstuvwxyz")
private let NUMBERS: Set<Character> = Set("1234567890")
// includes backslash and forward slash
private let SYMBOLS: Set<Character> = Set("!\"@#$%^&*()_-+={}[]|:;<>,.?~`\\/")

struct ComplexityPolicy {
    var minLength: Int
    var minUpperCase: Int
    var minLowerCase: Int
    var minNumber: Int
    var minSymbol: Int
    var minMatches: Int
    var excludeUsername: Bool
}

final class PasswordPolicy {

    var policyObject = ComplexityPolicy(
        minLength: 0, minUpperCase: 0, minLowerCase: 0,
        minNumber: 0, minSymbol: 0, minMatches: 0,
        excludeUsername: false
    )

    /// Accepts your original `[AnyHashable: Any]?` and parses safely.
    init(policy: [AnyHashable: Any]?) {
        guard let dict = policy else { return }

        func intFrom(_ any: Any) -> Int? {
            if let i = any as? Int { return i }
            if let n = any as? NSNumber { return n.intValue }
            if let s = any as? String { return Int(s) }
            return nil
        }
        func boolFrom(_ any: Any) -> Bool? {
            if let b = any as? Bool { return b }
            if let n = any as? NSNumber { return n.boolValue }
            if let s = any as? String {
                // Accept "true"/"false"/"1"/"0"
                let lower = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower == "true" || lower == "1" { return true }
                if lower == "false" || lower == "0" { return false }
            }
            return nil
        }

        for (k, v) in dict {
            guard let key = k as? String else { continue }
            switch key {
            case "minLength":
                if let x = intFrom(v) { policyObject.minLength = x }
            case "minUpperCase":
                if let x = intFrom(v) { policyObject.minUpperCase = x }
            case "minLowerCase":
                if let x = intFrom(v) { policyObject.minLowerCase = x }
            case "minNumber":
                if let x = intFrom(v) { policyObject.minNumber = x }
            case "minSymbol":
                if let x = intFrom(v) { policyObject.minSymbol = x }
            case "minMatches":
                if let x = intFrom(v) { policyObject.minMatches = x }
            case "excludeUsername":
                if let b = boolFrom(v) { policyObject.excludeUsername = b }
            default:
                myLogger.log(.debug, "Unable to set password policy: \(key)")
            }
        }
    }

    // Kept for symmetry; add checks if you want.
    func checkPolicy() { }

    /// Returns an empty string when the password satisfies the policy,
    /// otherwise a concatenated human-readable list of issues.
    func checkPassword(pass: String, username: String = "") -> String {
        var result = ""

        // Category counts (no .characters needed)
        let capsCount   = pass.filter { CAPS.contains($0) }.count
        let lowerCount  = pass.filter { LOWERS.contains($0) }.count
        let numberCount = pass.filter { NUMBERS.contains($0) }.count
        let symbolCount = pass.filter { SYMBOLS.contains($0) }.count

        var totalMatches = 0

        if pass.count < policyObject.minLength {
            result.append("Length requirement not met.\n")
        }

        if capsCount < policyObject.minUpperCase {
            result.append("Upper case character requirement not met.\n")
        } else { totalMatches += 1 }

        if lowerCount < policyObject.minLowerCase {
            result.append("Lower case character requirement not met.\n")
        } else { totalMatches += 1 }

        if numberCount < policyObject.minNumber {
            result.append("Numeric character requirement not met.\n")
        } else { totalMatches += 1 }

        if symbolCount < policyObject.minSymbol {
            result.append("Symbolic character requirement not met.\n")
        } else { totalMatches += 1 }

        // If minMatches is set, allow success when enough categories match and length is OK
        if policyObject.minMatches != 0,
           totalMatches >= policyObject.minMatches,
           pass.count >= policyObject.minLength {
            result = ""
        }

        if policyObject.excludeUsername, !username.isEmpty {
            // (optional) case-insensitive check is usually what you want:
            if pass.range(of: username, options: [.caseInsensitive]) != nil {
                result.append("Password can not contain user name.")
            }
        }

        return result
    }
}
