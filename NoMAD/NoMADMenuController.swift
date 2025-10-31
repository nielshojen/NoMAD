//
//  NoMADMenuController.swift
//  NoMAD
//
//  Created by Joel Rennich on 7/8/16.
//  Copyright © 2016 Trusource Labs. All rights reserved.
//

import Cocoa
import SecurityFoundation
import SystemConfiguration
import IOKit
import UserNotifications

// Error codes
enum NoADError: Error {
    case notConnected
    case notLoggedIn
    case noPasswordExpirationTime
    case ldapServerLookup
    case ldapNamingContext
    case ldapServerPasswordExpiration
    case ldapConnectionError
    case userPasswordSetDate
    case userHome
    case noStoredPassword
    case storedPasswordWrong
}

// bitwise convenience
prefix operator ~~

prefix func ~~(value: Int) -> Bool {
    return (value > 0) ? true : false
}

// DELETE these global initializations
// let preferencesWindow = PreferencesWindow()
// let passwordChangeWindow = PasswordChangeWindow()
// let loginWindow = LoginWindow()

@MainActor
class NoMADMenuController: NSObject, LoginWindowDelegate, PasswordChangeDelegate, PreferencesWindowDelegate, NSMenuDelegate, NSMenuItemValidation, @MainActor UNUserNotificationCenterDelegate {
    @objc
    // menu item connections
    @IBOutlet weak var NoMADMenu: NSMenu!
    @IBOutlet weak var NoMADMenuUserName: NSMenuItem!
    @IBOutlet weak var NoMADMenuPasswordExpires: NSMenuItem!
    @IBOutlet weak var NoMADMenuLogIn: NSMenuItem!
    @IBOutlet weak var NoMADMenuChangePassword: NSMenuItem!
    @IBOutlet weak var NoMADMenuLogOut: NSMenuItem!
    @IBOutlet weak var NoMADMenuLockScreen: NSMenuItem!
    @IBOutlet weak var NoMADMenuGetCertificate: NSMenuItem!
    @IBOutlet weak var NoMADMenuGetSoftware: NSMenuItem!
    @IBOutlet weak var NoMADMenuGetHelp: NSMenuItem!
    @IBOutlet weak var NoMADMenuHiddenItem1: NSMenuItem!
    @IBOutlet weak var NoMADMenuPreferences: NSMenuItem!
    @IBOutlet weak var NoMADMenuQuit: NSMenuItem!
    @IBOutlet weak var NoMADMenuSpewLogs: NSMenuItem!
    @IBOutlet weak var NoMADMenuGetCertificateDate: NSMenuItem!
    @IBOutlet weak var NoMADMenuTicketLife: NSMenuItem!
    @IBOutlet weak var NoMADMenuLogInAlternate: NSMenuItem!
    @IBOutlet weak var NoMADMenuSeperatorSoftwareAndHelp: NSMenuItem!
    @IBOutlet weak var NoMADMenuSeperatorTicketLife: NSMenuItem!

    let NoMADMenuHome = NSMenuItem()

    // Instance properties (class is @MainActor, so no need to mark each one)
    let preferencesWindow = PreferencesWindow()
    let passwordChangeWindow = PasswordChangeWindow()
    let loginWindow = LoginWindow()

    // menu bar icons
    var iconOnOn = NSImage()
    var iconOnOff = NSImage()
    var iconOffOff = NSImage()
    var myIconOn = NSImage()
    var myIconOff = NSImage()
    var myIconOnDark = NSImage()
    var myIconOffDark = NSImage()

    // Replaced NSUserNotificationCenter with UNUserNotificationCenter
    let userNotificationCenter = UNUserNotificationCenter.current()

    var originalGetCertificateMenu : NSMenuItem!
    var originalGetCertificateMenuDate : NSMenuItem!

    let userInformation = UserInformation()

    var lastStatusCheck = Date().addingTimeInterval(-5000)
    var firstRun = true
    var updateScheduled = false
    var updateRunning = false
    var menuAnimated = false

    var signInOffered = false

    // for PKINIT additions

    var PKINIT = false

    //let myShareMounter = ShareMounter()

    var menuAnimationTimer = Timer()
    var delayTimer = Timer()

    let myWorkQueue = DispatchQueue(label: "com.trusourcelabs.NoMAD.background_work_queue", attributes: [])
    let shareMounterQueue = DispatchQueue(label: "com.trusourcelabs.NoMAD.shareMounting", attributes: [])
    let reachCheckQueue = DispatchQueue(label: "com.trusourcelabs.NoMAD.reachability", attributes: [])

    var selfService: SelfServiceType?

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    
    let PKINITMenuItem = NSMenuItem()
    
    let myKeychainutil = KeychainUtil()

