//
//  KeychainUtil.swift
//  NoMAD
//
//  Created by Joel Rennich on 8/7/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//
//  Updated by Niels Højen on 9/19/25
//
// class to manage all keychain interaction

import Foundation
import Security

struct certDates {
    var serial: String
    var expireDate: Date
}

enum KeychainError: Error {
    case notFound
    case invalidData
    case unhandled(OSStatus)
}

class KeychainUtil {

    // Properties

    var myErr: OSStatus = errSecSuccess
    let serviceName = "NoMAD"

    // Track the last item we looked up so deletePassword() can still be parameterless
    private var lastAccount: String?
    private var lastService: String?

    // Legacy field kept for compatibility with callers (no longer used with SecItem*)
    var myKeychainItem: SecKeychainItem?

    init() {}

    // Find existing account password

    func findPassword(_ name: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: name,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        myErr = status

        guard status == errSecSuccess else {
            if status == errSecItemNotFound { throw NoADError.noStoredPassword }
            throw KeychainError.unhandled(status)
        }

        guard
            let data = item as? Data,
            let password = String(data: data, encoding: .utf8)
        else {
            throw KeychainError.invalidData
        }

        // Remember for deletePassword()
        lastAccount = name
        lastService = serviceName

        return password
    }

    // Set password

    @discardableResult
    func setPassword(_ name: String, pass: String) -> OSStatus {
        // First, try to add
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: name,
            kSecValueData as String: Data(pass.utf8)
        ]
        let status = SecItemAdd(attrs as CFDictionary, nil)

        if status == errSecDuplicateItem {
            // If it exists, update instead
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName,
                kSecAttrAccount as String: name
            ]
            let update: [String: Any] = [
                kSecValueData as String: Data(pass.utf8)
            ]
            let uStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            myErr = uStatus
            return uStatus
        } else {
            myErr = status
            return status
        }
    }

    // Update password (preserves your original behavior)

    func updatePassword(_ name: String, pass: String) -> Bool {
        // Your legacy behavior tried find -> delete -> set; keep that shape
        if (try? findPassword(name)) != nil {
            _ = deletePassword() // ignore status; we'll attempt a set regardless
        }
        myErr = setPassword(name, pass: pass)
        if myErr == errSecSuccess {
            return true
        } else {
            myLogger.log(.base,"Unable to update keychain password. OSStatus=\(myErr)")
            return false
        }
    }

    // Delete the password from the keychain

    @discardableResult
    func deletePassword() -> OSStatus {
        guard let account = lastAccount else {
            myErr = errSecItemNotFound
            return myErr
        }
        let service = lastService ?? serviceName

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)
        myErr = status
        return status
    }

    // Check if default Keychain is locked (no deprecated SecKeychain APIs)

    func checkLockedKeychain() -> Bool {
        // We probe with a harmless query to infer lock state.
        // Query something that likely doesn't exist, but is valid.
        let probeQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            // Use our service to stay scoped, any account string is fine.
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: "__NoMAD_LockProbe__",
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: false
        ]

        let status = SecItemCopyMatching(probeQuery as CFDictionary, nil)
        myErr = status

        switch status {
        case errSecSuccess, errSecItemNotFound:
            // Query executed; keychain is unlocked.
            myLogger.log(.debug,"Keychain is unlocked")
            return false
        case errSecInteractionNotAllowed:
            // Common when keychain is locked.
            myLogger.log(.debug,"Keychain is locked")
            return true
        default:
            // On any unexpected status, assume locked to be safe.
            myLogger.log(.debug,"Error probing Keychain (status=\(status)); assuming locked.")
            return true
        }
    }

    // Convenience

    func findAndDelete(_ name: String) -> Bool {
        do {
            _ = try findPassword(name)
        } catch {
            return false
        }
        return deletePassword() == errSecSuccess
    }

    // Certificate utilities

    func findCertExpiration(_ identifier: String, defaultNamingContext: String) -> Date? {
        var matchingCerts = [certDates]()
        var lastExpire = Date.distantPast

        // Search identities with private keys; return all matches
        let identitySearchDict: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]

        var searchReturn: CFTypeRef?
        myErr = SecItemCopyMatching(identitySearchDict as CFDictionary, &searchReturn)
        if myErr != errSecSuccess {
            myLogger.log(.base,"Error getting Certificates. OSStatus=\(myErr)")
            return nil
        }

        guard let identities = searchReturn as? [SecIdentity], !identities.isEmpty else {
            myLogger.log(.info,"No certificates found.")
            return nil
        }

        for identity in identities {
            var cert: SecCertificate?
            myErr = SecIdentityCopyCertificate(identity, &cert)
            if myErr != errSecSuccess || cert == nil {
                myLogger.log(.base,"Error getting Certificate references. OSStatus=\(myErr)")
                return nil
            }

            guard let values = SecCertificateCopyValues(cert!, nil, nil) as? [CFString: Any] else { continue }

            // Subject Alternative Name OID 2.5.29.17
            if let sanDict = values["2.5.29.17" as CFString] as? [String: Any],
               let sanValues = sanDict["value"] as? [[String: Any]] {

                for entry in sanValues {
                    // Label "1.3.6.1.4.1.311.20.2.3" (MS UPN / NT Principal)
                    if let label = entry["label"] as? String,
                       label == "1.3.6.1.4.1.311.20.2.3",
                       let principal = entry["value"] {

                        myLogger.log(.debug,"Certificate NT Principal: \(principal)")

                        if String(describing: principal) == identifier {
                            myLogger.log(.debug,"Found cert match")

                            // Expiration: 2.5.29.24
                            if let expireDict = values["2.5.29.24" as CFString] as? [String: Any],
                               let expireDate = expireDict["value"] as? Date {

                                // Serial: 2.16.840.1.113741.2.1.1.1.3 (as in original code)
                                var serialString = "unknown"
                                if let serialDict = values["2.16.840.1.113741.2.1.1.1.3" as CFString] as? [String: Any],
                                   let serial = serialDict["value"] as? String {
                                    serialString = serial
                                }

                                matchingCerts.append(certDates(serial: serialString, expireDate: expireDate))

                                if lastExpire < expireDate {
                                    lastExpire = expireDate
                                }
                            }
                        } else {
                            myLogger.log(.debug,"Certificate doesn't match current user principal.")
                        }
                    }
                }
            }
        }

        myLogger.log(.debug,"Found \(matchingCerts.count) certificates.")
        myLogger.log(.debug,"Found certificates: \(matchingCerts)")
        return lastExpire == .distantPast ? nil : lastExpire
    }
}
