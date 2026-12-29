//
//  SpokenGlucose.swift
//  DOSBTS
//

import Foundation

/// Finds the glucose value in a dictated text. Recognizers write "142", "1 42" or
/// "one forty two" for the same words. When two values fit, there is no answer: the
/// person says it again instead of getting a guess.
enum SpokenGlucose {
    /// - Parameter range: the values that can be entered, in the unit the person sees.
    static func value(in text: String, range: ClosedRange<Double>) -> Double? {
        let candidates = Set(numberGroups(in: text).compactMap(number).filter(range.contains))
        return candidates.count == 1 ? candidates.first : nil
    }

    // MARK: Private

    private enum Token: Equatable {
        case number(String)
        case hundred
        case point
        case and
    }

    private static let words: [String: Token] = {
        let units = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                     "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        var words: [String: Token] = ["oh": .number("0"), "o": .number("0"), "hundred": .hundred, "point": .point, "dot": .point,
                                      "comma": .point, "komma": .point, "punkt": .point, "and": .and]
        for (index, word) in units.enumerated() { words[word] = .number("\(index)") }
        for (index, word) in tens.enumerated() { words[word] = .number("\((index + 2) * 10)") }
        return words
    }()

    /// German writes a number as one word: "hundertzweiundvierzig".
    private static let germanWords: [String: String] = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.numberStyle = .spellOut
        var words: [String: String] = ["ein": "1"]
        for number in 0 ... 500 {
            guard let word = formatter.string(from: number as NSNumber)?.replacingOccurrences(of: "\u{AD}", with: "").lowercased() else { continue }
            words[word] = "\(number)"
            // "hundertzwei" is said more often than "einhundertzwei".
            if (100 ..< 200).contains(number), word.hasPrefix("ein") {
                words[String(word.dropFirst(3))] = "\(number)"
            }
        }
        return words
    }()

    /// Numbers that belong together, split where any other word stands between them.
    private static func numberGroups(in text: String) -> [[Token]] {
        var groups: [[Token]] = [[]]
        let words = text.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: \.isWhitespace)
        for word in words {
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            if let token = token(bare) {
                groups[groups.count - 1].append(token)
            }
            // "120, 95" are two values.
            if token(bare) == nil || word.last?.isPunctuation == true {
                groups.append([])
            }
        }
        return groups.filter { !$0.isEmpty }
    }

    private static func token(_ word: String) -> Token? {
        if word.wholeMatch(of: /[0-9]+([.,][0-9]+)?/) != nil {
            return .number(word.replacingOccurrences(of: ",", with: "."))
        }
        return words[word] ?? germanWords[word].map(Token.number)
    }

    private static func number(_ tokens: [Token]) -> Double? {
        let parts = tokens.split(separator: .point, omittingEmptySubsequences: false)
        switch parts.count {
        case 1:
            return whole(Array(parts[0]))
        case 2:
            guard let whole = whole(Array(parts[0])), whole == whole.rounded(),
                  parts[1].count == 1, case .number(let digits)? = parts[1].first, !digits.contains(".")
            else { return nil }
            return Double("\(Int(whole)).\(digits)")
        default:
            return nil
        }
    }

    private static func whole(_ tokens: [Token]) -> Double? {
        var numbers: [Double] = []
        var multiplied = false
        for token in tokens where token != .and {
            switch token {
            case .number(let digits):
                guard let number = Double(digits) else { return nil }
                // "forty two"
                if let last = numbers.last, last >= 20, last < 100, last.truncatingRemainder(dividingBy: 10) == 0, (1 ... 9).contains(number) {
                    numbers[numbers.count - 1] += number
                } else {
                    numbers.append(number)
                }
            case .hundred:
                guard numbers.count <= 1, (1 ... 9).contains(numbers.first ?? 1) else { return nil }
                numbers = [(numbers.first ?? 1) * 100]
                multiplied = true
            case .and, .point:
                break
            }
        }

        switch numbers.count {
        case 1:
            return numbers[0]
        case 2 where multiplied && numbers[1] < 100:
            return numbers[0] + numbers[1]
        // "one forty two"
        case 2 where (1 ... 9).contains(numbers[0]) && (10 ... 99).contains(numbers[1]):
            return numbers[0] * 100 + numbers[1]
        // "one oh five"
        case 3 where numbers.allSatisfy { (0 ... 9).contains($0) && $0 == $0.rounded() } && numbers[0] > 0:
            return numbers[0] * 100 + numbers[1] * 10 + numbers[2]
        default:
            return nil
        }
    }
}
