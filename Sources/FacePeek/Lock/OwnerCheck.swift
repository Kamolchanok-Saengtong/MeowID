import LocalAuthentication

enum OwnerCheck {
    /// macOS shows and handles the Touch ID window (and its password fallback).
    /// FacePeek only hears yes or no.
    static func confirm(_ reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true
    }
}
