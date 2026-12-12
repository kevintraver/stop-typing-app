import Foundation

/// Tracks capitalization and keyboard layout without reading the field's text.
public struct KeyboardInput: Equatable, Sendable {
    public enum Page: Equatable, Sendable {
        case letters, numbers, symbols
    }

    public enum Shift: Equatable, Sendable {
        case off
        /// Capitalizes the next letter, then turns off.
        case once
        case locked
    }

    public enum Key: Equatable, Sendable {
        case character(String)
        case space
        case returnKey
        case delete
        case shift
        case page(Page)
    }

    /// What to do to the text field.
    public enum Edit: Equatable, Sendable {
        case insert(String)
        case deleteBackward
    }

    /// Two shift taps closer together than this lock caps.
    public static let capsLockInterval: TimeInterval = 0.35

    public private(set) var page = Page.letters
    public private(set) var shift = Shift.off
    public let autocapitalizes: Bool

    private var followsSentenceEnd = false
    private var lastShiftTap: TimeInterval?

    /// Starts on letters, capitalized if the field wants sentence capitals. The field could be
    /// mid-sentence, but the keyboard can't know without reading it, and it never does.
    public init(autocapitalizes: Bool) {
        self.autocapitalizes = autocapitalizes
        shift = autocapitalizes ? .once : .off
    }

    /// After an external edit or cursor move, the preceding character is unknown.
    public mutating func contextChanged() {
        followsSentenceEnd = false
        lastShiftTap = nil
    }

    /// Applies a key and returns the edits to make, in order.
    public mutating func press(_ key: Key, at time: TimeInterval) -> [Edit] {
        if key != .shift { lastShiftTap = nil }
        switch key {
        case .character(let character):
            return [.insert(type(character))]
        case .space:
            page = .letters
            if followsSentenceEnd && autocapitalizes && shift != .locked { shift = .once }
            followsSentenceEnd = false
            return [.insert(" ")]
        case .returnKey:
            followsSentenceEnd = false
            if autocapitalizes && shift != .locked { shift = .once }
            return [.insert("\n")]
        case .delete:
            followsSentenceEnd = false
            return [.deleteBackward]
        case .shift:
            toggleShift(at: time)
            return []
        case .page(let newPage):
            page = newPage
            return []
        }
    }

    private mutating func type(_ character: String) -> String {
        let text = page == .letters && shift != .off ? character.uppercased() : character
        if shift == .once { shift = .off }
        followsSentenceEnd = [".", "!", "?"].contains(character)
        return text
    }

    private mutating func toggleShift(at time: TimeInterval) {
        defer { lastShiftTap = time }
        if let lastShiftTap, time - lastShiftTap < Self.capsLockInterval, shift == .once || shift == .off {
            shift = .locked
            return
        }
        shift = shift == .off ? .once : .off
    }
}