    /// Fired when the menu loads the first time
    override func awakeFromNib() {

        myLogger.log(.base, "---Starting NoMAD---")
        
        // check for locked keychains
        
        if myKeychainutil.checkLockedKeychain() && defaults.bool(forKey: Preferences.lockedKeychainCheck) {
            // notify on the keychain
            myLogger.log(.base, "Keychain is locked, showing notification.")
            keychainMinder.window?.forceToFrontAndFocus(nil)
        }
        
        while myKeychainutil.checkLockedKeychain() && defaults.bool(forKey: Preferences.lockedKeychainCheck) {
            // pause until Keychain is fixed
            myLogger.log(.base, "Waiting for keychain to unlock.")
            RunLoop.current.run(mode: RunLoop.Mode.default, before: Date.distantFuture)
        }

        // AppleEvents

        LSSetDefaultHandlerForURLScheme("nomad" as CFString, "com.trusourcelabs.NoMAD" as CFString)
        let eventManager = NSAppleEventManager.shared()

        eventManager.setEventHandler(self, andSelector: #selector(handleAppleEvent), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        
        // set up Icons - we need 2 sets of 2 for light and dark modes
        
        if defaults.string(forKey: Preferences.iconOn) != nil {
            myIconOn = NSImage.init(contentsOfFile: defaults.string(forKey: Preferences.iconOn)!)!
        } else {
            myIconOn = NSImage(named: "NoMAD-statusicon-on-on")!
        }
        
        if defaults.string(forKey: Preferences.iconOff) != nil {
            myIconOff = NSImage.init(contentsOfFile: defaults.string(forKey: Preferences.iconOff)!)!
        } else {
            myIconOff = NSImage(named: "NoMAD-statusicon-off-off")!
        }
        
        if defaults.string(forKey: Preferences.iconOnDark) != nil {
            myIconOnDark = NSImage.init(contentsOfFile: defaults.string(forKey: Preferences.iconOnDark)!)!
        } else {
            myIconOnDark = NSImage(named: "NoMAD-LogoAlternate-on")!
        }
        
        if defaults.string(forKey: Preferences.iconOffDark) != nil {
            myIconOffDark = NSImage.init(contentsOfFile: defaults.string(forKey: Preferences.iconOffDark)!)!
        } else {
            myIconOffDark = NSImage(named: "NoMAD-LogoAlternate-off")!
        }

        // check for Dark Mode

        if UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] == nil {
            if !defaults.bool(forKey: Preferences.caribouTime) {
                iconOnOn = myIconOn
                iconOnOff = NSImage(named: "NoMAD-statusicon-on-off")!
                iconOffOff = myIconOff
            } else {
                iconOnOn = NSImage(named: "NoMAD-Caribou-on")!
                iconOffOff = NSImage(named: "NoMAD-Caribou-off")!
            }
        } else {
            if !defaults.bool(forKey: Preferences.caribouTime) {
                iconOnOn = myIconOnDark
                //iconOnOff = NSImage(named: "NoMAD-statusicon-on-off")
                iconOffOff = myIconOffDark
            } else {
                iconOnOn = NSImage(named: "NoMAD-Caribou-dark-on")!
                iconOffOff = NSImage(named: "NoMAD-Caribou-dark-off")!
            }
        }

        let defaultPreferences = NSDictionary(contentsOf: Bundle.main.url(forResource: "DefaultPreferences", withExtension: "plist")!)
        defaults.register(defaults: defaultPreferences as! [String : Any])

        // Register for update notifications.
        NotificationCenter.default.addObserver(self, selector: #selector(doTheNeedfull), name: NSNotification.Name(rawValue: "updateNow"), object: nil)

        DistributedNotificationCenter.default.addObserver(self, selector: #selector(interfaceModeChanged), name: NSNotification.Name(rawValue: "AppleInterfaceThemeChangedNotification"), object: nil)

        loginWindow.delegate = self
        passwordChangeWindow.delegate = self
        preferencesWindow.delegate = self

        // Ensure delegate assignments occur on the main actor
        Task { @MainActor in
            // Set UNUserNotificationCenter delegate here to route actions to this controller
            self.userNotificationCenter.delegate = self
            // Allows us to force windows to show when menu clicked.
            self.NoMADMenu.delegate = self
        }

        // see if we should auto-configure
        setDefaults()

        // double check that we have a Kerberos Realm

        if defaults.string(forKey: Preferences.kerberosRealm) == "" || defaults.string(forKey: Preferences.kerberosRealm) == nil {
            defaults.set(defaults.string(forKey: Preferences.aDDomain)?.uppercased(), forKey: Preferences.kerberosRealm)
        }

        // if no preferences are set, we show the preferences pane
        if (defaults.string(forKey: Preferences.aDDomain) == "" ) {
            preferencesWindow.window!.forceToFrontAndFocus(nil)
        } else {
            doTheNeedfull()
        }

        // Add a PKINIT menu if PKINITer is in the bundle

        if findPKINITer() {

            // we have PKINITer so build the menu
            // TODO: translate these items

            PKINITMenuItem.title = "NoMADMenuController-SmartcardSignIn".translate
            PKINITMenuItem.toolTip = "NoMADMenuController-SignInWithSmartcard".translate
            PKINITMenuItem.action = #selector(smartcardSignIn)
            PKINITMenuItem.target = self
            PKINITMenuItem.isEnabled = true

            // add the menu

            NoMADMenu.insertItem(PKINITMenuItem, at: (NoMADMenu.index(of: self.NoMADMenuSeperatorTicketLife) + 1))

        }

        // set up some default menu items

        NoMADMenuPasswordExpires.title = defaults.string(forKey: Preferences.menuPasswordExpires) ?? ""

        // hide Sign out if asked

        if defaults.bool(forKey: Preferences.hideSignOut) {
            NoMADMenuLogOut.isHidden = true
        }

        // find out if a Self Service Solution exists - hide the menu item if it's not there
        myLogger.log(.notice, "Looking for Self Service applications")
        
        if !defaults.bool(forKey: Preferences.hideGetSoftware) {
        if let discoveredService = SelfServiceManager().discoverSelfService() {
            selfService = discoveredService
            if let menuTitle = defaults.string(forKey: Preferences.menuGetSoftware) {
                NoMADMenuGetSoftware.title = menuTitle
            }
        } else {
            NoMADMenuGetSoftware.isHidden = true
            myLogger.log(.info, "Not using Self Service.")
        }
        } else {
            NoMADMenuGetSoftware.isHidden = true
            myLogger.log(.info, "Not using Self Service.")
        }

        if defaults.bool(forKey: Preferences.hideHelp) {
            NoMADMenuGetHelp.isHidden = true
            myLogger.log(.info, "Not using Get Help.")
        } else {
            if let menuTitle = defaults.string(forKey: Preferences.menuGetHelp) {
                NoMADMenuGetHelp.title = menuTitle
            }
        }

        // hide divider if both getHelp and getSoftware are hidden

        if (NoMADMenuGetHelp.isHidden) && (NoMADMenuGetSoftware.isHidden) {
            NoMADMenuSeperatorSoftwareAndHelp.isHidden = true
        }

        // Hide Renew Tickets

        // wait for any updates to finish

        //while updateRunning {
        //RunLoop.current.run(mode: RunLoopMode.defaultRunLoopMode, before: Date.distantFuture)
        //}

        // configure Chrome

        if defaults.bool(forKey: Preferences.configureChrome) {
            configureChrome()
        }

        // hide the Quit button if told to

        if CommandLine.arguments.contains("-noquit") || defaults.bool(forKey: Preferences.hideQuit) {
            NoMADMenuQuit.isHidden = true
        }

        firstRun = false

        // set up menu titles w/translation
        NoMADMenuLockScreen.title = "Lock Screen".translate
        NoMADMenuChangePassword.title = defaults.string(forKey: Preferences.menuChangePassword) ?? "NoMADMenuController-ChangePassword".translate

        if defaults.bool(forKey: Preferences.hideLockScreen) {
            NoMADMenuLockScreen.isHidden = true
        }

        originalGetCertificateMenu = NoMADMenuGetCertificate
        originalGetCertificateMenuDate = NoMADMenuGetCertificateDate

        // determine if we should show the Password Change Menu Item
        if let showPasswordChange = defaults.string(forKey: Preferences.changePasswordType) {
            if showPasswordChange == "None" {
                NoMADMenuChangePassword.isHidden = true
            }
        }
    }

    // MARK: IBActions

    // Show the login window when the menu item is clicked
    @IBAction func NoMADMenuClickLogIn(_ sender: NSMenuItem) {

        if defaults.bool(forKey: Preferences.useKeychain) && (defaults.string(forKey: Preferences.lastUser) != "" ) {

            // check if there's a last user
            var myPass = ""
            var myErr: String?
            let userPrinc = defaults.string(forKey: Preferences.lastUser)! + "@" + defaults.string(forKey: Preferences.kerberosRealm)!

            do {
                myPass = try KeychainUtil().findPassword(userPrinc)
            } catch {
                loginWindow.window!.forceToFrontAndFocus(nil)
                return
            }

            let myKerbUtil = KerbUtil()
            myErr = myKerbUtil.getKerbCredentials(myPass, userPrinc)

            while ( !myKerbUtil.finished ) {
                RunLoop.current.run(mode: RunLoop.Mode.default, before: Date.distantFuture)
            }

            if myErr == nil {
                myLogger.log(.base, "Automatically logged in.")

                cliTask("/usr/bin/kswitch -p " +  userPrinc)

                // fire off the SignInCommand script if there is one
                if defaults.string(forKey: Preferences.signInCommand) != "" {
                    let myResult = cliTask(defaults.string(forKey: Preferences.signInCommand)!)
                    myLogger.log(.base, myResult)
                }
                return
            } else if (myErr?.contains("Preauthentication failed"))! {
                myLogger.log(.base, "Autologin password error.")
                // password failed, let's delete it so as to not fail again
                var myKeychainItem: SecKeychainItem?
                var myErr: OSStatus
                let serviceName = "NoMAD"
                var passLength: UInt32 = 0
                var passPtr: UnsafeMutableRawPointer? = nil
                let name = defaults.string(forKey: Preferences.lastUser)! + "@" + defaults.string(forKey: Preferences.kerberosRealm)!

                myErr = SecKeychainFindGenericPassword(nil,
                                                       UInt32(serviceName.count),
                                                       serviceName,
                                                       UInt32(name.count),
                                                       name,
                                                       &passLength,
                                                       &passPtr, &myKeychainItem)
                if (myErr == 0) {
                    SecKeychainItemDelete(myKeychainItem!)
                } else {
                    myLogger.log(.base, "Error deleting Keychain entry.")
                }
                // now show the window
                loginWindow.window!.forceToFrontAndFocus(nil)
                return
            } else  {
                myLogger.log(.base, "Error attempting to automatically log in.")
                loginWindow.window!.forceToFrontAndFocus(nil)
                return
            }
        }
        loginWindow.window!.forceToFrontAndFocus(nil)
    }

    // show the password change window when the menu item is clicked
    @IBAction func NoMADMenuClickChangePassword(_ sender: NSMenuItem) {
        if defaults.string(forKey: Preferences.changePasswordType) != "Kerberos"  {
            PasswordChange().passwordChange()
        } else {
            passwordChangeWindow.window!.forceToFrontAndFocus(nil)
        }
    }

    // kill the Kerb ticket when clicked
    @IBAction func NoMADMenuClickLogOut(_ sender: NSMenuItem) {

        // remove their password from the keychain if they're logging out
        if defaults.string(forKey: Preferences.lastUser) != "" && defaults.bool(forKey: Preferences.useKeychain) {
            var myKeychainItem: SecKeychainItem?
            var myErr: OSStatus
            let serviceName = "NoMAD"
            var passLength: UInt32 = 0
            var passPtr: UnsafeMutableRawPointer? = nil
            let name = defaults.string(forKey: Preferences.lastUser)! + "@" + defaults.string(forKey: Preferences.kerberosRealm)!

            myErr = SecKeychainFindGenericPassword(nil,
                                                   UInt32(serviceName.count),
                                                   serviceName,
                                                   UInt32(name.count),
                                                   name,
                                                   &passLength,
                                                   &passPtr, &myKeychainItem)

            if (myErr == 0) {
                SecKeychainItemDelete(myKeychainItem!)
            } else {
                myLogger.log(.base, "Error deleting Keychain entry.")
            }
        } else {
            //loginWindow.window!.forceToFrontAndFocus(nil)
        }

        cliTask("/usr/bin/kdestroy")

        // fire off the SignOutCommand script if there is one

        if defaults.string(forKey: Preferences.signOutCommand) != "" {
            let myResult = cliTask(defaults.string(forKey: Preferences.signInCommand)!)
            myLogger.log(LogLevel.base, myResult)
        }
        userInformation.connected = false
        lastStatusCheck = Date().addingTimeInterval(-5000)
        updateUserInfo()
    }

    // Sleep the screen when clicked
    @IBAction func NoMADMenuClickLockScreen(_ sender: NSMenuItem) {

        lockScreenImmediate()

        return

        //  cliTask("/System/Library/CoreServices/Menu\\ Extras/User.menu/Contents/Resources/CGSession -suspend")
        let registry: io_registry_entry_t = IORegistryEntryFromPath(kIOMasterPortDefault, "IOService:/IOResources/IODisplayWrangler")
        let _ = IORegistryEntrySetCFProperty(registry, "IORequestIdle" as CFString, kCFBooleanTrue as CFBoolean)
        IOObjectRelease(registry)

    }

    func lockScreenImmediate() -> Void {

        //
        // Thanks to @ftiff for this
        // www.github.com/ftiff
        //

        // Note: Private -- Do not use!
        // http://stackoverflow.com/questions/34669958/swift-how-to-call-a-c-function-loaded-from-a-dylib

        let libHandle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)
        let sym = dlsym(libHandle, "SACLockScreenImmediate")
        typealias myFunction = @convention(c) () -> Void
        let SACLockScreenImmediate = unsafeBitCast(sym, to: myFunction.self)
        SACLockScreenImmediate()
    }

    // gets a cert from the Windows CA
    @IBAction func NoMADMenuClickGetCertificate(_ sender: NSMenuItem) -> Void {
        getCert(true)
    }


    // opens up a self service portal - this should only be shown if Self Service exists on the machine
    @IBAction func NoMADMenuClickGetSoftware(_ sender: NSMenuItem) {
        guard let selfService = selfService else {
            myLogger.log(.info, "Not using Self Service.")
            return
        }

        switch selfService {
        case .casper:
            NSWorkspace.shared.launchApplication("/Applications/Self Service.app")
        case .lanrev:
            cliTask("/Library/Application\\ Support/LANrev\\ Agent/LANrev\\ Agent.app/Contents/MacOS/LANrev\\ Agent --ShowOnDemandPackages")
        case .munki:
            NSWorkspace.shared.launchApplication("/Applications/Managed Software Center.app")
        case .custom:
            cliTask("/usr/bin/open " + defaults.string(forKey: Preferences.selfServicePath)!)
        }
    }

    // this enagages help based upon preferences set
    @IBAction func NoMADMenuClickGetHelp(_ sender: NSMenuItem) {
        //startMenuAnimationTimer()
        GetHelp().getHelp()
        //stopMenuAnimationTimer()
    }

    // if specified by the preferences, this shows a CLI one-liner
    @IBAction func NoMADMenuClickHiddenItem1(_ sender: NSMenuItem) {
        myLogger.log(.base, "Executing command: " + defaults.string(forKey: Preferences.userCommandTask1)! )
        let myResult = cliTask(defaults.string(forKey: Preferences.userCommandTask1)!)
        myLogger.log(.base, myResult)
    }

    // shows the preferences window
    @IBAction func NoMADMenuClickPreferences(_ sender: NSMenuItem) {
        preferencesWindow.window!.forceToFrontAndFocus(nil)
    }

    // quit when asked
    @IBAction func NoMADMenuClickQuit(_ sender: NSMenuItem) {
        NSApplication.shared.terminate(self)
    }

    // show PKINITer when asked

    @objc func smartcardSignIn() {
        launchPKINITer()
    }

    func getCert(_ alerts: Bool) {

        var myResponse: Int?

        // TODO: check to see if the SSL Certs are trusted, otherwise we'll fail

        // pre-flight to ensure valid URL and template

        var certCATest = defaults.string(forKey: Preferences.x509CA) ?? ""
        let certTemplateTest = defaults.string(forKey: Preferences.template) ?? ""

        if ( certCATest != "" && certTemplateTest != "" ) {

            let lastExpireTemp = defaults.object(forKey: Preferences.lastCertificateExpiration) ?? ""
            var lastExpire: Date?

            if (String(describing: lastExpireTemp)) == "" {
                lastExpire = Date.distantPast as Date
            } else {
                lastExpire = lastExpireTemp as? Date
            }

            if (lastExpire?.timeIntervalSinceNow)! > 2592000 {
                if alerts {
                    let alertController = NSAlert()
                    alertController.messageText = "ValidCertificate".translate
                    alertController.addButton(withTitle: "Cancel".translate)
                    alertController.addButton(withTitle: "RequestAnyway".translate)

                    let response = alertController.runModal()
                    myResponse = response.rawValue

                    if myResponse == 1000 {
                        return
                    }
                } else {
                    return
                }
            }

            // start the animation

            //startMenuAnimationTimer()

            // check for http://

            if !certCATest.contains("http://") || !certCATest.contains("https://") {
                certCATest = "https://" + certCATest
            }

            // preflight that there aren't SSL issues

            // Main-actor locals to record results; only mutated on main actor
            var caTestWait = true
            var caSSLTest = true

            // Call testSite directly; URLSession is already async.
            self.testSite(caURL: certCATest, completionHandler: { [weak self] (_, _, error) in
                let sslOK = (error == nil)
                // hop to main actor to mutate locals
                Task { @MainActor in
                    caSSLTest = sslOK
                    caTestWait = false
                    // keep self alive if needed later; nothing to do here on self
                    _ = self
                }
            })

            while caTestWait {
                RunLoop.current.run(mode: RunLoop.Mode.default, before: Date.distantFuture)
                myLogger.log(.debug, "Waiting for CA test to complete.")
            }

            if !caSSLTest {
                let certAlertController = NSAlert()
                certAlertController.messageText = "CertConnectionError".translate
                if alerts {
                    certAlertController.runModal()
                } else {
                    myLogger.log(.base, "Automatic cert error: " + "CertConnectionError".translate)
                }
            } else {

                let certCARequest = WindowsCATools(serverURL: certCATest, template: certTemplateTest)
                certCARequest.certEnrollment()
            }

        } else {
            let certAlertController = NSAlert()
            certAlertController.messageText = "CAConfigError".translate
            if alerts {
                certAlertController.runModal()
            } else {
                myLogger.log(.base, "Automatic cert error: " + "CAConfigError".translate)
            }

        }
    }

    // connect to the Home share if it's available
    @IBAction func homeClicked(_ send: AnyObject) {
        // TODO: I think NSWorkspace can do this...
        cliTask("open smb:" + defaults.string(forKey: Preferences.userHome)!)
    }

    // send copious logs to the console
    @IBAction func NoMADMenuClickSpewLogs(_ sender: AnyObject) {
        myLogger.log(.base, "---- Spew Logs ----")

        myLogger.log(.base, "User information state:")
        myLogger.log(.base, "Realm: " + userInformation.realm)
        myLogger.log(.base, "Domain: " + userInformation.domain)
        myLogger.log(.base, "LDAP Server: " + userInformation.myLDAPServers.currentServer)
        myLogger.log(.base, "LDAP Server Naming Context: " + userInformation.myLDAPServers.defaultNamingContext)
        myLogger.log(.base, "Password expiration default: " + String(userInformation.serverPasswordExpirationDefault))
        myLogger.log(.base, "Password aging: " + String(userInformation.passwordAging))
        myLogger.log(.base, "Connected: " + String(userInformation.connected))
        myLogger.log(.base, "Status: " + userInformation.status)
        myLogger.log(.base, "User short name: " + getConsoleUser())
        myLogger.log(.base, "User long name: " + NSUserName())
        myLogger.log(.base, "User principal: " + userInformation.userPrincipal)
        myLogger.log(.base, "TGT expires: " + String(describing: userInformation.myLDAPServers.tickets.expire))
        myLogger.log(.base, "User password set date: " + String(describing: userInformation.userPasswordSetDate))
        myLogger.log(.base, "User password expire date: " + String(describing: userInformation.userPasswordExpireDate))
        myLogger.log(.base, "User home share: " + userInformation.userHome)

        myLogger.log(.base, "---- User Record ----")
        logEntireUserRecord()
        myLogger.log(.base, "---- Kerberos Tickets ----")
        myLogger.log(.base, (userInformation.myLDAPServers.tickets.returnAllTickets()))

    }

    @IBAction func NoMADMenuClickLogInAlternate(_ sender: AnyObject) {
        //loginWindow.showWindow(nil)

        // set flag to ignore pssword sync
        loginWindow.window!.forceToFrontAndFocus(nil)
        loginWindow.suppressPasswordChange = true
    }

    // this will update the menu when it's clicked
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        // Makes all NoMAD windows come to top
        // NSApp.activateIgnoringOtherApps(true)

        if menuItem.title == "Lock Screen".translate {
            updateUserInfo()
        }

        // disable the menus that don't work if you're not logged in

        if self.userInformation.connected == false {

            self.NoMADMenuLogIn.isHidden = false
            self.NoMADMenuLogIn.isEnabled = false
            self.NoMADMenuLogIn.title = "SignIn".translate
            if (self.NoMADMenuLogOut != nil) {
                self.NoMADMenuLogOut.isEnabled = false
            }
            if (self.NoMADMenuChangePassword != nil) {
                self.NoMADMenuChangePassword.isEnabled = false
            }
            if (self.NoMADMenuGetCertificate != nil)  {
                self.NoMADMenuGetCertificate.isEnabled = false
            }
            
            if (self.PKINITMenuItem != nil ) {
                self.PKINITMenuItem.isEnabled = false
            }

            // twiddles what needs to be twiddled for connected but not logged in

        } else if self.userInformation.myLDAPServers.tickets.state == false {

            self.NoMADMenuLogIn.isEnabled = true
            self.NoMADMenuLogIn.title = "SignIn".translate
            self.NoMADMenuLogIn.action = #selector(self.NoMADMenuClickLogIn)
            self.NoMADMenuLogIn.isHidden = false
            if (self.NoMADMenuLogOut != nil) {
                self.NoMADMenuLogOut.isEnabled = false
            }
            if (self.NoMADMenuChangePassword != nil) {
                self.NoMADMenuChangePassword.isEnabled = false
            }
            if (self.NoMADMenuGetCertificate != nil)  {
                self.NoMADMenuGetCertificate.isEnabled = false
            }
            if (self.PKINITMenuItem != nil ) {
                self.PKINITMenuItem.isEnabled = true
            }
        }
        else {
            if defaults.bool(forKey: Preferences.hideRenew) {
                self.NoMADMenuLogIn.isEnabled = false
            } else {
                self.NoMADMenuLogIn.isEnabled = true
            }

            self.NoMADMenuLogIn.title = defaults.string(forKey: Preferences.menuRenewTickets) ?? "NoMADMenuController-RenewTickets".translate
            self.NoMADMenuLogIn.action = #selector(self.renewTickets)
            if (self.NoMADMenuLogOut != nil) {
                self.NoMADMenuLogOut.isEnabled = true
            }
            if (self.NoMADMenuChangePassword != nil) {
                self.NoMADMenuChangePassword.isEnabled = true
            }
            if (self.NoMADMenuGetCertificate != nil)  {
                self.NoMADMenuGetCertificate.isEnabled = true
            }
            if (self.PKINITMenuItem != nil ) {
                self.PKINITMenuItem.isEnabled = true
            }
        }

        if defaults.bool(forKey: Preferences.hidePrefs) {
            //self.NoMADMenuPreferences.isEnabled = false
            NoMADMenuPreferences.isHidden = true
            NoMADMenuPreferences.isEnabled = false
            NoMADMenuSpewLogs.isHidden = true

            myLogger.log(.notice, NSLocalizedString("NoMADMenuController-PreferencesDisabled", comment: "Log; Text; Preferences Disabled"))
        }

        return true
    }

