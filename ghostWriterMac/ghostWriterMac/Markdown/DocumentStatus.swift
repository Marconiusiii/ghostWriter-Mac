//
//  DocumentStatus.swift
//  ghostWriter
//
//  Produces the editor's optional status-bar text from the document and its
//  current selection. This is presentation-independent so it can be tested
//  without VoiceOver, UIKit, or a live editor.
//

import Foundation

nonisolated struct DocumentStatusOptions: Codable, Equatable, Sendable {
    var lineAndColumn = true
    var lineCount = true
    var wordCount = true
    var sentenceCount = false
    var characterCount = true
    var headingLevel = false
    var selectedWordCount = false
    var selectedCharacterCount = false
}

/// AppKit supplies UTF-16 offsets. Store each line's Swift index as well so
/// column calculations count composed characters only on the current line.
nonisolated struct DocumentStatusIndex: Sendable {
    private let source: String
    private let lines: [(offset: Int, start: String.Index)]
    private let levels: [Int: Int]
    private let count: FolderTextCount

    init(text: String, options: DocumentStatusOptions) throws {
        source = text
        count = try FolderTextCount.count(text, includeSentences: options.sentenceCount)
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
        var headings: [Int: Int] = [:]
        if options.headingLevel {
            for entry in OutlineBuilder.build(from: text) where headings[entry.lineNumber] == nil {
                headings[entry.lineNumber] = entry.level
            }
        }
        levels = headings
    }

    func status(selection: NSRange, options: DocumentStatusOptions) throws -> DocumentStatus {
        let location = min(max(0, selection.location), source.utf16.count)
        var low = 0, high = lines.count
        while low + 1 < high {
            let mid = (low + high) / 2
            if lines[mid].offset <= location { low = mid } else { high = mid }
        }
        let line = lines[low]
        let end = String.Index(utf16Offset: location - line.offset, in: source[line.start...])
        let column = options.lineAndColumn ? source[line.start..<end].count + 1 : 1
        var selected = FolderTextCount()
        if selection.length > 0, options.selectedWordCount || options.selectedCharacterCount {
            let length = min(selection.length, source.utf16.count - location)
            if location == 0 && length == source.utf16.count {
                selected = count
            } else if let range = Range(NSRange(location: location, length: length), in: source) {
                selected = try FolderTextCount.count(String(source[range]), includeSentences: false)
            }
        }
        return DocumentStatus(currentLine: low + 1, currentColumn: column, lineCount: lines.count,
                              wordCount: count.words, sentenceCount: count.sentences,
                              characterCount: count.characters, headingLevel: levels[low],
                              selectedWordCount: selected.words, selectedCharacterCount: selected.characters)
    }
}

nonisolated struct DocumentStatus: Equatable, Sendable {
    let currentLine: Int
    let currentColumn: Int
    let lineCount: Int
    let wordCount: Int
    let sentenceCount: Int
    let characterCount: Int
    let headingLevel: Int?
    let selectedWordCount: Int
    let selectedCharacterCount: Int

    func description(options: DocumentStatusOptions) -> String {
        var parts: [String] = []

        if options.lineAndColumn {
            parts.append(String(localized: "Line \(currentLine)"))
            parts.append(String(localized: "Column \(currentColumn)"))
        }
        if options.lineCount {
            parts.append(countDescription(lineCount, singular: "line", plural: "lines"))
        }
        if options.wordCount {
            parts.append(countDescription(wordCount, singular: "word", plural: "words"))
        }
        if options.sentenceCount {
            parts.append(countDescription(sentenceCount, singular: "sentence", plural: "sentences"))
        }
        if options.characterCount {
            parts.append(countDescription(characterCount, singular: "character", plural: "characters"))
        }
        if options.headingLevel, let headingLevel {
            parts.append(String(localized: "Heading level \(headingLevel)"))
        }
        if selectedCharacterCount > 0 {
            if options.selectedWordCount {
                parts.append(
                    countDescription(
                        selectedWordCount,
                        singular: "selected word",
                        plural: "selected words"
                    )
                )
            }
            if options.selectedCharacterCount {
                parts.append(
                    countDescription(
                        selectedCharacterCount,
                        singular: "selected character",
                        plural: "selected characters"
                    )
                )
            }
        }

        return parts.isEmpty ? String(localized: "No status information selected") : parts.joined(separator: ", ")
    }

    private func countDescription(_ count: Int, singular: String, plural: String) -> String {
        "\(count.formatted()) \(String(localized: String.LocalizationValue(count == 1 ? singular : plural)))"
    }
}
