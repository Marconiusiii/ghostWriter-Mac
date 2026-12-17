import Foundation

/// Logical line starts, including a final empty line after a trailing newline.
/// The editor uses UTF-16 offsets and the status column counts Swift Characters.
nonisolated struct LineNavigation: Sendable {
    private let lines: [(offset: Int, start: String.Index)]
    var count: Int { lines.count }

    init(text: String) throws {
        var starts = [(0, text.startIndex)]
        var offset = 0
        for index in text.indices {
            let character = text[index]
            offset += character.utf16.count
            if character.isNewline {
                starts.append((offset, text.index(after: index)))
            }
            if offset.isMultiple(of: 4096) { try Task.checkCancellation() }
        }
        lines = starts
    }

    func line(containing location: Int) -> (number: Int, offset: Int, start: String.Index) {
        var low = 0, high = lines.count
        while low + 1 < high {
            let mid = (low + high) / 2
            if lines[mid].offset <= location { low = mid } else { high = mid }
        }
        let line = lines[low]
        return (low + 1, line.offset, line.start)
    }

    func destination(for input: String) throws -> Int {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Int(trimmed), number > 0 else {
            throw LineNavigationError.invalidEntry(count)
        }
        guard number <= count else {
            throw LineNavigationError.missingLine(number, count)
        }
        return lines[number - 1].offset
    }
}

nonisolated enum LineNavigationError: LocalizedError {
    case invalidEntry(Int)
    case missingLine(Int, Int)

    var errorDescription: String? {
        switch self {
        case .invalidEntry(let count):
            return "Enter a whole number from 1 through \(count)."
        case .missingLine(let number, let count):
            return count == 1 ? "Line \(number) does not exist. This document has 1 line."
                : "Line \(number) does not exist. This document has \(count) lines."
        }
    }
}