    // display a user notifcation
    func showNotification(_ title: String, text: String, date: Date, action: String) -> Void {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.sound = .default
        // Use one category for all, and decide which actions to show by choosing identifiers.
        // We’ll include all three actions in the category; user can pick the relevant one.
        content.categoryIdentifier = "NOMAD_CATEGORY"

        // Deliver immediately (we ignore the 'date' parameter, since previous code also delivered immediately)
        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content,
                                            trigger: nil)
        userNotificationCenter.add(request) { error in
            if let error = error {
                myLogger.log(.base, "Failed to schedule notification: \(error.localizedDescription)")
            }
        }
    }

    // Notification delegates (UNUserNotificationCenterDelegate)
    // We don’t need didDeliver; UN framework doesn’t have that callback.
    // Handle user actions here.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {

        let id = response.actionIdentifier
        if id == "ACTION_CHANGE_PASSWORD" {
            myLogger.log(.base, "Initiating user password change.")
            if defaults.string(forKey: Preferences.changePasswordType) != "Kerberos"  {
                PasswordChange().passwordChange()
            } else {
                passwordChangeWindow.window!.forceToFrontAndFocus(nil)
            }
        } else if id == "ACTION_SIGN_IN" {
            myLogger.log(.base, "Initiating unannounced password change recovery.")
            // kill the tickets and show the loginwindow
            cliTask("/usr/bin/kdestroy")

            // fire off the SignOutCommand script if there is one
            if let command = defaults.string(forKey: Preferences.signOutCommand) {
                let myResult = cliTask(command)
                myLogger.log(LogLevel.base, myResult)
            }
            loginWindow.window!.forceToFrontAndFocus(nil)
        } else if id == "ACTION_IGNORE" || id == UNNotificationDefaultActionIdentifier {
            // default tap or ignore — nothing special
        }

        completionHandler()
    }

    // When the app is frontmost, show banner/list + sound (also handled in AppDelegate)
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    // pulls user's entire LDAP record when asked
    @objc func logEntireUserRecord() {
        let myResult = userInformation.myLDAPServers.returnFullRecord("sAMAccountName=" + defaults.string(forKey: Preferences.lastUser)!)
        myLogger.log(.base, myResult)
    }

    // everything to do on a network change
    @objc func doTheNeedfull() {

        if ( self.userInformation.myLDAPServers.getDomain() == "not set" ) {
            //self.userInformation.myLDAPServers.tickets.getDetails()
            self.userInformation.myLDAPServers.currentDomain = defaults.string(forKey: Preferences.aDDomain)!
        }

        self.updateUserInfo()
    }

    // simple function to renew tickets
    @objc func renewTickets(){
        cliTask("/usr/bin/kinit -R")
        userInformation.myLDAPServers.tickets.getDetails()
        if defaults.bool(forKey: Preferences.verbose) == true {
            myLogger.log(.base, "Renewing tickets.")
        }
    }

    @objc func animateMenuItem() {
        if statusItem.image == iconOnOn {
            statusItem.image = iconOffOff
        } else {
            statusItem.image = iconOnOn
        }
    }

    func testSite(caURL: String, completionHandler: @escaping (Data?, URLResponse?, Error?) -> Void) {

        let request = NSMutableURLRequest(url: URL(string: caURL)!)

        request.httpMethod = "GET"

        let session = URLSession.shared
        session.dataTask(with: request as URLRequest, completionHandler: completionHandler).resume()
    }

    // function to see if we should autologin and then proceed accordingly
    func autoLogin() {
        // only autologin if 1) we're set to use the keychain, 2) we have don't already have a Kerb ticket and 3) we can contact the LDAP servers

        if defaults.bool(forKey: Preferences.useKeychain) && (defaults.string(forKey: Preferences.lastUser) != "" ) && !userInformation.myLDAPServers.tickets.state && userInformation.myLDAPServers.currentState {

            myLogger.log(.info, "Attempting to auto-login")

            // check if there's a last user
            var myPass = ""
            var myErr: String?
            let userPrinc = defaults.string(forKey: Preferences.lastUser)! + "@" + defaults.string(forKey: Preferences.kerberosRealm)!

            do {
                myPass = try myKeychainutil.findPassword(userPrinc)
            } catch {
                myLogger.log(.base, "Unable to find password in keychain for auto-login.")
                updateUserInfo()
                return
            }

            let myKerbUtil = KerbUtil()
            myErr = myKerbUtil.getKerbCredentials(myPass, userPrinc)

            while ( !myKerbUtil.finished ) {
                RunLoop.current.run(mode: RunLoop.Mode.default, before: Date.distantFuture)
            }

            if myErr == nil {
                myLogger.log(.base, "Automatically logged in.")

                cliTask("/usr/bin/kswitch -p " +  userPrinc)

                // update the UI

                updateUserInfo()

                // fire off the SignInCommand script if there is one
                if defaults.string(forKey: Preferences.signInCommand) != "" {
                    let myResult = cliTask(defaults.string(forKey: Preferences.signInCommand)!)
                    myLogger.log(.base, myResult)
                }
                return
            } else if (myErr?.contains("Cannot contact any KDC for requested realm"))! {
                myLogger.log(.base, "Autologin can't find KDCs.")
                return
            } else if (myErr?.contains("kGSSMinorErrorCode=-1765328378"))! {
                myLogger.log(.base, "Autologin failed because of unkown user.")
                return
            } else if (myErr?.contains("Preauthentication failed"))! {
                myLogger.log(.base, "Autologin password error.")
                // password failed, let's delete it so as to not fail again
                var myKeychainItem: SecKeychainItem?
                var myErr: OSStatus
                let serviceName = "NoMAD"
                var passLength: UInt32 = 0
                var passPtr: UnsafeMutableRawPointer? = nil
                let name = defaults.string(forKey: Preferences.lastUser)! + "@" + defaults.string(forKey: Preferences.kerberosRealm)!

                myErr = SecKeychainFindGenericPassword(nil,
                                                       UInt32(serviceName.count),
                                                       serviceName,
                                                       UInt32(name.count),
                                                       name,
                                                       &passLength,
                                                       &passPtr, &myKeychainItem)
                if (myErr == 0) {
                    SecKeychainItemDelete(myKeychainItem!)
                } else {
                    myLogger.log(.base, "Error deleting Keychain entry.")
                }
                // now show the window
                loginWindow.window!.forceToFrontAndFocus(nil)
            } else  {
                myLogger.log(.base, "Error attempting to automatically log in.")
                return
            }
        } else {
            myLogger.log(.base, "Auto-login not attempted.")
        }
    }

    // change the menu item if it's dark

    @objc func interfaceModeChanged() {
        if UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] == nil {
            if !defaults.bool(forKey: Preferences.caribouTime) {
                iconOnOn = myIconOn
                iconOnOff = NSImage(named: "NoMAD-statusicon-on-off")!
                iconOffOff = myIconOff
            } else {
                iconOnOn = NSImage(named: "NoMAD-Caribou-on")!
                iconOffOff = NSImage(named: "NoMAD-Caribou-off")!
            }
        } else {
            if !defaults.bool(forKey: Preferences.caribouTime) {
                iconOnOn = myIconOnDark
                //iconOnOff = NSImage(named: "NoMAD-statusicon-on-off")
                iconOffOff = myIconOffDark
            } else {
                iconOnOn = NSImage(named: "NoMAD-Caribou-dark-on")!
                iconOffOff = NSImage(named: "NoMAD-Caribou-dark-off")!
            }
        }
        if self.userInformation.status == "Connected" {
            self.statusItem.image = self.iconOnOff
        } else if self.userInformation.status == "Logged In" && self.userInformation.myLDAPServers.tickets.state {
            self.statusItem.image = self.iconOnOn
        } else {
            self.statusItem.image = self.iconOffOff
        }
    }


    @objc func handleAppleEvent(_ event: NSAppleEventDescriptor, withReplyEvent: NSAppleEventDescriptor) {
        let fullCommand = URL(string: (event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue)!)

        let command = fullCommand?.host

        switch command! {

        // TODO: Lots of error handling and such

        case "getcertificate":
            getCert(false)
        case "gethelp" :
            GetHelp().getHelp()
        case "getsoftware" :
            NoMADMenuClickGetSoftware(NoMADMenuGetSoftware)
        case "open": break
        case "passwordchange":
             if self.userInformation.connected && self.userInformation.myLDAPServers.tickets.state {
            passwordChangeWindow.window!.forceToFrontAndFocus(nil)
             } else {
                myLogger.log(.debug, "User not currently signed in, unable to show change password window.")
            }
        case "prefs":
            preferencesWindow.window!.forceToFrontAndFocus(nil)
        case "signin":
            if self.userInformation.connected && !self.userInformation.myLDAPServers.tickets.state {
            if let user = fullCommand?.user {
                let password = fullCommand?.password
                let userPrinc = user + "@" + defaults.string(forKey: Preferences.kerberosRealm)!
                let myKerbUtil = KerbUtil()
                let myErr = myKerbUtil.getKerbCredentials(password, userPrinc)
                print(myErr)
                if myErr == nil {
                    let keychainUtil = KeychainUtil()
                    let status = keychainUtil.updatePassword(userPrinc, pass: password!)
                    print(status)
                }
                doTheNeedfull()
            } else {
            loginWindow.window!.forceToFrontAndFocus(nil)
            }
            }
        case "update":
            doTheNeedfull()
        default:
            break
        }
    }

    // function to start the menu throbbing
    func startMenuAnimationTimer() {
        if !menuAnimated {
            menuAnimationTimer = Timer(timeInterval: 0.5, target: self, selector: #selector(animateMenuItem), userInfo: nil, repeats: true)
            //statusItem.menu = NSMenu()
            RunLoop.main.add(menuAnimationTimer, forMode: RunLoop.Mode.default)
            menuAnimationTimer.fire()
            menuAnimated = true
        }
    }

    func stopMenuAnimationTimer() {
        if menuAnimated{
            menuAnimationTimer.invalidate()
            //menuAnimationTimer.invalidate()
            menuAnimated = false
        }

        // now set it rights
        if self.userInformation.status == "Connected" {
            self.statusItem.image = self.iconOnOff
        } else if self.userInformation.status == "Logged In" && self.userInformation.myLDAPServers.tickets.state {
            self.statusItem.image = self.iconOnOn
        } else {
            self.statusItem.image = self.iconOffOff
        }
    }

    // function to configure Chrome

    func configureChrome() {

        // create new instance of defaults for com.google.Chrome

        let chromeDefaults = UserDefaults.init(suiteName: "com.google.Chrome")
        var chromeDomain = defaults.string(forKey: Preferences.configureChromeDomain) ?? defaults.string(forKey: Preferences.aDDomain)!

        // add the wildcard

        chromeDomain = "*" + chromeDomain

        var change = false

        // find the keys and add the domain

        let chromeAuthServer = chromeDefaults?.string(forKey: "AuthServerWhitelist")
        var chromeAuthServerArray = chromeAuthServer?.components(separatedBy: ",")

        if chromeAuthServerArray != nil {
            if !((chromeAuthServerArray?.contains(chromeDomain))!) {
                chromeAuthServerArray?.append(chromeDomain)
                change = true
            }
        } else {
            chromeAuthServerArray = [chromeDomain]
            change = true
        }

        let chromeAuthNegotiate = chromeDefaults?.string(forKey: "AuthNegotiateDelegateWhitelist")
        var chromeAuthNegotiateArray = chromeAuthNegotiate?.components(separatedBy: ",")

        if chromeAuthNegotiateArray != nil {
            if !((chromeAuthNegotiateArray?.contains(chromeDomain))!) {
                chromeAuthNegotiateArray?.append(chromeDomain)
                change = true
            }
        } else {
            chromeAuthNegotiateArray = [chromeDomain]
            change = true
        }

        // write it back

        if change {
            myLogger.log(.base, "Adding keys to Chrome preferences.")

            chromeDefaults?.set(chromeAuthServerArray?.joined(separator: ","), forKey: "AuthServerWhitelist")
            chromeDefaults?.set(chromeAuthNegotiateArray?.joined(separator: ","), forKey: "AuthNegotiateDelegateWhitelist")
        }

        //cliTask("defaults write com.google.Chrome AuthServerWhitelist \"*." + defaults.string(forKey: Preferences.aDDomain)! + "\"")
        //cliTask("defaults write com.google.Chrome AuthNegotiateDelegateWhitelist \"*." + defaults.string(forKey: Preferences.aDDomain)! + "\"")
    }

    // update the user info and build the actual menu

    @objc func updateUserInfo() {

        myLogger.log(.base, "Updating User Info")
        updateRunning = true

        //startMenuAnimationTimer()

        // make sure the domain we're using is the domain we should be using

        if ( userInformation.myLDAPServers.getDomain() != defaults.string(forKey: Preferences.aDDomain)!) {
            userInformation.myLDAPServers.setDomain(defaults.string(forKey: Preferences.aDDomain)!)
        }

        // check for network reachability
        // we do this in the background and then time out if it doesn't complete

        var reachCheck = false
        let reachCheckDate = Date()

        reachCheckQueue.async(execute: {

            let host = defaults.string(forKey: Preferences.aDDomain)
            let myReach = SCNetworkReachabilityCreateWithName(nil, host!)
            var flag = SCNetworkReachabilityFlags.reachable

            myLogger.log(.debug, "Starting reachability check.")

            if !SCNetworkReachabilityGetFlags(myReach!, &flag) {
                myLogger.log(.base, "Can't determine network reachability.")
                self.lastStatusCheck = Date()
            }

            if (flag.rawValue != UInt32(kSCNetworkFlagsReachable)) {
                // network isn't reachable
                myLogger.log(.base, "Network is not reachable, delaying lookups.")
                //self.lastStatusCheck = Date()
            }
            reachCheck = true
        })

        while !reachCheck && (abs(reachCheckDate.timeIntervalSinceNow) < 5) {
            RunLoop.main.run(mode: RunLoop.Mode.default, before: Date.distantFuture)
            myLogger.log(.debug, "Waiting for reachability check to return.")
            myLogger.log(.debug, "Counting... " + String(abs(reachCheckDate.timeIntervalSinceNow)))
        }

        if !reachCheck {
            myLogger.log(.base, "Reachability check timed out.")
            self.lastStatusCheck = Date()
        }

        if abs(lastStatusCheck.timeIntervalSinceNow) > 3 || firstRun {

            // through the magic of code blocks we'll update in the background
            let dateFormatter = DateFormatter()
            dateFormatter.dateStyle = .medium
            dateFormatter.timeStyle = .short

            myWorkQueue.async(execute: {

                // don't do this if we don't have a network

                self.userInformation.getUserInfo()

                DispatchQueue.main.sync(execute: { () -> Void in

                    // build the menu

                    self.statusItem.menu = self.NoMADMenu

                    // set the menu icon
                    if self.userInformation.status == "Connected" {
                        self.statusItem.image = self.iconOnOff
                        // we do this twice b/c doing it only once seems to make it less than full width
                        self.statusItem.title = self.userInformation.status.translate
                        self.statusItem.title = self.userInformation.status.translate

                        // if we're not logged in we disable some options

                        self.statusItem.toolTip = dateFormatter.string(from: self.userInformation.userPasswordExpireDate as Date)
                        self.NoMADMenuTicketLife.title = "NoMADMenuController-NotLoggedIn".translate + " NoMAD Version: " + String(describing: Bundle.main.infoDictionary!["CFBundleShortVersion"] ?? Bundle.main.infoDictionary!["CFBundleShortVersionString"] ?? "") + " " +  String(describing: Bundle.main.infoDictionary!["CFBundleVersion"]!)
                    } else if self.userInformation.status == "Logged In" && self.userInformation.myLDAPServers.tickets.state || defaults.bool(forKey: Preferences.persistExpiration) {
                        self.statusItem.image = self.iconOnOn

                        if self.userInformation.passwordAging {

                            self.statusItem.toolTip = dateFormatter.string(from: self.userInformation.userPasswordExpireDate as Date)

                            self.NoMADMenuTicketLife.title = dateFormatter.string(from: self.userInformation.myLDAPServers.tickets.expire as Date) + " " + self.userInformation.myLDAPServers.currentServer + " NoMAD Version: " + String(describing: Bundle.main.infoDictionary!["CFBundleShortVersion"] ?? Bundle.main.infoDictionary!["CFBundleShortVersionString"] ?? "") + " " +  String(describing: Bundle.main.infoDictionary!["CFBundleVersion"]!)

                            let daysToGo = Int(abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow)/86400)

                            if defaults.string(forKey: Preferences.passwordExpireCustomAlert) != nil {

                                let len = defaults.string(forKey: Preferences.passwordExpireCustomAlert)?.count

                                if Int(daysToGo) < defaults.integer(forKey: Preferences.passwordExpireCustomAlertTime) {
                                    let myMutableString = NSMutableAttributedString(string: defaults.string(forKey: Preferences.passwordExpireCustomAlert)!)
                                    myMutableString.addAttribute(NSAttributedString.Key.foregroundColor, value: NSColor.red, range: NSRange(location: 0, length: len!))

                                    self.statusItem.attributedTitle = myMutableString
                                    self.statusItem.attributedTitle = myMutableString

                                } else if Int(daysToGo) < defaults.integer(forKey: Preferences.passwordExpireCustomWarnTime) {
                                    let myMutableString = NSMutableAttributedString(string: defaults.string(forKey: Preferences.passwordExpireCustomAlert)!)
                                    myMutableString.addAttribute(NSAttributedString.Key.foregroundColor, value: NSColor.yellow, range: NSRange(location: 0, length: len!))

                                    self.statusItem.attributedTitle = myMutableString
                                    self.statusItem.attributedTitle = myMutableString


                                }
                                    self.NoMADMenuPasswordExpires.title = String(format: "NoMADMenuController-PasswordExpiresInDays".translate, String(daysToGo))

                            } else {

                            // we do this twice b/c doing it only once seems to make it less than full width
                            if Int(daysToGo) > 4 {
                                self.statusItem.title = (String(daysToGo) + "d".translate )
                                self.statusItem.title = (String(daysToGo) + "d".translate )
                                self.NoMADMenuPasswordExpires.title = String(format: "NoMADMenuController-PasswordExpiresInDays".translate, String(daysToGo))
                            } else {

                                let myMutableString = NSMutableAttributedString(string: String(daysToGo) + "d".translate)
                                myMutableString.addAttribute(NSAttributedString.Key.foregroundColor, value: NSColor.red, range: NSRange(location: 0, length: 2))
                                self.statusItem.attributedTitle = myMutableString
                                self.statusItem.attributedTitle = myMutableString
                                self.NoMADMenuPasswordExpires.title = String(format: "NoMADMenuController-PasswordExpiresInDays".translate, String(daysToGo))
                            }
                            }
                        } else {

                            // we do this twice b/c doing it only once seems to make it less than full width
                            self.statusItem.title = ""
                            self.statusItem.title = ""
                            self.NoMADMenuTicketLife.title = dateFormatter.string(from: self.userInformation.myLDAPServers.tickets.expire as Date) + " " + self.userInformation.myLDAPServers.currentServer + " NoMAD Version: " + String(describing: Bundle.main.infoDictionary!["CFBundleShortVersion"] ?? Bundle.main.infoDictionary!["CFBundleShortVersionString"] ?? "") + " " +  String(describing: Bundle.main.infoDictionary!["CFBundleVersion"]!)
                            self.statusItem.toolTip = defaults.string(forKey: Preferences.hideExpirationMessage) ?? "PasswordDoesNotExpire".translate
                            self.NoMADMenuPasswordExpires.title = defaults.string(forKey: Preferences.hideExpirationMessage) ?? "PasswordDoesNotExpire".translate
                        }
                    } else {
                        self.statusItem.image = self.iconOffOff
                        
                        self.NoMADMenuTicketLife.title = "NoMAD Version: " + String(describing: Bundle.main.infoDictionary!["CFBundleShortVersion"] ?? Bundle.main.infoDictionary!["CFBundleShortVersionString"] ?? "") + " " +  String(describing: Bundle.main.infoDictionary!["CFBundleVersion"]!)

                        // if online we don't set a status message

                        if self.userInformation.connected {
                            // we do this twice b/c doing it only once seems to make it less than full width
                            self.statusItem.title = self.userInformation.status.translate
                            self.statusItem.title = self.userInformation.status.translate
                        } else {

                            // use the custom message if it exists

                            // we do this twice b/c doing it only once seems to make it less than full width
                            self.statusItem.title = defaults.string(forKey: Preferences.messageNotConnected) ?? self.userInformation.status.translate
                            self.statusItem.title = defaults.string(forKey: Preferences.messageNotConnected) ?? self.userInformation.status.translate
                        }
                    }

                    if ( self.userInformation.userPrincipalShort != "No User" ) {
                        if self.userInformation.userPrincipalShort != "" {
                        self.NoMADMenuUserName.title = self.userInformation.userPrincipalShort
                        } else {
                            self.NoMADMenuUserName.title = defaults.string(forKey: Preferences.menuUserName) ?? "NoMADMenuController-NotSignedIn".translate
                        }
                    } else {
                        self.NoMADMenuUserName.title = defaults.string(forKey: Preferences.lastUser) ?? "NoMADMenuController-NoUser".translate
                        self.NoMADMenuPasswordExpires.title = ""
                    }

                    let futureDate = Date()
                    futureDate.addingTimeInterval(300)

                    // add shortname into the defaults

                    defaults.set(self.userInformation.userPrincipalShort, forKey: Preferences.userShortName)

                    // if a user command is specified, show it, otherwise hide the menu item

                    if ( defaults.string(forKey: Preferences.userCommandName1) != "" ) {
                        self.NoMADMenuHiddenItem1.isEnabled = true
                        self.NoMADMenuHiddenItem1.isHidden = false
                        self.NoMADMenuHiddenItem1.title = defaults.string(forKey: Preferences.userCommandName1)!
                        self.NoMADMenuHiddenItem1.keyEquivalent = defaults.string(forKey: Preferences.userCommandHotKey1)!
                    } else  {
                        self.NoMADMenuHiddenItem1.isHidden = true
                        self.NoMADMenuHiddenItem1.isEnabled = false
                    }

                    // add home directory menu item

                    if self.userInformation.connected && defaults.integer(forKey: Preferences.showHome) == 1 {

                        if ( self.userInformation.userHome != "" && self.NoMADMenu.items.contains(self.NoMADMenuHome) == false ) {
                            self.NoMADMenuHome.title = defaults.string(forKey: Preferences.menuHomeDirectory) ?? "HomeSharepoint".translate
                            self.NoMADMenuHome.action = #selector(self.homeClicked)
                            self.NoMADMenuHome.target = self
                            self.NoMADMenuHome.isEnabled = true
                            // should key this off of the position of the Preferences menu
                            let prefIndex = self.NoMADMenu.index(of: self.NoMADMenuPreferences)
                            self.NoMADMenu.insertItem(self.NoMADMenuHome, at: (prefIndex - 1 ))
                        } else if self.userInformation.userHome != "" && self.NoMADMenu.items.contains(self.NoMADMenuHome) {
                            self.NoMADMenuHome.title = defaults.string(forKey: Preferences.menuHomeDirectory) ?? "HomeSharepoint".translate
                            self.NoMADMenuHome.action = #selector(self.homeClicked)
                            self.NoMADMenuHome.target = self
                            self.NoMADMenuHome.isEnabled = true
                        } else if self.NoMADMenu.items.contains(self.NoMADMenuHome) {
                            self.NoMADMenu.removeItem(self.NoMADMenuHome)

                        }

                        // Share Mounter setup taken out for now

                        //self.myShareMounter.asyncMountShare("smb:" + defaults.stringForKey("UserHome")!)
                        //self.myShareMounter.mount()
                    }
                })

                // check if we need to renew the ticket

                if defaults.bool(forKey: Preferences.renewTickets) && self.userInformation.status == "Logged In" && ( abs(self.userInformation.myLDAPServers.tickets.expire.timeIntervalSinceNow) <= Double(defaults.integer(forKey: Preferences.secondsToRenew))) {
                    self.renewTickets()
                }

                // check if we need to notify the user


                // reset the counter if the password change is over the default

                if ( abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) < Double(defaults.integer(forKey: Preferences.passwordExpireAlertTime)) && self.userInformation.status == "Logged In" ) && self.userInformation.passwordAging {

                    if ( abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) < Double(defaults.integer(forKey: Preferences.lastPasswordWarning)) ) {
                        if ( abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) > Double(345600) ) {
                            // expire is between default and four days so notify once a day
                            self.showNotification("PasswordAboutToExpire".translate, text: "PasswordExpiresOn".translate + dateFormatter.string(from: self.userInformation.userPasswordExpireDate as Date), date: Date(), action: "NoMADMenuController-ChangePassword")
                            defaults.set((abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) - 86400 ), forKey: Preferences.lastPasswordWarning)
                        } else if ( abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) > Double(86400) ) {
                            // expire is between 4 days and 1 day so notifiy every 12 hours
                            self.showNotification("PasswordAboutToExpire".translate, text: "PasswordExpiresOn".translate + dateFormatter.string(from: self.userInformation.userPasswordExpireDate as Date), date: Date(), action: "NoMADMenuController-ChangePassword")
                            defaults.set( (abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) - 23200 ), forKey: Preferences.lastPasswordWarning)
                        } else {
                            // expire is less than 1 day so notifiy every hour
                            self.showNotification("PasswordAboutToExpire".translate, text: "PasswordExpiresOn".translate + dateFormatter.string(from: self.userInformation.userPasswordExpireDate as Date), date: Date(), action: "NoMADMenuController-ChangePassword")
                            defaults.set((abs(self.userInformation.userPasswordExpireDate.timeIntervalSinceNow) - 3600 ), forKey: Preferences.lastPasswordWarning)
                        }
                    }
                } else {
                    defaults.set(Double(defaults.integer(forKey: Preferences.passwordExpireAlertTime) ?? 1296000), forKey: Preferences.lastPasswordWarning)
                }

                // remove the Get Certificate menu if not needed
                // add it back in when it is needed

                if defaults.string(forKey: Preferences.x509CA) == "" && self.NoMADMenuGetCertificate != nil {
                    self.NoMADMenu.removeItem(self.NoMADMenuGetCertificate)
                    self.NoMADMenu.removeItem(self.NoMADMenuGetCertificateDate)
                    self.NoMADMenuGetCertificate = nil
                } else if defaults.string(forKey: Preferences.x509CA) != "" && self.NoMADMenuGetCertificate == nil{
                    self.NoMADMenuGetCertificate = self.originalGetCertificateMenu
                    self.NoMADMenuGetCertificateDate = self.originalGetCertificateMenuDate
                    let lockIndex = self.NoMADMenu.index(of: self.NoMADMenuLockScreen)
                    self.NoMADMenu.insertItem(self.NoMADMenuGetCertificate, at: (lockIndex + 1 ))
                    self.NoMADMenu.insertItem(self.NoMADMenuGetCertificateDate, at: (lockIndex + 2 ))
                    self.NoMADMenuGetCertificate.title = defaults.string(forKey: Preferences.menuGetCertificate) ?? "Get Certificate"
                }
                
                // login if we need to
                if reachCheck { self.autoLogin() }

                // if we're set to show the sign in window on launch, show it, if we don't already have tickets

                if defaults.bool(forKey: Preferences.signInWindowOnLaunch) && self.userInformation.connected && !self.userInformation.myLDAPServers.tickets.state && !self.signInOffered {

                    // move this back to the foreground
                    DispatchQueue.main.async {
                        self.NoMADMenuClickLogIn(NSMenuItem())
                        self.signInOffered = true
                    }
                }


                self.updateRunning = false
            })
            
            // check for locked keychains
            
            if myKeychainutil.checkLockedKeychain() && defaults.bool(forKey: Preferences.lockedKeychainCheck) {
                // notify on the keychain
                myLogger.log(.base, "Keychain is locked, showing notification.")
                keychainMinder.window?.forceToFrontAndFocus(nil)
            }

            // mark the time and clear the update scheduled flag
            
            lastStatusCheck = Date()
            updateScheduled = false
            
            if let expireDate = defaults.object(forKey: Preferences.lastCertificateExpiration) as? Date {
                if expireDate != Date.distantPast {
                    let dateFormatter = DateFormatter()
                    dateFormatter.dateStyle = .medium
                    dateFormatter.timeStyle = .short
                    NoMADMenuGetCertificateDate.title = dateFormatter.string(from: expireDate)
                } else {
                    NoMADMenuGetCertificateDate.title = "No Certs"
                    
                    // automatically get a cert if asked
                    // if 1. asked, 2. logged in, 3. on network
                    // TODO: suppress alerts 
                    
                    if defaults.bool(forKey: Preferences.getCertAutomatically) {
                        myLogger.log(.base, "Attempting to get certificate automatically.")
                        self.getCert(false)
                        // set the date to now so we don't get a second cert
                        defaults.set(Date(), forKey: Preferences.lastCertificateExpiration)
                    }
                }
            }
        } else {
            myLogger.log(.info, "Time between system checks is too short, delaying")
            
            // clear the menu animation
            self.updateRunning = false
            
            if ( !updateScheduled ) {
                //delayTimer = Timer(timeInterval: 3.0, target: self, selector: #selector(updateUserInfo), userInfo: nil, repeats: false)
                //RunLoop.main.add(delayTimer, forMode: RunLoopMode.defaultRunLoopMode)
                //delayTimer.fire()
                Timer.scheduledTimer(timeInterval: 3, target: self, selector: #selector(updateUserInfo), userInfo: nil, repeats: false)
                
                updateScheduled = true
            }
        }
        //stopMenuAnimationTimer()
    }
}

