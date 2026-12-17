import AppKit

/// Keep AppKit ranges in the original string. Advance through it once, even for
/// long documents with many headings or repeated titles.
nonisolated struct HeadingIndex: Sendable {
    let entries: [OutlineEntry]
    let ranges: [NSRange]

    init(_ source: String) {
        let headings = OutlineBuilder.build(from: source)
        entries = headings
        var start = source.startIndex
        var offset = 0
        var location = 0
        ranges = headings.map { entry in
            let next = source.index(start, offsetBy: entry.characterOffset - offset)
            location += source[start..<next].utf16.count
            start = next
            offset = entry.characterOffset
            let line = source[next...].prefix(while: { !$0.isNewline })
            return NSRange(location: location, length: line.utf16.count)
        }
    }

    func destination(from location: Int?, moving direction: HeadingNavigationDirection,
                     filter: String = "") -> Int? {
        var lower = 0
        var upper = entries.count
        if let location, location != NSNotFound {
            while lower < upper {
                let mid = (lower + upper) / 2
                let start = ranges[mid].location
                if start < location || (direction == .next && start == location) {
                    lower = mid + 1
                } else {
                    upper = mid
                }
            }
        } else if direction == .previous {
            lower = entries.count
        }
        var index = direction == .next ? lower : lower - 1
        while entries.indices.contains(index) {
            if filter.isEmpty || entries[index].spokenLabel.localizedStandardContains(filter) { return index }
            index += direction == .next ? 1 : -1
        }
        return nil
    }

    func message(for index: Int?, moving direction: HeadingNavigationDirection) -> String {
        guard let index else {
            if entries.isEmpty { return "No headings." }
            return direction == .next ? "No next heading." : "No previous heading."
        }
        return String(localized: "Heading \(index + 1) of \(entries.count), \(entries[index].spokenLabel).")
    }
}

@MainActor
final class EditorHeadingNavigation: NSObject, NSAccessibilityCustomRotorItemSearchDelegate {
    private weak var text: NSTextView?
    private var cached: HeadingIndex?
    private var refresh: Task<Void, Never>?
    private var pendingOffset: Int?
    private var feedback: Task<Void, Never>?

    func attach(_ text: NSTextView) {
        self.text = text
        let rotor = NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: self)
        text.setAccessibilityCustomRotors(text.accessibilityCustomRotors() + [rotor])
        invalidate()
    }

    func detach() {
        refresh?.cancel()
        feedback?.cancel()
        if let text {
            text.setAccessibilityCustomRotors(text.accessibilityCustomRotors().filter { $0.itemSearchDelegate !== self })
        }
        text = nil
        cached = nil
    }

    func invalidate() {
        refresh?.cancel()
        feedback?.cancel()
        cached = nil
        pendingOffset = nil
        refresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let source = self?.text?.string else { return }
            let index = await Task.detached(priority: .utility) { HeadingIndex(source) }.value
            guard !Task.isCancelled else { return }
            self?.cached = index
        }
    }

    // A request during the debounce interval must use the latest edit.
    var index: HeadingIndex {
        if let cached { return cached }
        refresh?.cancel()
        let result = HeadingIndex(text?.string ?? "")
        cached = result
        return result
    }

    func choose(_ position: Int) {
        guard let cached, cached.ranges.indices.contains(position) else { return }
        pendingOffset = cached.ranges[position].location
    }

    func chooseLine(at offset: Int) {
        pendingOffset = offset
    }

    func finishNavigationSheet() {
        guard let pendingOffset else { return }
        self.pendingOffset = nil
        placeCaret(at: pendingOffset)
    }

    func move(_ direction: HeadingNavigationDirection) {
        guard let text, !text.hasMarkedText(), text.window?.firstResponder === text else { return }
        let current = index
        let result = current.destination(from: text.selectedRange().location, moving: direction)
        if let result { jump(to: result) }
        feedback?.cancel()
        feedback = Task { [weak text] in
            guard !Task.isCancelled, let text, text.window?.isKeyWindow == true,
                  text.window?.firstResponder === text else { return }
            EditorAnnouncements.heading(current.message(for: result, moving: direction))
        }
    }

    private func jump(to position: Int) {
        guard let cached, cached.ranges.indices.contains(position) else { return }
        placeCaret(at: cached.ranges[position].location)
    }

    private func placeCaret(at offset: Int) {
        guard let text, !text.hasMarkedText(), let storage = text.textStorage,
              (0...storage.length).contains(offset) else { return }
        let caret = NSRange(location: offset, length: 0)
        text.setSelectedRange(caret)
        text.scrollRangeToVisible(caret)
    }

    func rotor(_ rotor: NSAccessibilityCustomRotor,
               resultFor parameters: NSAccessibilityCustomRotor.SearchParameters) -> NSAccessibilityCustomRotor.ItemResult? {
        guard let text, !text.hasMarkedText() else { return nil }
        let direction: HeadingNavigationDirection = parameters.searchDirection == .next ? .next : .previous
        let current = index
        guard let match = current.destination(from: parameters.currentItem?.targetRange.location,
                                              moving: direction, filter: parameters.filterString) else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: text)
        result.targetRange = current.ranges[match]
        result.customLabel = current.entries[match].spokenLabel
        return result
    }
}
