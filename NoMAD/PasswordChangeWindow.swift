@MainActor protocol PasswordChangeDelegate {
    func updateUserInfo()
}

class PasswordChangeWindow: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    @MainActor var delegate: PasswordChangeDelegate?
    // ...
}
