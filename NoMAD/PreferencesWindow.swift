@MainActor protocol PreferencesWindowDelegate: AnyObject {
    func doTheNeedfull()
}

class PreferencesWindow: NSWindowController, NSWindowDelegate {
    @MainActor weak var delegate: PreferencesWindowDelegate?
    // ...
}
