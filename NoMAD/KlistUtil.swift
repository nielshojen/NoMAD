//
//  KlistUtil.swift
//  NoMAD
//
//  Created by Joel Rennich on 7/18/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import Foundation

// Class to parse klist -v --json and return all tickets and times

// TODO: Handle multiple caches at the same time
// TODO: pack everything into one structure

struct Ticket {
    var Issued: Date
    var Expires: Date
    var Principal: String
}

class KlistUtil {

    // defaults

    var allTickets = [Ticket]()
    var principal = ""
    var short = ""
    var cache = ""
    var expire = Date()
    var issue = Date()
    var dateFormatter = DateFormatter()
    var state = true
    var rawTicket: Data = Data()
    var realm = ""

    init() {
        dateFormatter.locale = Locale(identifier: "en_US")
        dateFormatter.dateFormat = "yyyyMMddHHmmss"
        realm = UserDefaults.standard.string(forKey: "KerberosRealm") ?? ""
    }

    func getTicketJSON() {

        realm = UserDefaults.standard.string(forKey: "KerberosRealm") ?? ""
        myLogger.log(.debug, "Looking for tickets using realm: " + realm )
        dateFormatter.dateFormat = "yyyyMMddHHmmss"
        var rawJSON = cliTask("/usr/bin/klist --json")
        rawJSON = rawJSON.replacingOccurrences(of: "\\ ", with: " ")
        myLogger.log(.debug,  "Raw ticket cache: " + String(rawJSON))
        rawTicket = rawJSON.data(using: String.Encoding.utf8)!
        if returnAllTickets().contains("cache") {
            if returnAllTickets().contains("@" + realm ) {
                myLogger.log(.base, "Ticket found for domain: " + realm)
                state = true
            } else {
                myLogger.log(.base, "No ticket found for domain: " + realm)
                state = false
            }
        } else {
            myLogger.log(.base, "No tickets found.")
            state = false
        }
    }

    func getCacheListJSON() {
        dateFormatter.dateFormat = "yyyyMMddHHmmss"
        var rawJSON = cliTask("/usr/bin/klist -l --json")

        rawJSON = rawJSON.replacingOccurrences(of: "\\ ", with: " ")

        let rawCache = rawJSON.data(using: String.Encoding.utf8)!
        if returnAllTickets().contains("cache") {
            myLogger.log(.base, "Tickets found.")
            if returnAllTickets().contains("@" + UserDefaults.standard.string(forKey: "KerberosRealm")!) {
                myLogger.log(.base, "Ticket found for domain: " + UserDefaults.standard.string(forKey: "KerberosRealm")!)
                state = true
                UserDefaults.standard.set(state, forKey: Preferences.signedIn)

            } else {
                myLogger.log(.base, "No ticket found for domain: " + UserDefaults.standard.string(forKey: "KerberosRealm")!)
                state = false
                UserDefaults.standard.set(state, forKey: Preferences.signedIn)
            }
        } else {
            myLogger.log(.base, "No tickets found.")
            state = false
            UserDefaults.standard.set(state, forKey: Preferences.signedIn)
        }
    }

    func getDetails() {

        getTicketJSON()

        if state {

            // clear the previous tickets

            allTickets.removeAll()

            do {
                let jsonDict = try JSONSerialization.jsonObject(with: rawTicket, options: .mutableLeaves) as? [String: AnyObject]

                // ye haw lets downcast and iterate!

                cache = jsonDict?["cache"] as! String
                principal = jsonDict?["principal"] as! String
                
                if principal.contains("$@") {
                    myLogger.log(.base,  "Found kerberos ticket for machine account. Removing.")
                    // kill it with fire
                    cliTask("/usr/bin/kdestroy")
                    getDetails()
                }

                short = principal.replacingOccurrences(of: "@" + UserDefaults.standard.string(forKey: "KerberosRealm")!, with: "").trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                state = false

                if let tickets = jsonDict?["tickets"] as? [[String: AnyObject]] {
                    for ticket in tickets {
                        myLogger.log(.debug,  "Looking at ticket: " + String(describing: ticket))

                        if let tick = ticket["Principal"] as? String {
                            let issue = dateFormatter.date(from: (ticket["Issued"] as? String)!.replacingOccurrences(of: " ", with: "0"))
                            let expire = dateFormatter.date(from: (ticket["Expires"] as? String)!.replacingOccurrences(of: " ", with: "0"))
                            let myTicket = Ticket(Issued: issue!, Expires: expire!, Principal: tick )
                            myLogger.log(.debug,  "Appending ticket: " + String(describing: myTicket))
                            allTickets.append(myTicket) 
                            state = true
                        }
                    }
                }
            } catch {
                myLogger.log(.debug,  "No tickets found")
                state = false
                UserDefaults.standard.set(state, forKey: Preferences.signedIn)
            }
            getExpiration()

            // write out if we have tickets

            UserDefaults.standard.set(state, forKey: Preferences.signedIn)
        }

        func getPrincipal() -> String {
            if state {
                return principal
            } else {
                return "No Ticket"
            }
        }
    }

    func getExpiration() {
        if state {
            for ticket in allTickets {
                if ticket.Principal.contains("krbtgt") {
                    expire = ticket.Expires
                    myLogger.log(.debug, "Checking for expired tickets.")
                    // we need to check for an expired TGT and set state to false if we are

                    if expire.compare(Date()) == ComparisonResult.orderedAscending {
                        myLogger.log(.base, "Tickets are expired")
                        state = false
                    }
                    break
                }
            }
        } else {
            myLogger.log(.debug, "No tickets, so no need to look for expired tickets.")
        }
    }

    func getIssue() -> Date {
        if state {
            for ticket in allTickets {
                if ticket.Principal.contains("krbtgt") {
                    issue = ticket.Issued
                    return issue
                }
            }
        } else {
            return issue
        }
        return issue
    }
    
    func returnAllTickets() -> String {
        return String(data: rawTicket, encoding: String.Encoding.utf8)!
    }
    
    func returnCacheID() -> String {
        return cache
    }
}
