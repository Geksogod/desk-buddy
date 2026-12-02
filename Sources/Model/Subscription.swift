import Foundation

/// Returned by `subscribe`. Cancelling it (or releasing it) removes the handler.
final class Subscription {
    private var _cancel: (() -> Void)?

    init(cancel: @escaping () -> Void) {
        _cancel = cancel
    }

    deinit {
        cancel()
    }

    func cancel() {
        _cancel?()
        _cancel = nil
    }
}
