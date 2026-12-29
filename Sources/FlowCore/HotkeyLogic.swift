/// The dictation key's gestures, apart from the event tap so they can be tested.
/// Hold: talk. Double-tap, or hold + Space: hands-free until the next press. + Control: Command Mode. Esc: cancel.
public struct HotkeyLogic {
    public enum Event { case down(control: Bool), up, control, key(Int64), tick }
    public enum Action: Equatable { case none, start(command: Bool), lock, command, finish, cancel }
    enum State: Equatable { case idle, holding(Double), tapped(Double), handsFree }

    public static let tapWindow = 0.35
    static let space: Int64 = 49, escape: Int64 = 53
    var state = State.idle
    public init() {}

    public var awaitingSecondTap: Bool { if case .tapped = state { true } else { false } }
    public mutating func reset() { state = .idle }
    public mutating func startedHandsFree() { state = .handsFree }

    /// `swallow`: keep the key from the app in front.
    public mutating func handle(_ e: Event, at t: Double) -> (action: Action, swallow: Bool) {
        switch (state, e) {
        case (.idle, .down(let control)):
            state = .holding(t)
            return (.start(command: control), false)
        case (.holding(let since), .up):
            if t - since >= 0.3 { state = .idle; return (.finish, false) }
            state = .tapped(t)
        case (.tapped, .down):
            state = .handsFree
            return (.lock, false)
        case (.tapped(let at), .tick) where t - at >= Self.tapWindow:
            state = .idle
            return (.cancel, false)
        case (.handsFree, .down):
            state = .idle
            return (.finish, false)
        case (.holding, .control):
            return (.command, false)
        case (.holding, .key(Self.space)):
            state = .handsFree
            return (.lock, true)
        case (.holding, .key(Self.escape)), (.handsFree, .key(Self.escape)), (.tapped, .key(Self.escape)):
            state = .idle
            return (.cancel, true)
        case (.holding(let since), .key) where t - since < 1:   // Fn+arrow and friends: a shortcut, not speech
            state = .idle
            return (.cancel, false)
        case (.tapped, .key):
            state = .idle
            return (.cancel, false)
        default: break
        }
        return (.none, false)
    }
}
