//
//  TranscriptAssembler.swift
//  DOSBTS
//

import Foundation

// MARK: - TranscriptAssembler

/// Puts the parts of one dictation together.
///
/// After a pause the on-device recognizer can start its transcript again from nothing,
/// so "two toasts … and butter" arrives as "two toasts", then "and butter". Other times
/// it keeps adding to the same text. Taking only the latest text loses the first part;
/// always adding would double it.
struct TranscriptAssembler {
    private var finished: [String] = []
    private var current = ""
    /// The recognizer closed an utterance, so the next text may be a new one.
    private var currentHasEnded = false

    var text: String {
        (finished + [current]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    mutating func add(_ newText: String, endsUtterance: Bool = false) {
        let newText = newText.trimmingCharacters(in: .whitespacesAndNewlines)

        // An empty result closes the dictation; it doesn't take back what was said.
        if !newText.isEmpty {
            if isRestart(newText) {
                finished.append(current)
            }
            current = newText
            currentHasEnded = false
        }

        if endsUtterance {
            currentHasEnded = true
        }
    }

    private func isRestart(_ newText: String) -> Bool {
        let old = Self.words(current)
        let new = Self.words(newText)
        guard let oldFirst = old.first, let newFirst = new.first, oldFirst != newFirst else { return false }

        if currentHasEnded {
            // As long as before and starting differently: the same words, heard better.
            return !(old.count >= 3 && new.count >= old.count)
        }
        // Not announced: only a sudden drop to a fraction of the text counts.
        return old.count >= 3 && new.count * 3 <= old.count
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }
}
