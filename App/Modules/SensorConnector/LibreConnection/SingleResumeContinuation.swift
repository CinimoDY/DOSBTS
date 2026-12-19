//
//  SingleResumeContinuation.swift
//  DOSBTS
//

import Foundation

// MARK: - SingleResumeContinuation

/// Holds a continuation that several callbacks may try to finish, from any queue.
/// The first `resume` wins and later ones do nothing, so it is never resumed twice.
final class SingleResumeContinuation<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?

    /// Replaces any waiting continuation, finishing it with `error` so its caller never hangs.
    func set(_ new: CheckedContinuation<Value, Error>, cancellingPreviousWith error: Error) {
        let previous = lock.withLock {
            defer { continuation = new }
            return continuation
        }
        previous?.resume(throwing: error)
    }

    /// Returns false when there was nothing left to finish.
    @discardableResult
    func resume(with result: Result<Value, Error>) -> Bool {
        let waiting = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
        return waiting != nil
    }
}
