import Intents
import Observation

/// Whether a Focus such as Do Not Disturb is on. macOS asks the user once for access.
///
/// The system only reports on/off: not which Focus, and "off" if the Focus allows this app.
/// There's no change notification, so the state is re-read every few seconds.
@MainActor
@Observable
final class FocusStatus {
    private(set) var isFocused = false
    private(set) var accessDenied = false
    @ObservationIgnored private var polling: Task<Void, Never>?

    func start() {
        guard polling == nil else { return }
        polling = Task {
            let center = INFocusStatusCenter.default
            _ = await center.requestAuthorization()
            while !Task.isCancelled {
                let status = center.authorizationStatus
                accessDenied = status == .denied || status == .restricted
                let focused = !accessDenied && center.focusStatus.isFocused == true
                if focused != isFocused { isFocused = focused }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func stop() {
        polling?.cancel()
        polling = nil
        isFocused = false
        accessDenied = false
    }
}
