// Copyright 2026 Stephan Tolksdorf

import CoreText
import Foundation
import STULabelSwift
import Testing

private final class TextInputDelegateRecorder: NSObject, UITextInputDelegate {
  var selectionWillChangeCount = 0
  var selectionDidChangeCount = 0
  var textWillChangeCount = 0
  var textDidChangeCount = 0
  var onSelectionWillChange: (() -> Void)?
  var onTextWillChange: ((any UITextInput) -> Void)?
  var onTextDidChange: ((any UITextInput) -> Void)?

  func selectionWillChange(_ textInput: (any UITextInput)?) {
    selectionWillChangeCount += 1
    onSelectionWillChange?()
  }

  func selectionDidChange(_ textInput: (any UITextInput)?) {
    selectionDidChangeCount += 1
  }

  func textWillChange(_ textInput: (any UITextInput)?) {
    textWillChangeCount += 1
    if let textInput {
      onTextWillChange?(textInput)
    }
  }

  func textDidChange(_ textInput: (any UITextInput)?) {
    textDidChangeCount += 1
    if let textInput {
      onTextDidChange?(textInput)
    }
  }

  #if !targetEnvironment(macCatalyst)
  func conversationContext(
    _ context: UIConversationContext?, didChange textInput: (any UITextInput)?
  ) {}
  #endif
}

private final class ContextMenuDelegateRecorder: NSObject, STULabelDelegate {
  var configuration: UIContextMenuConfiguration?
  private(set) var callCount = 0
  private(set) weak var lastLabel: STULabel?
  private(set) var lastLink: STUTextLink?
  private(set) var lastLocation = CGPoint.zero

  func label(
    _ label: STULabel,
    contextMenuConfigurationForLink link: STUTextLink,
    at location: CGPoint
  ) -> UIContextMenuConfiguration? {
    callCount += 1
    lastLabel = label
    lastLink = link
    lastLocation = location
    return configuration
  }
}

private final class TextInputSystemActionLabel: STULabel {
  @objc func performSystemAction(_ sender: Any?) {}
}

@MainActor
struct UITextInputTests {
  @Test(arguments: [false, true])
  func longLineSelectionUsesTheSameVisualLimitsForMovementAndHitTesting(rtl: Bool) throws {
    let text = String(repeating: rtl ? "א" : "a", count: 96)
    let input: any UITextInput = label(with: text, size: CGSize(width: 1800, height: 50))
    let first = input.beginningOfDocument
    let a = try #require(input.position(from: first, offset: 24))
    let b = try #require(input.position(from: first, offset: 72))
    let range = try #require(input.textRange(from: a, to: b))
    for direction in [UITextLayoutDirection.left, .right] {
      let edge = try #require(input.position(within: range, farthestIn: direction))
      let point = CGPoint(x: direction == .left ? -10 : 1810, y: 25)
      let hit = try #require(input.closestPosition(to: point, within: range))
      let expected = (direction == .left) != rtl ? 24 : 72
      #expect(input.offset(from: first, to: edge) == expected)
      #expect(input.offset(from: first, to: hit) == expected)
    }
  }

  private func label(
    with attributedText: NSAttributedString,
    size: CGSize,
    insets: UIEdgeInsets = .zero
  ) -> STULabel {
    let label = STULabel(frame: CGRect(origin: .zero, size: size))
    label.isSelectable = true
    label.contentInsets = insets
    label.maximumNumberOfLines = 0
    label.attributedText = attributedText
    label.layoutIfNeeded()
    label.layer.display()
    return label
  }

  private func label(with text: String, size: CGSize) -> STULabel {
    label(
      with: NSAttributedString(
        string: text,
        attributes: [.font: UIFont.systemFont(ofSize: 18)]),
      size: size)
  }

  private func installedContextMenuInteraction(
    in label: STULabel
  ) -> UIContextMenuInteraction? {
    label.interactions.lazy
      .compactMap { $0 as? UIContextMenuInteraction }
      .first { $0.delegate === label }
  }

  private func documentRange(for input: any UITextInput) -> UITextRange? {
    input.textRange(
      from: input.beginningOfDocument,
      to: input.endOfDocument)
  }

  private func point(in label: STULabel, range: NSRange) -> CGPoint? {
    let textFrame = label.textFrame
    let rects = textFrame.rects(
      for: textFrame.range(forRangeInTruncatedString: range))
    guard rects.rectCount > 0 else { return nil }
    let rect = rects.rect(at: 0)
    return CGPoint(x: rect.midX, y: rect.midY)
  }

  @Test
  func `Conformance and non-editable interaction`() throws {
    let label = label(with: "text", size: CGSize(width: 200, height: 50))
    let textInputProtocol = try #require(NSProtocolFromString("UITextInput"))
    #expect(label.conforms(to: textInputProtocol))
    #expect(label.isSelectable)

    let interaction = label.textInteraction
    #expect(label.interactions.contains { $0 === interaction })
    #expect(interaction.view === label)
    let delegate = try #require(interaction.delegate as? NSObject)
    let controllerClass: AnyClass = try #require(
      NSClassFromString("STULabelTextInteraction"))
    #expect(delegate.isKind(of: controllerClass))
    #expect(interaction.textInput === label)
    #expect(interaction.textInteractionMode == .nonEditable)
    #expect(label.canBecomeFirstResponder)
  }

  @Test
  func `Selectable controls interaction installation`() {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 200, height: 50))
    #expect(!label.isSelectable)

    let interaction = label.textInteraction
    #expect(!label.interactions.contains { $0 === interaction })
    #expect(interaction.view == nil)

    label.isSelectable = true
    #expect(label.interactions.contains { $0 === interaction })
    #expect(interaction.view === label)

    label.isSelectable = false
    #expect(!label.interactions.contains { $0 === interaction })
    #expect(interaction.view == nil)
  }

  @Test
  func `Positions and ranges have value semantics`() throws {
    let firstLabel = label(with: "text", size: CGSize(width: 200, height: 50))
    let secondLabel = label(with: "text", size: CGSize(width: 200, height: 50))
    let firstInput: any UITextInput = firstLabel
    let secondInput: any UITextInput = secondLabel

    let firstPosition = firstInput.beginningOfDocument
    let equivalentPosition = firstInput.beginningOfDocument
    let secondLabelPosition = secondInput.beginningOfDocument
    #expect(firstPosition == equivalentPosition)
    #expect(firstPosition == secondLabelPosition)
    #expect(firstPosition.hash == equivalentPosition.hash)

    let firstRange = try #require(
      firstInput.textRange(
        from: firstPosition,
        to: firstInput.endOfDocument))
    let equivalentRange = try #require(
      firstInput.textRange(
        from: equivalentPosition,
        to: firstInput.endOfDocument))
    #expect(firstRange == equivalentRange)
    #expect(firstRange.hash == equivalentRange.hash)
  }

  @Test
  func `Ranges normalize reversed endpoints for selection handle updates`() throws {
    let label = label(with: "first second", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let lower = try #require(
      input.position(from: input.beginningOfDocument, offset: 2))
    let upper = try #require(
      input.position(from: input.beginningOfDocument, offset: 8))

    let range = try #require(input.textRange(from: upper, to: lower))

    #expect(input.text(in: range) == "rst se")
    #expect(input.compare(lower, to: range.start) == .orderedSame)
    #expect(input.compare(upper, to: range.end) == .orderedSame)
    input.selectedTextRange = range
    #expect(input.selectedTextRange == range)
  }

  @Test
  func `Visible string positions use UTF-16 offsets`() throws {
    let label = label(with: "A👩‍💻B", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let begin = input.beginningOfDocument
    let afterA = try #require(input.position(from: begin, offset: 1))
    let insideEmoji = try #require(input.position(from: afterA, offset: 1))
    let afterEmoji = try #require(input.position(from: begin, offset: 6))
    let end = input.endOfDocument

    #expect(input.offset(from: begin, to: afterA) == 1)
    #expect(input.offset(from: begin, to: insideEmoji) == 2)
    #expect(input.offset(from: afterA, to: afterEmoji) == 5)
    #expect(input.offset(from: afterEmoji, to: end) == 1)
    let emojiRange = try #require(input.textRange(from: afterA, to: afterEmoji))
    #expect(input.text(in: emojiRange) == "👩‍💻")
    let documentRange = try #require(documentRange(for: input))
    let positionWithinRange = try #require(input.position)
    #expect(positionWithinRange(documentRange, 2) == insideEmoji)
    let characterOffset = try #require(input.characterOffset)
    #expect(characterOffset(insideEmoji, documentRange) == 2)
    #expect(input.position(from: begin, offset: -1) == nil)
    #expect(input.position(from: end, offset: 1) == nil)
  }

  @Test
  func `Text styling follows storage direction at a run boundary`() throws {
    let text = NSMutableAttributedString(string: "AB", attributes: [.foregroundColor: UIColor.red])
    text.addAttribute(.foregroundColor, value: UIColor.blue, range: NSRange(location: 1, length: 1))
    let input: any UITextInput = label(with: text, size: CGSize(width: 100, height: 50))
    let boundary = try #require(input.position(from: input.beginningOfDocument, offset: 1))
    let styling = try #require(input.textStyling)
    #expect(styling(boundary, .backward)?[.foregroundColor] as? UIColor == .red)
    #expect(styling(boundary, .forward)?[.foregroundColor] as? UIColor == .blue)
    #expect(styling(input.beginningOfDocument, .backward)?[.foregroundColor] as? UIColor == .red)
    #expect(styling(input.endOfDocument, .forward)?[.foregroundColor] as? UIColor == .blue)
  }

  @Test
  func `Multiline geometry, hit testing, and tokenizer`() throws {
    let label = label(
      with: NSAttributedString(
        string: "first second third fourth fifth",
        attributes: [.font: UIFont.systemFont(ofSize: 18)]),
      size: CGSize(width: 105, height: 130),
      insets: UIEdgeInsets(top: 7, left: 11, bottom: 5, right: 3))
    let input: any UITextInput = label
    let documentRange = try #require(documentRange(for: input))
    let selectionRects = input.selectionRects(for: documentRange)
    #expect(selectionRects.count >= 2)

    let firstRect = try #require(selectionRects.first?.rect)
    let tolerance: CGFloat = 1e-6
    #expect(firstRect.minX + tolerance >= label.textFrame.origin.x)
    #expect(firstRect.minY + tolerance >= label.textFrame.origin.y)

    let point = try #require(point(in: label, range: NSRange(location: 0, length: 1)))
    let hitRange = try #require(input.characterRange(at: point))
    #expect(input.text(in: hitRange) == "f")

    let wordRange = try #require(
      input.tokenizer.rangeEnclosingPosition(
        input.beginningOfDocument,
        with: .word,
        inDirection: UITextDirection(rawValue: UITextStorageDirection.forward.rawValue)))
    #expect(input.text(in: wordRange) == "first")

    let nextLine = try #require(
      input.position(
        from: input.beginningOfDocument,
        in: .down,
        offset: 1))
    #expect(input.offset(from: input.beginningOfDocument, to: nextLine) > 0)
  }

  @Test
  func `Tokenizer boundaries track the two visual sides of a soft wrap`() throws {
    for (text, towardEnd) in [("abcdefghijklmno", UITextLayoutDirection.right), ("אבגדהוזחטיכלמנס", .left)] {
      let label = label(with: text, size: CGSize(width: 45, height: 200))
      let input: any UITextInput = label
      let tokenizer = input.tokenizer
      let forward = UITextDirection(rawValue: UITextStorageDirection.forward.rawValue)
      let backward = UITextDirection(rawValue: UITextStorageDirection.backward.rawValue)
      let visualEnd = UITextDirection(rawValue: towardEnd.rawValue)
      let lines = label.textFrame.textFrame.lines
      #expect(lines.count >= 3)
      let expected = (text as NSString).substring(with: lines[0].rangeInTruncatedString)
      let first = try #require(tokenizer.rangeEnclosingPosition(
        input.beginningOfDocument, with: .line, inDirection: forward))
      #expect(input.text(in: first) == expected)
      let end = try #require(tokenizer.position(from: first.start, toBoundary: .line, inDirection: visualEnd))
      #expect(end == first.end)
      let second = try #require(tokenizer.rangeEnclosingPosition(end, with: .line, inDirection: forward))
      #expect(input.offset(from: end, to: second.start) == 0)
      #expect(input.caretRect(for: end).midY < input.caretRect(for: second.start).midY)
      #expect(tokenizer.rangeEnclosingPosition(second.start, with: .line, inDirection: backward) == first)
      #expect(tokenizer.isPosition(end, atBoundary: .line, inDirection: forward))
      #expect(tokenizer.isPosition(second.start, atBoundary: .line, inDirection: backward))
      #expect(tokenizer.position(from: end, toBoundary: .line, inDirection: forward) == second.end)
      #expect(tokenizer.isPosition(first.start, withinTextUnit: .line, inDirection: forward))
      #expect(!tokenizer.isPosition(first.start, withinTextUnit: .line, inDirection: backward))
      #expect(tokenizer.position(from: input.endOfDocument, toBoundary: .line, inDirection: forward) == nil)
    }
  }

  @Test
  func `Line tokenization preserves spaces and steps across hard breaks and empty lines`() throws {
    let label = label(with: "abc  \r\n\ndef", size: CGSize(width: 160, height: 160))
    let input: any UITextInput = label
    let tokenizer = input.tokenizer
    let forward = UITextDirection(rawValue: UITextStorageDirection.forward.rawValue)
    let backward = UITextDirection(rawValue: UITextStorageDirection.backward.rawValue)
    let first = try #require(tokenizer.rangeEnclosingPosition(
      input.beginningOfDocument, with: .line, inDirection: forward))
    #expect(input.text(in: first) == "abc  ")
    #expect(!tokenizer.isPosition(first.end, withinTextUnit: .line, inDirection: forward))
    let crlfInterior = try #require(input.position(from: first.end, offset: 1))
    #expect(tokenizer.rangeEnclosingPosition(crlfInterior, with: .line, inDirection: backward) == nil)
    #expect(tokenizer.position(from: crlfInterior, toBoundary: .line, inDirection: backward) == first.end)
    let empty = try #require(tokenizer.position(from: first.end, toBoundary: .line, inDirection: forward))
    #expect(input.offset(from: first.end, to: empty) == 2)
    let moved = try #require(input.position(from: first.end, in: .right, offset: 1))
    #expect(input.offset(from: first.end, to: moved) == 2)
    #expect(input.caretRect(for: moved) == input.caretRect(for: empty))
    #expect(tokenizer.isPosition(empty, atBoundary: .line, inDirection: forward))
    #expect(tokenizer.isPosition(empty, atBoundary: .line, inDirection: backward))
    let emptyRange = try #require(input.textRange(from: empty, to: empty))
    input.selectedTextRange = emptyRange
    label.selectionAffinity = .backward
    let afterBreak = try #require(input.selectedTextRange).end
    #expect(input.caretRect(for: afterBreak) == input.caretRect(for: empty))
    #expect(tokenizer.isPosition(afterBreak, atBoundary: .line, inDirection: backward))
    let next = try #require(tokenizer.position(from: empty, toBoundary: .line, inDirection: forward))
    #expect(input.position(from: next, in: .left, offset: 1) == empty)
    let last = try #require(tokenizer.rangeEnclosingPosition(next, with: .line, inDirection: forward))
    #expect(input.text(in: last) == "def")
    #expect(tokenizer.position(from: next, toBoundary: .line, inDirection: backward) == empty)
  }

  @Test
  func `Word tokenizer maps horizontal directions inside an embedded RTL run`() throws {
    let label = label(with: "abc אבג xyz", size: CGSize(width: 180, height: 50))
    let input: any UITextInput = label
    let inside = try #require(input.position(from: input.beginningOfDocument, offset: 5))
    for (visual, storage) in [(UITextLayoutDirection.left, UITextStorageDirection.forward), (.right, .backward)] {
      let expected = try #require(input.tokenizer.position(
        from: inside, toBoundary: .word, inDirection: UITextDirection(rawValue: storage.rawValue)))
      let actual = try #require(input.tokenizer.position(
        from: inside, toBoundary: .word, inDirection: UITextDirection(rawValue: visual.rawValue)))
      #expect(input.compare(actual, to: expected) == .orderedSame)
      #expect(input.offset(from: inside, to: actual) == (visual == .left ? 2 : -1))
    }
  }

  @Test
  func `Word tokenizer enters the visually adjacent run at a shared bidi edge`() throws {
    let label = label(with: "abc אבג xyz", size: CGSize(width: 180, height: 50))
    let input: any UITextInput = label
    let tokenizer = input.tokenizer
    let beforeSpace = try #require(input.position(from: input.beginningOfDocument, offset: 3))
    let afterSpace = try #require(input.position(from: beforeSpace, in: .right, offset: 1))
    let hebrewEnd = try #require(input.position(from: afterSpace, in: .right, offset: 1))
    #expect(input.offset(from: input.beginningOfDocument, to: afterSpace) == 4)
    #expect(input.offset(from: input.beginningOfDocument, to: hebrewEnd) == 7)
    #expect(input.caretRect(for: afterSpace) == input.caretRect(for: hebrewEnd))

    let right = UITextDirection(rawValue: UITextLayoutDirection.right.rawValue)
    let backward = UITextDirection(rawValue: UITextStorageDirection.backward.rawValue)
    let word = try #require(tokenizer.rangeEnclosingPosition(afterSpace, with: .word, inDirection: right))
    #expect(input.text(in: word) == "אבג")
    #expect(tokenizer.isPosition(afterSpace, withinTextUnit: .word, inDirection: right))
    #expect(tokenizer.isPosition(afterSpace, atBoundary: .word, inDirection: right)
      == tokenizer.isPosition(hebrewEnd, atBoundary: .word, inDirection: backward))
    let farEdge = try #require(tokenizer.position(from: afterSpace, toBoundary: .word, inDirection: right))
    let expected = try #require(tokenizer.position(from: hebrewEnd, toBoundary: .word, inDirection: backward))
    #expect(input.compare(farEdge, to: expected) == .orderedSame)
  }

  @Test
  func `Word tokenization respects a zero-width separator across text styles`() throws {
    let text = NSMutableAttributedString(string: "ab\u{200B}cd", attributes: [.font: UIFont.systemFont(ofSize: 18)])
    let forward = UITextDirection(rawValue: UITextStorageDirection.forward.rawValue)
    let right = UITextDirection(rawValue: UITextLayoutDirection.right.rawValue)
    for styled in [false, true] {
      if styled {
        text.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 18), range: NSRange(3..<5))
      }
      let label = label(with: text, size: CGSize(width: 180, height: 50))
      let beforeSeparator = try #require(label.position(from: label.beginningOfDocument, offset: 2))
      let expected = UITextInputStringTokenizer(textInput: label).rangeEnclosingPosition(
        beforeSeparator, with: .word, inDirection: forward)
      #expect(label.tokenizer.rangeEnclosingPosition(beforeSeparator, with: .word, inDirection: right) == expected)
    }
  }

  @Test
  func `Word tokenization stops at the visual edge of a final embedded run`() throws {
    for (text, word, outward) in [("abc אבג", "אבג", UITextLayoutDirection.right), ("אבג abc", "abc", .left)] {
      let input: any UITextInput = label(with: text, size: CGSize(width: 180, height: 50))
      let edge = try #require(input.position(from: input.beginningOfDocument, offset: 4))
      let tokenizer = input.tokenizer
      let outside = UITextDirection(rawValue: outward.rawValue)
      let inside = UITextDirection(rawValue: (outward == .right ? UITextLayoutDirection.left : .right).rawValue)
      let selected = try #require(tokenizer.rangeEnclosingPosition(edge, with: .word, inDirection: inside))
      #expect(input.text(in: selected) == word)
      #expect(tokenizer.rangeEnclosingPosition(edge, with: .word, inDirection: outside) == nil)
      #expect(!tokenizer.isPosition(edge, withinTextUnit: .word, inDirection: outside))
    }
  }

  @Test
  func `Right-to-left selection rect uses right-to-left writing direction`() throws {
    let label = label(with: "שלום עולם", size: CGSize(width: 200, height: 50))
    label.semanticContentAttribute = .forceRightToLeft
    label.layer.display()
    let input: any UITextInput = label
    let end = input.endOfDocument
    let beforeEnd = try #require(input.position(from: end, offset: -1))
    let range = try #require(input.textRange(from: beforeEnd, to: end))
    let rect = try #require(input.selectionRects(for: range).first)
    #expect(rect.writingDirection == .rightToLeft)
    #expect(rect.transform.isIdentity)
    #expect(
      input.baseWritingDirection(for: beforeEnd, in: .backward)
        == .rightToLeft)
  }

  @Test
  func `Mixed-direction selection keeps both handles and encloses the first line`() throws {
    let label = label(with: "אבג abc דהו\nsecond line", size: CGSize(width: 250, height: 100))
    let input: any UITextInput = label
    let beginning = input.beginningOfDocument
    func range(_ indices: Range<Int>) throws -> UITextRange {
      let start = try #require(input.position(from: beginning, offset: indices.lowerBound))
      let end = try #require(input.position(from: beginning, offset: indices.upperBound))
      return try #require(input.textRange(from: start, to: end))
    }

    let disjoint = try range(1..<6)
    let rects = input.selectionRects(for: disjoint)
    let starts = rects.filter(\.containsStart)
    let ends = rects.filter(\.containsEnd)
    #expect(starts.count == 1)
    #expect(ends.count == 1)
    let start = try #require(starts.first)
    let end = try #require(ends.first)
    #expect(start.writingDirection == .rightToLeft)
    #expect(end.writingDirection == .leftToRight)
    #expect(start.rect.minX > end.rect.maxX)
    #expect(input.firstRect(for: disjoint) == rects.reduce(CGRect.null) { $0.union($1.rect) })

    // Selecting the whole Latin run makes the highlight contiguous. The end
    // handle still belongs to that run, at its right edge.
    let touching = try range(1..<7)
    let touchingRects = input.selectionRects(for: touching)
    let touchingStartRect = touchingRects.first(where: \.containsStart)
    let touchingEndRect = touchingRects.first(where: \.containsEnd)
    let touchingStart = try #require(touchingStartRect)
    let touchingEnd = try #require(touchingEndRect)
    #expect(touchingStart.writingDirection == .rightToLeft)
    #expect(touchingEnd.writingDirection == .leftToRight)
    #expect(abs(touchingStart.rect.minX - touchingEnd.rect.maxX) < 0.001)

    let multiline = try range(1..<16)
    let firstLine = try range(1..<11)
    #expect(input.firstRect(for: multiline) == input.firstRect(for: firstLine))

    input.selectedTextRange = disjoint
    label.bounds.size = CGSize(width: 35, height: 500)
    label.layoutIfNeeded()
    label.layer.display()
    let reflowed = try #require(input.selectedTextRange)
    #expect(reflowed == disjoint)
    let endRect = input.selectionRects(for: reflowed).first(where: \.containsEnd)
    let endAfterWrap = try #require(endRect)
    #expect(endAfterWrap.rect.minY > input.firstRect(for: reflowed).minY)
  }

  @Test
  func `A line of zero-width non-whitespace text retains both selection endpoints`() throws {
    let input: any UITextInput = label(with: "\u{2060}\u{2060}", size: CGSize(width: 150, height: 60))
    let range = try #require(documentRange(for: input))
    let rects = input.selectionRects(for: range)
    #expect(rects.count == 1)
    let selection = try #require(rects.first)
    #expect(selection.containsStart && selection.containsEnd)
    #expect(selection.rect.width == 0 && selection.rect.height > 0)
    #expect(input.firstRect(for: range) == selection.rect)
  }

  @Test(arguments: ["\u{202B}", "\u{202E}", "\u{2067}"])
  func selectionHandlesAtDirectionalControls(opener: String) throws {
    let closer = opener == "\u{2067}" ? "\u{2069}" : "\u{202C}"
    let input: any UITextInput = label(with: "A" + opener + "xyz" + closer + "b",
                                     size: CGSize(width: 240, height: 80))
    for indices in [0..<2, 1..<2, 1..<3, 4..<6, 5..<6, 5..<7] {
      let start = try #require(input.position(from: input.beginningOfDocument, offset: indices.lowerBound))
      let end = try #require(input.position(from: input.beginningOfDocument, offset: indices.upperBound))
      let range = try #require(input.textRange(from: start, to: end))
      let rects = input.selectionRects(for: range)
      #expect(rects.filter(\.containsStart).count == 1)
      #expect(rects.filter(\.containsEnd).count == 1)
      if opener == "\u{202E}", indices.count == 1 {
        let rect = try #require(rects.first?.rect)
        #expect(rect.width == 0 && rect.height > 0)
        #expect(input.firstRect(for: range) == rect)
        #expect(abs(rect.midX - input.caretRect(for: end).midX) < 0.001)
      }
    }
  }

  @Test
  func `A rendered soft hyphen takes its source run's direction and owns its handles`() throws {
    let font = try #require(UIFont(name: "HelveticaNeue", size: 18))
    let prefix = NSAttributedString(string: "Test:", attributes: [.font: font])
    let prefixWidth = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(prefix), nil, nil, nil)
    let text = NSAttributedString(string: "Test:دامي\u{00AD}دى", attributes: [.font: font])
    let label = label(with: text, size: CGSize(width: ceil(prefixWidth + 32.85), height: 120))
    let line = try #require(label.textFrame.textFrame.lines.first)
    try #require(line.hasInsertedHyphen)
    let input: any UITextInput = label
    let before = try #require(input.position(from: input.beginningOfDocument, offset: 9))
    let after = try #require(input.position(from: before, offset: 1))
    let hyphen = try #require(input.textRange(from: before, to: after))
    let rects = input.selectionRects(for: hyphen)
    #expect(rects.count == 1)
    let rect = try #require(rects.first)
    #expect(rect.containsStart && rect.containsEnd)
    #expect(rect.writingDirection == .rightToLeft)
    #expect(rect.rect.width > 0)
    let left = try #require(input.position(within: hyphen, farthestIn: .left))
    #expect(abs(input.caretRect(for: before).midX - rect.rect.maxX) < 0.001)
    #expect(abs(input.caretRect(for: left).midX - rect.rect.minX) < 0.001)
  }

  @Test
  func `Visual caret movement retains affinity at bidirectional boundaries`() throws {
    let label = label(with: "abc אבג", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let start = input.beginningOfDocument
    let beforeSpace = try #require(input.position(from: start, offset: 3))
    let afterSpace = try #require(input.position(from: beforeSpace, in: .right, offset: 1))
    let afterBidiBoundary = try #require(input.position(from: afterSpace, in: .right, offset: 1))
    let nextBidiPosition = try #require(
      input.position(from: afterBidiBoundary, in: .right, offset: 1))
    let zeroOffsetPosition = try #require(input.position(from: afterSpace, offset: 0))

    #expect(input.offset(from: start, to: afterSpace) == 4)
    #expect(input.offset(from: start, to: afterBidiBoundary) == 7)
    #expect(input.offset(from: start, to: nextBidiPosition) == 6)
    #expect(zeroOffsetPosition == afterSpace)
    #expect(input.caretRect(for: zeroOffsetPosition) == input.caretRect(for: afterSpace))

    let documentRange = try #require(documentRange(for: input))
    let farthestRight = try #require(input.position(within: documentRange, farthestIn: .right))
    #expect(input.offset(from: start, to: farthestRight) == 4)
    #expect(
      input.caretRect(for: farthestRight).midX
        > input.caretRect(for: input.endOfDocument).midX)

    let prefix = try #require(input.textRange(from: start, to: afterSpace))
    let rightEdge = input.caretRect(for: farthestRight)
    let hit = try #require(
      input.closestPosition(
        to: CGPoint(x: rightEdge.maxX + 1, y: rightEdge.midY), within: prefix))
    #expect(input.caretRect(for: hit) == input.caretRect(for: afterSpace))

    let leftToRightLabel = self.label(with: "a👩‍💻b", size: CGSize(width: 200, height: 50))
    let leftToRightInput: any UITextInput = leftToRightLabel
    let afterA = try #require(
      leftToRightInput.position(
        from: leftToRightInput.beginningOfDocument,
        in: .right,
        offset: 1))
    let afterEmoji = try #require(leftToRightInput.position(from: afterA, in: .right, offset: 1))
    #expect(leftToRightInput.offset(from: leftToRightInput.beginningOfDocument, to: afterA) == 1)
    #expect(
      leftToRightInput.offset(from: leftToRightInput.beginningOfDocument, to: afterEmoji) == 6)

    let rightToLeftLabel = self.label(with: "אבג", size: CGSize(width: 200, height: 50))
    let rightToLeftInput: any UITextInput = rightToLeftLabel
    let afterFirstVisualCharacter = try #require(
      rightToLeftInput.position(
        from: rightToLeftInput.beginningOfDocument,
        in: .left,
        offset: 1))
    #expect(
      rightToLeftInput.offset(
        from: rightToLeftInput.beginningOfDocument,
        to: afterFirstVisualCharacter) == 1)
  }

  @Test
  func `Horizontal caret movement crosses wrapped lines in both writing directions`() throws {
    let wrappedLabel = self.label(with: "first second third", size: CGSize(width: 80, height: 100))
    let wrappedInput: any UITextInput = wrappedLabel
    let nextLine = try #require(
      wrappedInput.position(
        from: wrappedInput.beginningOfDocument,
        in: .down,
        offset: 1))
    #expect(
      wrappedInput.compare(nextLine, to: wrappedInput.beginningOfDocument) == .orderedDescending)

    var wrappedPosition = wrappedInput.beginningOfDocument
    var movedToAnotherLine = false
    var previousCaret = wrappedInput.caretRect(for: wrappedPosition)
    for _ in 0...wrappedLabel.text.utf16.count {
      guard let next = wrappedInput.position(from: wrappedPosition, in: .right, offset: 1) else {
        break
      }
      let caret = wrappedInput.caretRect(for: next)
      movedToAnotherLine = movedToAnotherLine || caret.midY > previousCaret.midY
      previousCaret = caret
      wrappedPosition = next
    }
    #expect(movedToAnotherLine)
    #expect(wrappedInput.compare(wrappedPosition, to: wrappedInput.endOfDocument) == .orderedSame)

    for _ in 0...wrappedLabel.text.utf16.count {
      guard let previous = wrappedInput.position(from: wrappedPosition, in: .left, offset: 1) else {
        break
      }
      wrappedPosition = previous
    }
    #expect(
      wrappedInput.compare(wrappedPosition, to: wrappedInput.beginningOfDocument) == .orderedSame)

    let wrappedRightToLeftLabel = self.label(
      with: "אבג דהו זחט יכל מנס",
      size: CGSize(width: 80, height: 100))
    wrappedRightToLeftLabel.semanticContentAttribute = .forceRightToLeft
    wrappedRightToLeftLabel.layoutIfNeeded()
    wrappedRightToLeftLabel.layer.display()
    let wrappedRightToLeftInput: any UITextInput = wrappedRightToLeftLabel
    var wrappedRightToLeftPosition = wrappedRightToLeftInput.beginningOfDocument
    for _ in 0...wrappedRightToLeftLabel.text.utf16.count {
      guard
        let next = wrappedRightToLeftInput.position(
          from: wrappedRightToLeftPosition,
          in: .left,
          offset: 1)
      else {
        break
      }
      wrappedRightToLeftPosition = next
    }
    #expect(
      wrappedRightToLeftInput.compare(
        wrappedRightToLeftPosition,
        to: wrappedRightToLeftInput.endOfDocument) == .orderedSame)

    for _ in 0...wrappedRightToLeftLabel.text.utf16.count {
      guard
        let previous = wrappedRightToLeftInput.position(
          from: wrappedRightToLeftPosition,
          in: .right,
          offset: 1)
      else {
        break
      }
      wrappedRightToLeftPosition = previous
    }
    #expect(
      wrappedRightToLeftInput.compare(
        wrappedRightToLeftPosition,
        to: wrappedRightToLeftInput.beginningOfDocument) == .orderedSame)
  }

  @Test
  func `Hit testing and vertical movement retain empty lines`() throws {
    for text in ["abc\n\ndef", "אבג\n\nדהו", "\n\n", "abc\n \ndef"] {
      let label = label(
        with: NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 18)]),
        size: CGSize(width: 200, height: 200),
        insets: UIEdgeInsets(top: 7, left: 11, bottom: 0, right: 3))
      let input: any UITextInput = label
      let range = try #require(documentRange(for: input))
      let lines = label.textFrame.textFrame.lines
      var emptyLineCount = 0
      for line in lines where line.width == 0 {
        emptyLineCount += 1
        let index = line.rangeInTruncatedString.location
        let start = try #require(input.position(from: input.beginningOfDocument, offset: index))
        let caret = input.caretRect(for: start)
        for x in [CGFloat(-50), caret.midX, 250] {
          let point = CGPoint(x: x, y: caret.midY)
          let hit = try #require(input.closestPosition(to: point))
          #expect(input.offset(from: input.beginningOfDocument, to: hit) == index)
          #expect(input.caretRect(for: hit) == caret)
          #expect(input.closestPosition(to: point, within: range) == hit)
          #expect(input.characterRange(at: point) == nil)
        }
      }
      #expect(emptyLineCount > 0)
      var position = input.beginningOfDocument
      for line in lines.dropFirst() {
        let next = try #require(input.position(from: position, in: .down, offset: 1))
        let start = try #require(
          input.position(from: input.beginningOfDocument, offset: line.rangeInTruncatedString.location))
        #expect(input.caretRect(for: next).midY == input.caretRect(for: start).midY)
        position = next
      }
      #expect(input.position(from: position, in: .down, offset: 1) == nil)
    }
  }

  @Test
  func `Point queries choose the same line across paragraph indents`() throws {
    for text in ["a\nb", "א\nב"] {
      let firstParagraph = NSMutableParagraphStyle()
      firstParagraph.firstLineHeadIndent = 150
      firstParagraph.headIndent = 150
      let attributedText = NSMutableAttributedString(
        string: text, attributes: [.font: UIFont.systemFont(ofSize: 18)])
      attributedText.addAttribute(.paragraphStyle, value: firstParagraph, range: NSRange(location: 0, length: 2))
      let label = label(
        with: attributedText, size: CGSize(width: 250, height: 200),
        insets: UIEdgeInsets(top: 7, left: 11, bottom: 0, right: 3))
      let input: any UITextInput = label
      let document = try #require(documentRange(for: input))
      for index in [0, 2] {
        let start = try #require(input.position(from: input.beginningOfDocument, offset: index))
        let caret = input.caretRect(for: start)
        for x in [CGFloat(-40), caret.midX, 280] {
          let point = CGPoint(x: x, y: caret.midY)
          let position = try #require(input.closestPosition(to: point))
          let character = try #require(input.characterRange(at: point))
          #expect(input.offset(from: input.beginningOfDocument, to: character.start) == index)
          #expect(input.offset(from: character.start, to: character.end) == 1)
          #expect(input.caretRect(for: position).midY == caret.midY)
          #expect(input.closestPosition(to: point, within: document) == position)
        }
      }
    }
  }

  @Test
  func `Trailing whitespace and line terminators have usable carets`() throws {
    for text in ["abc  ", "אבג  ", "abc\n\ndef", "a\r\nb", " \t "] {
      let label = label(with: text, size: CGSize(width: 200, height: 200))
      let input: any UITextInput = label
      for index in 0...text.utf16.count {
        let position = try #require(input.position(from: input.beginningOfDocument, offset: index))
        let caret = input.caretRect(for: position)
        #expect(!caret.isEmpty, "Missing caret at UTF-16 offset \(index) in \(text.debugDescription)")
        #expect(caret.origin.x.isFinite && caret.origin.y.isFinite)
      }
      if text.hasSuffix("  ") {
        let direction: UITextLayoutDirection = text.hasPrefix("abc") ? .left : .right
        let previous = try #require(input.position(from: input.endOfDocument, in: direction, offset: 1))
        #expect(input.offset(from: previous, to: input.endOfDocument) == 1)
        let beforeWhitespace = try #require(
          input.position(from: input.endOfDocument, in: direction, offset: 2))
        #expect(input.offset(from: beforeWhitespace, to: input.endOfDocument) == 2)
      }
    }
  }

  @Test
  func `Multi-character visual movement matches individual steps`() throws {
    for text in [
      String(repeating: "a", count: 800),
      "abc אבג def",
      "a👩‍💻e\u{301}b",
      "لا للغة العَرَبِيَّة",
      "क्‍ष कक्षा नमस्ते",
      "เก้า ภาษาไทย",
      "abc  ",
    ] {
      let label = label(with: text, size: CGSize(width: 20000, height: 100))
      let input: any UITextInput = label
      for direction in [UITextLayoutDirection.right, .left] {
        let range = try #require(documentRange(for: input))
        let start = try #require(
          input.position(within: range, farthestIn: direction == .right ? .left : .right))
        var current = start
        var count = 0
        while let next = input.position(from: current, in: direction, offset: 1) {
          count += 1
          #expect(count <= text.utf16.count * 2 + 1)
          if count > text.utf16.count * 2 + 1 { break }
          let direct = try #require(input.position(from: start, in: direction, offset: count))
          #expect(direct == next)
          #expect(input.caretRect(for: direct) == input.caretRect(for: next))
          current = next
        }
        #expect(count > 0)
        #expect(input.position(from: start, in: direction, offset: count + 1) == nil)
      }
    }
  }

  @Test(arguments: [CGFloat(24), 96])
  func `Caret geometry agrees with rendered text after truncation and scaling`(_ fontSize: CGFloat) throws {
    for text in [
      "office affinity efficient",
      "אבג דהו זחט יכל מנס",
      "abc אבג def דהו ghi",
      "a👩‍💻e\u{301}b and more text",
    ] {
      for mode in [STULastLineTruncationMode.start, .middle, .end] {
        for minimumScale in [CGFloat(1), 0.6] {
          let label = label(
            with: NSAttributedString(
              string: text,
              attributes: [.font: UIFont(name: "TimesNewRomanPSMT", size: fontSize)!, .ligature: 1]),
            size: CGSize(width: 5 * fontSize, height: 3 * fontSize),
            insets: UIEdgeInsets(top: 5, left: 7, bottom: 3, right: 11))
          label.maximumNumberOfLines = 1
          label.lastLineTruncationMode = mode
          label.minimumTextScaleFactor = minimumScale
          label.layoutIfNeeded()
          label.layer.display()
          let input: any UITextInput = label
          let frame = label.textFrame
          let length = input.offset(from: input.beginningOfDocument, to: input.endOfDocument)
          let rects = frame.rects(
            for: frame.range(forRangeInTruncatedString: NSRange(location: 0, length: length)))
          #expect(rects.rectCount > 0)
          for index in 0..<rects.rectCount {
            let rect = rects.rect(at: index)
            for x in stride(from: rect.minX + 0.5, to: rect.maxX, by: 3) {
              let cluster = frame.rangeOfGraphemeCluster(
                closestTo: CGPoint(x: x, y: rect.midY),
                ignoringTrailingWhitespace: true)
              for fraction in [CGFloat(0.25), 0.75] {
                let point = CGPoint(
                  x: cluster.bounds.minX + fraction * cluster.bounds.width,
                  y: cluster.bounds.midY)
                let position = try #require(input.closestPosition(to: point))
                let caret = input.caretRect(for: position)
                let hit = try #require(input.characterRange(at: point))
                let hitStart = input.offset(from: input.beginningOfDocument, to: hit.start)
                let hitLength = input.offset(from: hit.start, to: hit.end)
                #expect(NSRange(location: hitStart, length: hitLength) == cluster.range.rangeInTruncatedString)
                let expectedX = fraction < 0.5 ? cluster.bounds.minX : cluster.bounds.maxX
                #expect(
                  abs(caret.midX - expectedX) < 0.01,
                  "\(text), \(mode), scale \(minimumScale), position \(input.offset(from: input.beginningOfDocument, to: position))")
                #expect(caret.height > 0)
              }
            }
          }
        }
      }
    }
  }

  @Test
  func `Style boundaries do not split grapheme navigation`() throws {
    for (text, styledRange) in [
      ("a\u{301}b", NSRange(location: 1, length: 1)),
      ("👩‍💻b", NSRange(location: 3, length: 2)),
      ("🇦🇺b", NSRange(location: 2, length: 2)),
    ] {
      let text = NSMutableAttributedString(
        string: text, attributes: [.font: UIFont.systemFont(ofSize: 18)])
      text.addAttribute(.font, value: UIFont.systemFont(ofSize: 28), range: styledRange)
      let label = label(with: text, size: CGSize(width: 250, height: 80))
      let input: any UITextInput = label
      let firstCharacterEnd = (text.string as NSString).rangeOfComposedCharacterSequence(at: 0).length
      let afterFirst = try #require(input.position(from: input.beginningOfDocument, in: .right, offset: 1))
      #expect(input.offset(from: input.beginningOfDocument, to: afterFirst) == firstCharacterEnd)
      let beforeLast = try #require(input.position(from: input.endOfDocument, in: .left, offset: 1))
      #expect(input.offset(from: input.beginningOfDocument, to: beforeLast) == firstCharacterEnd)
      let beginning = try #require(input.position(from: beforeLast, in: .left, offset: 1))
      #expect(input.offset(from: input.beginningOfDocument, to: beginning) == 0)
      let end = try #require(input.position(from: afterFirst, in: .right, offset: 1))
      #expect(input.offset(from: input.beginningOfDocument, to: end) == text.length)
    }
  }

  @Test
  func `Multi-glyph clusters share selection and caret edges`() throws {
    for text in ["لا للغة العَرَبِيَّة", "क्‍ष कक्षा नमस्ते", "เก้า ภาษาไทย"] {
      for mode in [STULastLineTruncationMode.start, .middle, .end] {
        let label = label(
          with: NSAttributedString(
            string: text, attributes: [.font: UIFont.systemFont(ofSize: 24), .ligature: 1]),
          size: CGSize(width: 120, height: 72))
        label.maximumNumberOfLines = 1
        label.lastLineTruncationMode = mode
        label.layoutIfNeeded()
        label.layer.display()
        let input: any UITextInput = label
        let frame = label.textFrame
        let bounds = input.firstRect(for: try #require(documentRange(for: input)))
        for x in stride(from: bounds.minX + 0.5, to: bounds.maxX, by: 3) {
          let point = CGPoint(x: x, y: bounds.midY)
          let cluster = frame.rangeOfGraphemeCluster(closestTo: point, ignoringTrailingWhitespace: true)
          let range = try #require(input.characterRange(at: point))
          let left = try #require(input.position(within: range, farthestIn: .left))
          let right = try #require(input.position(within: range, farthestIn: .right))
          #expect(abs(input.caretRect(for: left).midX - cluster.bounds.minX) < 0.01,
            "\(text), \(mode), x \(x), range \(cluster.range.rangeInTruncatedString)")
          #expect(abs(input.caretRect(for: right).midX - cluster.bounds.maxX) < 0.01,
            "\(text), \(mode), x \(x), range \(cluster.range.rangeInTruncatedString)")
        }
      }
    }
  }

  @Test
  func `Hidden text does not change visible caret navigation`() throws {
    for mode in [STULastLineTruncationMode.start, .middle, .end] {
      var referenceOffsets: [Int] = []
      var referenceRects: [CGRect] = []
      for count in [1000, 10000, 100000] {
        let label = label(with: String(repeating: "a", count: count), size: CGSize(width: 100, height: 60))
        label.maximumNumberOfLines = 1
        label.lastLineTruncationMode = mode
        label.layoutIfNeeded()
        label.layer.display()
        let input: any UITextInput = label
        var offsets: [Int] = []
        var rects: [CGRect] = []
        var position: UITextPosition? = input.beginningOfDocument
        while let current = position {
          offsets.append(input.offset(from: input.beginningOfDocument, to: current))
          rects.append(input.caretRect(for: current))
          #expect(offsets.count < 20)
          if offsets.count >= 20 { break }
          position = input.position(from: current, in: .right, offset: 1)
        }
        #expect(offsets.last == input.offset(from: input.beginningOfDocument, to: input.endOfDocument))
        if count == 1000 {
          referenceOffsets = offsets
          referenceRects = rects
        } else {
          #expect(offsets == referenceOffsets)
          #expect(rects == referenceRects)
        }
      }
    }
  }

  @Test
  func `Inserted hyphens preserve caret geometry in both writing directions`() throws {
    for text in ["ab\u{AD}cdefghij", "אב\u{AD}גדהוזחטי"] {
      let label = label(with: text, size: CGSize(width: 35, height: 200))
      let input: any UITextInput = label
      let frame = label.textFrame
      #expect(try #require(frame.textFrame.lines.first).hasInsertedHyphen)
      for index in 0..<2 {
        let rects = frame.rects(
          for: frame.range(forRangeInTruncatedString: NSRange(location: index, length: 1)))
        let rect = rects.rect(at: 0)
        let position = try #require(input.position(from: input.beginningOfDocument, offset: index))
        let expectedX = text.hasPrefix("ab") ? rect.minX : rect.maxX
        #expect(abs(input.caretRect(for: position).midX - expectedX) < 0.01)
      }
      let precedingRects = frame.rects(
        for: frame.range(forRangeInTruncatedString: NSRange(location: 1, length: 1)))
      let precedingRect = precedingRects.rect(at: 0)
      let beforeHyphen = try #require(input.position(from: input.beginningOfDocument, offset: 2))
      let expectedX = text.hasPrefix("ab") ? precedingRect.maxX : precedingRect.minX
      #expect(abs(input.caretRect(for: beforeHyphen).midX - expectedX) < 0.01)
      let afterHyphen = try #require(
        input.position(from: beforeHyphen, in: text.hasPrefix("ab") ? .right : .left, offset: 1))
      #expect(input.offset(from: input.beginningOfDocument, to: afterHyphen) == 3)
      #expect(input.caretRect(for: afterHyphen).midY == input.caretRect(for: beforeHyphen).midY)
    }
  }

  @Test
  func `Character extension follows storage characters across bidi boundaries`() throws {
    for text in ["abc אבג def", "אבג abc דהו", "a👩‍💻e\u{301}b"] {
      let label = label(with: text, size: CGSize(width: 90, height: 200))
      let input: any UITextInput = label
      let string = text as NSString
      var index = 0
      while index < string.length {
        let character = string.rangeOfComposedCharacterSequence(at: index)
        let position = try #require(input.position(from: input.beginningOfDocument, offset: index))
        for direction in [UITextLayoutDirection.right, .up, .down] {
          let range = try #require(input.characterRange(byExtending: position, in: direction))
          #expect(input.text(in: range) == string.substring(with: character))
        }
        let after = try #require(
          input.position(from: input.beginningOfDocument, offset: NSMaxRange(character)))
        let backward = try #require(input.characterRange(byExtending: after, in: .left))
        #expect(input.text(in: backward) == string.substring(with: character))
        index = NSMaxRange(character)
      }
    }

    let label = label(with: "abc אבג", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let beforeSpace = try #require(input.position(from: input.beginningOfDocument, offset: 3))
    let afterSpace = try #require(input.position(from: beforeSpace, in: .right, offset: 1))
    let range = try #require(input.characterRange(byExtending: afterSpace, in: .right))
    #expect(input.text(in: range) == "א")
    #expect(input.characterRange(byExtending: input.beginningOfDocument, in: .left) == nil)
    #expect(input.characterRange(byExtending: input.endOfDocument, in: .right) == nil)
  }

  @Test
  func verticalMovementKeepsTheStartingColumnAcrossShortLines() throws {
    let input: any UITextInput = label(
      with: "abcdefghij\nx\nabcdefghij", size: CGSize(width: 220, height: 120))
    let top = try #require(input.position(from: input.beginningOfDocument, offset: 8))
    let bottom = try #require(input.position(from: input.endOfDocument, offset: -2))
    let down = try #require(input.position(from: top, in: .down, offset: 2))
    let up = try #require(input.position(from: bottom, in: .up, offset: 2))
    #expect(input.caretRect(for: down) == input.caretRect(for: bottom))
    #expect(input.caretRect(for: up) == input.caretRect(for: top))
    #expect(input.position(from: top, in: .down, offset: .max) == nil)
    #expect(input.position(from: bottom, in: .up, offset: .max) == nil)
  }

  @Test
  func `Vertical movement uses the visual line at soft wraps`() throws {
    for text in ["abcdefghijklmno", "אבגדהוזחטיכלמנס"] {
      let label = label(with: text, size: CGSize(width: 45, height: 200))
      let input: any UITextInput = label
      let lines = label.textFrame.textFrame.lines
      #expect(lines.count >= 3)
      let endIndex = NSMaxRange(lines[0].rangeInTruncatedString)
      let beforeEnd = try #require(
        input.position(from: input.beginningOfDocument, offset: endIndex - 1))
      let direction: UITextLayoutDirection = text == "abcdefghijklmno" ? .right : .left
      let endOfFirstLine = try #require(input.position(from: beforeEnd, in: direction, offset: 1))
      let startOfSecondLine = try #require(
        input.position(from: input.beginningOfDocument, offset: endIndex))
      #expect(input.compare(endOfFirstLine, to: startOfSecondLine) == .orderedSame)
      #expect(input.caretRect(for: endOfFirstLine).midY < input.caretRect(for: startOfSecondLine).midY)
      #expect(input.position(from: endOfFirstLine, in: .up, offset: 1) == nil)

      let collapsed = try #require(input.textRange(from: startOfSecondLine, to: endOfFirstLine))
      let positionWithinRange = try #require(input.position)
      #expect(positionWithinRange(collapsed, 0) == endOfFirstLine)
      input.selectedTextRange = collapsed
      #expect(label.selectionAffinity == .backward)
      #expect(input.firstRect(for: collapsed) == input.caretRect(for: endOfFirstLine))
      label.selectionAffinity = .forward
      let caret = try #require(input.selectedTextRange)
      #expect(caret.isEmpty)
      #expect(caret.start == startOfSecondLine)
      #expect(caret.end == startOfSecondLine)

      let rangeAcrossLines = try #require(input.textRange(from: beforeEnd, to: startOfSecondLine))
      input.selectedTextRange = rangeAcrossLines
      label.selectionAffinity = .backward
      let selection = try #require(input.selectedTextRange)
      #expect(selection.start == beforeEnd)
      #expect(selection.end == endOfFirstLine)

      let down = try #require(input.position(from: endOfFirstLine, in: .down, offset: 1))
      #expect(abs(input.caretRect(for: down).midY - input.caretRect(for: startOfSecondLine).midY) < 0.5)
      let up = try #require(input.position(from: down, in: .up, offset: 1))
      #expect(abs(input.caretRect(for: up).midY - input.caretRect(for: endOfFirstLine).midY) < 0.5)
    }
  }

  @Test
  func `Constrained hit testing preserves caret affinity`() throws {
    for (text, width) in [("abc אבג", 200.0), ("abcdefghijklmno", 45.0)] {
      let label = label(with: text, size: CGSize(width: width, height: 200))
      let input: any UITextInput = label
      let wholeDocument = try #require(documentRange(for: input))
      let preceding = try #require(input.position(from: input.beginningOfDocument, offset: 3))
      let boundary = try #require(input.position(from: preceding, in: .right, offset: 1))
      let caret = input.caretRect(for: boundary)
      let point = CGPoint(x: caret.midX - 0.1, y: caret.midY)
      let hit = try #require(input.closestPosition(to: point))
      let constrainedHit = try #require(input.closestPosition(to: point, within: wholeDocument))
      #expect(constrainedHit == hit)
      #expect(input.caretRect(for: constrainedHit) == input.caretRect(for: hit))

      let collapsedRange = try #require(input.textRange(from: boundary, to: boundary))
      for x in [-100.0, 1000.0] {
        let clamped = try #require(
          input.closestPosition(to: CGPoint(x: x, y: caret.midY), within: collapsedRange))
        #expect(clamped == boundary)
        #expect(input.caretRect(for: clamped) == caret)
      }
    }
  }

  @Test(.disabled(if: ProcessInfo.processInfo.isMacCatalystApp, "This test clears the general pasteboard."))
  func `Visible truncation is the only copyable text`() throws {
    let label = label(
      with: "abcdefghijklmnopqrst",
      size: CGSize(width: 62, height: 50))
    label.maximumNumberOfLines = 1
    label.lastLineTruncationMode = .end
    label.layer.display()
    let input: any UITextInput = label
    let visibleString = label.textFrame.truncatedAttributedString.string
    #expect(visibleString != label.text)
    let documentRange = try #require(documentRange(for: input))
    #expect(input.text(in: documentRange) == visibleString)
    let forward = UITextDirection(rawValue: UITextStorageDirection.forward.rawValue)
    let lineRange = try #require(input.tokenizer.rangeEnclosingPosition(
      input.beginningOfDocument, with: .line, inDirection: forward))
    #expect(input.text(in: lineRange) == visibleString)

    label.selectAll(nil)
    #expect(
      label.canPerformAction(
        #selector(UIResponderStandardEditActions.copy(_:)),
        withSender: nil))
    let pasteboard = UIPasteboard.general
    pasteboard.items = []
    // Reading the pasteboard directly triggers the system confirmation prompt during tests.
    #expect(!pasteboard.hasStrings)
    label.copy(nil)
    #expect(pasteboard.hasStrings)
  }

  @Test(.disabled(if: ProcessInfo.processInfo.isMacCatalystApp, "This test clears the general pasteboard."))
  func `Copy expands selected attachments without changing the text input range`() throws {
    let attachment = STUTextAttachment(
      width: 10, ascent: 8, descent: 2, leading: 0,
      imageBounds: .zero, colorInfo: [], stringRepresentation: "USD")
    let text = NSMutableAttributedString(string: "Pay ")
    text.append(NSAttributedString(stu_attachment: attachment))
    text.append(NSAttributedString(string: " 25"))
    let decorative = STUTextAttachment(
      width: 10, ascent: 8, descent: 2, leading: 0,
      imageBounds: .zero, colorInfo: [], stringRepresentation: nil)
    text.append(NSAttributedString(stu_attachment: decorative))
    text.append(NSAttributedString(string: " today"))
    let label = label(with: text, size: CGSize(width: 240, height: 50))
    let input: any UITextInput = label
    let start = try #require(input.position(from: input.beginningOfDocument, offset: 4))
    let end = try #require(input.position(from: start, offset: 4))
    let range = try #require(input.textRange(from: start, to: end))
    input.selectedTextRange = range
    let attributedText = try #require(input.attributedText)
    let selected = attributedText(range)
    #expect(selected.stu_attributedStringByReplacingSTUAttachmentsWithStringRepresentations().string == "USD 25")
    #expect(input.text(in: range) == "\u{FFFC} 25")

    // The simulator test runner cannot read the general pasteboard. A selection
    // containing only a decorative attachment has no plain text to write.
    let pasteboard = UIPasteboard.general
    pasteboard.items = []
    label.copy(nil)
    #expect(pasteboard.hasStrings)
    let changeCount = pasteboard.changeCount
    let afterDecoration = try #require(input.position(from: end, offset: 1))
    let decorationRange = try #require(input.textRange(from: end, to: afterDecoration))
    input.selectedTextRange = decorationRange
    label.copy(nil)
    #expect(pasteboard.changeCount == changeCount)
  }

  @Test
  func `Truncation token link cannot be selected`() throws {
    let font = UIFont.systemFont(ofSize: 18)
    let token = NSMutableAttributedString(
      string: "… more",
      attributes: [.font: font])
    token.addAttribute(
      .link,
      value: "more",
      range: NSRange(location: 2, length: 4))
    let label = label(
      with: NSAttributedString(
        string: "A long sentence that needs truncation.",
        attributes: [.font: font]),
      size: CGSize(width: 120, height: 50))
    label.maximumNumberOfLines = 1
    label.truncationToken = token
    label.layer.display()

    #expect(label.links.count == 1)
    let link = label.links[0]
    let input: any UITextInput = label
    let interaction = label.textInteraction
    let delegate = try #require(interaction.delegate)
    let interactionShouldBegin = try #require(delegate.interactionShouldBegin)
    let linkPoint = try #require(
      point(in: label, range: link.rangeInTruncatedString))
    #expect(!interactionShouldBegin(interaction, linkPoint))
    let documentRange = try #require(documentRange(for: input))
    input.selectedTextRange = documentRange
    let selection = try #require(input.selectedTextRange)
    #expect(
      input.offset(from: input.beginningOfDocument, to: selection.end)
        == link.rangeInTruncatedString.location)
    #expect(
      input.text(in: selection)
        == (label.textFrame.truncatedAttributedString.string as NSString)
        .substring(to: link.rangeInTruncatedString.location))

    let linkStart = try #require(
      input.position(
        from: input.beginningOfDocument,
        offset: link.rangeInTruncatedString.location))
    let linkEnd = try #require(
      input.position(
        from: linkStart,
        offset: link.rangeInTruncatedString.length))
    let linkRange = try #require(input.textRange(from: linkStart, to: linkEnd))
    input.selectedTextRange = linkRange
    #expect(input.selectedTextRange == nil)
  }

  @Test
  func selectionExcludesLinksInEveryTruncationScope() throws {
    let font = UIFont.systemFont(ofSize: 18)
    let token = NSMutableAttributedString(string: "[A/B]", attributes: [.font: font])
    for (offset, value) in [(1, "first"), (3, "second")] {
      token.addAttribute(.link, value: value, range: NSRange(location: offset, length: 1))
    }
    let text = NSMutableAttributedString(string: "")
    for line in ["First paragraph long enough to wrap.\n", "Second paragraph long enough to wrap."] {
      let scope = STUTruncationScope(maximumNumberOfLines: 1, lastLineTruncationMode: .end, truncationToken: token)
      text.append(NSAttributedString(string: line, attributes: [.font: font, .stuTruncationScope: scope]))
    }
    let label = label(with: text, size: CGSize(width: 125, height: 100))
    let input: any UITextInput = label
    try #require(label.links.count == 4)
    for i in 0..<label.links.count {
      let range = label.links[i].rangeInTruncatedString
      let start = try #require(input.position(from: input.beginningOfDocument, offset: range.location))
      let end = try #require(input.position(from: start, offset: range.length))
      let linkRange = try #require(input.textRange(from: start, to: end))
      input.selectedTextRange = linkRange
      #expect(input.selectedTextRange == nil)
    }

    // Clipping the linked "B" from "B]" must preserve the affinity of the surviving end.
    let finalLink = label.links[3].rangeInTruncatedString
    let start = try #require(input.position(from: input.beginningOfDocument, offset: finalLink.location))
    let bracket = try #require(input.position(from: start, offset: 1))
    let end = try #require(input.position(from: bracket, offset: 1))
    let bracketRange = try #require(input.textRange(from: bracket, to: end))
    input.selectedTextRange = bracketRange
    label.selectionAffinity = .backward
    let backwardEnd = try #require(input.selectedTextRange?.end)
    let backwardRange = try #require(input.textRange(from: start, to: backwardEnd))
    input.selectedTextRange = backwardRange
    #expect(input.selectedTextRange.flatMap { input.text(in: $0) } == "]")
    #expect(label.selectionAffinity == .backward)
  }

  @Test
  func addingLinkToDisplayedTokenRevalidatesSelection() throws {
    let label = label(with: "A sentence long enough to truncate", size: CGSize(width: 125, height: 60))
    label.maximumNumberOfLines = 1
    let token = NSMutableAttributedString(string: "[more]", attributes: [.font: UIFont.systemFont(ofSize: 18)])
    label.truncationToken = token
    label.layer.display()
    let input: any UITextInput = label
    let end = input.endOfDocument
    let start = try #require(input.position(from: end, offset: -token.length))
    let tokenRange = try #require(input.textRange(from: start, to: end))
    input.selectedTextRange = tokenRange
    #expect(input.selectedTextRange.flatMap { input.text(in: $0) } == "[more]")

    let recorder = TextInputDelegateRecorder()
    input.inputDelegate = recorder
    let linked = NSMutableAttributedString(attributedString: token)
    linked.addAttribute(.link, value: "more", range: NSRange(location: 0, length: linked.length))
    label.truncationToken = linked
    label.layer.display()

    try #require(label.links.count == 1)
    #expect(input.selectedTextRange == nil)
    #expect(recorder.selectionWillChangeCount == 1)
    #expect(recorder.selectionDidChangeCount == 1)
    #expect(recorder.textDidChangeCount == 0)
  }

  @Test
  func `Editing and marked text operations are no-ops`() throws {
    let label = label(with: "unchanged", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let range = try #require(documentRange(for: input))

    input.insertText("x")
    input.deleteBackward()
    input.replace(range, withText: "replacement")
    input.setMarkedText("marked", selectedRange: NSRange(location: 0, length: 1))
    input.unmarkText()
    #expect(label.text == "unchanged")
    #expect(input.markedTextRange == nil)
    #expect(
      !label.canPerformAction(
        #selector(UIResponderStandardEditActions.cut(_:)),
        withSender: nil))
    #expect(
      !label.canPerformAction(
        #selector(UIResponderStandardEditActions.paste(_:)),
        withSender: nil))
    let shouldChangeText = try #require(input.shouldChangeText)
    #expect(!shouldChangeText(range, "replacement"))
    #expect(label.value(forKey: "editable") as? Bool == false)
  }

  @Test
  func `System-owned menu actions use responder validation`() {
    let label = TextInputSystemActionLabel(
      frame: CGRect(x: 0, y: 0, width: 200, height: 50))
    label.isSelectable = true
    label.text = "text"

    #expect(
      label.canPerformAction(
        #selector(TextInputSystemActionLabel.performSystemAction(_:)),
        withSender: nil))
    #expect(
      !label.canPerformAction(
        #selector(UIResponderStandardEditActions.cut(_:)),
        withSender: nil))
    #expect(
      !label.canPerformAction(
        #selector(UIResponderStandardEditActions.paste(_:)),
        withSender: nil))
    #expect(
      !label.canPerformAction(
        #selector(UIResponderStandardEditActions.delete(_:)),
        withSender: nil))
  }

  @Test(arguments: [false, true])
  func `Visible text change notifies input delegate and invalidates selection`(asynchronously: Bool) async throws {
    let label = label(with: "before", size: CGSize(width: 200, height: 50))
    label.displaysAsynchronously = asynchronously
    let input: any UITextInput = label
    let recorder = TextInputDelegateRecorder()
    input.inputDelegate = recorder
    let documentRange = try #require(documentRange(for: input))
    input.selectedTextRange = documentRange
    recorder.selectionWillChangeCount = 0
    recorder.selectionDidChangeCount = 0

    label.text = "after"
    _ = label.textFrame  // A layout query can prepare a frame before it is displayed.
    #expect(input.selectedTextRange.flatMap { input.text(in: $0) } == "before")
    #expect(recorder.textDidChangeCount == 0)
    label.layer.display()
    if asynchronously {
      #expect(recorder.textDidChangeCount == 0)
      for _ in 0..<500 where recorder.textDidChangeCount == 0 {
        try await Task.sleep(for: .milliseconds(10))
      }
    }

    #expect(recorder.textWillChangeCount == 1)
    #expect(recorder.textDidChangeCount == 1)
    #expect(recorder.selectionWillChangeCount == 1)
    #expect(recorder.selectionDidChangeCount == 1)
    #expect(input.selectedTextRange == nil)
  }

  @Test(arguments: [false, true], [false, true])
  func enablingSelectionAfterDisplayCapturesVisibleText(link: Bool, release: Bool) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 80))
    label.releasesTextFrameAfterRendering = release
    label.attributedText = NSAttributedString(
      string: "visible", attributes: link ? [.link: "link"] : [:])
    label.layer.display()
    label.isSelectable = true
    label.text = "replacement"
    _ = label.textFrame

    let input: any UITextInput = label
    let visible = try #require(documentRange(for: input))
    #expect(input.text(in: visible) == "visible")
    label.layer.display()
    let updated = try #require(documentRange(for: input))
    #expect(input.text(in: updated) == "replacement")
  }

  @Test(arguments: [false, true])
  func redrawDuringTextChange(duringWillChange: Bool) throws {
    let label = label(with: "first", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let recorder = TextInputDelegateRecorder()
    var texts = [String]()
    func record(_ input: any UITextInput, willChange: Bool) {
      texts.append(documentRange(for: input).flatMap { input.text(in: $0) } ?? "")
      if willChange == duringWillChange && texts.count <= 2 {
        label.text = "third"
        label.layer.display()
        label.text = "pending"
        _ = label.textFrame
      }
    }
    recorder.onTextWillChange = { record($0, willChange: true) }
    recorder.onTextDidChange = { record($0, willChange: false) }
    input.inputDelegate = recorder
    input.selectedTextRange = documentRange(for: input)
    label.text = "second"
    label.layer.display()

    #expect(texts == ["first", "second", "second", "third"])
    let visible = try #require(documentRange(for: input))
    #expect(input.text(in: visible) == "third")
    #expect(input.selectedTextRange == nil)
  }

  @Test
  func redrawDuringSelectionWillChange() throws {
    let label = label(with: "first", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let recorder = TextInputDelegateRecorder()
    recorder.onSelectionWillChange = {
      recorder.onSelectionWillChange = nil
      label.text = "new"
      label.layer.display()
    }
    input.inputDelegate = recorder
    input.selectedTextRange = documentRange(for: input)

    let visible = try #require(documentRange(for: input))
    #expect(input.text(in: visible) == "new")
    #expect(input.selectedTextRange == nil)
    #expect(recorder.selectionWillChangeCount == recorder.selectionDidChangeCount)
  }

  @Test
  func `Visible document publication is stable during delegate callbacks`() throws {
    let label = label(with: "before", size: CGSize(width: 200, height: 50))
    let input: any UITextInput = label
    let recorder = TextInputDelegateRecorder()
    var lengthsDuringWillChange: [Int] = []
    var lengthsDuringDidChange: [Int] = []
    var hadSelectionDuringWillChange: [Bool] = []
    var hadSelectionDuringDidChange: [Bool] = []
    recorder.onTextWillChange = { changedInput in
      lengthsDuringWillChange.append(
        changedInput.offset(
          from: changedInput.beginningOfDocument,
          to: changedInput.endOfDocument))
      hadSelectionDuringWillChange.append(changedInput.selectedTextRange != nil)
    }
    recorder.onTextDidChange = { changedInput in
      lengthsDuringDidChange.append(
        changedInput.offset(
          from: changedInput.beginningOfDocument,
          to: changedInput.endOfDocument))
      hadSelectionDuringDidChange.append(changedInput.selectedTextRange != nil)
    }
    input.inputDelegate = recorder
    input.selectedTextRange = documentRange(for: input)
    recorder.selectionWillChangeCount = 0
    recorder.selectionDidChangeCount = 0

    label.text = "after"
    label.layer.display()

    #expect(recorder.textWillChangeCount == 1)
    #expect(recorder.textDidChangeCount == 1)
    #expect(recorder.selectionWillChangeCount == 1)
    #expect(recorder.selectionDidChangeCount == 1)
    #expect(lengthsDuringWillChange == [6])
    #expect(lengthsDuringDidChange == [5])
    #expect(hadSelectionDuringWillChange == [true])
    #expect(hadSelectionDuringDidChange == [false])
    #expect(input.selectedTextRange == nil)

    let truncatingLabel = self.label(
      with: "abcdefghijklmnopqrst",
      size: CGSize(width: 62, height: 50))
    let truncatingInput: any UITextInput = truncatingLabel
    let truncationRecorder = TextInputDelegateRecorder()
    truncatingInput.inputDelegate = truncationRecorder
    truncatingLabel.maximumNumberOfLines = 1
    truncatingLabel.lastLineTruncationMode = .end
    truncatingLabel.layer.display()

    #expect(truncationRecorder.textWillChangeCount == 1)
    #expect(truncationRecorder.textDidChangeCount == 1)
    #expect(
      truncatingInput.offset(
        from: truncatingInput.beginningOfDocument,
        to: truncatingInput.endOfDocument) < truncatingLabel.text.utf16.count)
  }

  @Test
  func `Published document keeps text and caret geometry coherent during callbacks`() throws {
    let font = UIFont.systemFont(ofSize: 20)
    let label = label(
      with: NSAttributedString(string: "iiii", attributes: [.font: font]),
      size: CGSize(width: 400, height: 100))
    let input: any UITextInput = label
    let oldEnd = input.endOfDocument
    let oldCaret = input.caretRect(for: oldEnd)
    let probePoint = CGPoint(x: 30, y: 10)
    let oldRange = try #require(documentRange(for: input))
    let oldSelectionRects = input.selectionRects(for: oldRange).map(\.rect)
    let oldClosestPosition = try #require(input.closestPosition(to: probePoint))
    let oldClosestOffset = input.offset(from: input.beginningOfDocument, to: oldClosestPosition)
    let oldHitRange = try #require(input.characterRange(at: probePoint))
    let oldHitOffset = input.offset(from: input.beginningOfDocument, to: oldHitRange.start)
    let recorder = TextInputDelegateRecorder()
    var textDuringWillChange: String?
    var textDuringDidChange: String?
    var caretDuringWillChange: CGRect?
    var caretDuringDidChange: CGRect?
    var selectionRectsDuringWillChange: [CGRect]?
    var selectionRectsDuringDidChange: [CGRect]?
    var closestOffsetDuringWillChange: Int?
    var closestOffsetDuringDidChange: Int?
    var hitOffsetDuringWillChange: Int?
    var hitOffsetDuringDidChange: Int?
    recorder.onTextWillChange = { changedInput in
      let range = changedInput.textRange(
        from: changedInput.beginningOfDocument,
        to: changedInput.endOfDocument)
      textDuringWillChange = range.flatMap { changedInput.text(in: $0) }
      caretDuringWillChange = changedInput.caretRect(for: changedInput.endOfDocument)
      selectionRectsDuringWillChange = range.map {
        changedInput.selectionRects(for: $0).map(\.rect)
      }
      closestOffsetDuringWillChange = changedInput.closestPosition(to: probePoint).map {
        changedInput.offset(from: changedInput.beginningOfDocument, to: $0)
      }
      hitOffsetDuringWillChange = changedInput.characterRange(at: probePoint).map {
        changedInput.offset(from: changedInput.beginningOfDocument, to: $0.start)
      }
    }
    recorder.onTextDidChange = { changedInput in
      let range = changedInput.textRange(
        from: changedInput.beginningOfDocument,
        to: changedInput.endOfDocument)
      textDuringDidChange = range.flatMap { changedInput.text(in: $0) }
      caretDuringDidChange = changedInput.caretRect(for: changedInput.endOfDocument)
      selectionRectsDuringDidChange = range.map {
        changedInput.selectionRects(for: $0).map(\.rect)
      }
      closestOffsetDuringDidChange = changedInput.closestPosition(to: probePoint).map {
        changedInput.offset(from: changedInput.beginningOfDocument, to: $0)
      }
      hitOffsetDuringDidChange = changedInput.characterRange(at: probePoint).map {
        changedInput.offset(from: changedInput.beginningOfDocument, to: $0.start)
      }
    }
    input.inputDelegate = recorder

    label.contentInsets = UIEdgeInsets(top: 5, left: 23, bottom: 0, right: 0)
    label.attributedText = NSAttributedString(string: "WWWW", attributes: [.font: font])
    label.layer.display()

    let newCaret = input.caretRect(for: input.endOfDocument)
    let newRange = try #require(documentRange(for: input))
    let newSelectionRects = input.selectionRects(for: newRange).map(\.rect)
    let newClosestPosition = try #require(input.closestPosition(to: probePoint))
    let newClosestOffset = input.offset(from: input.beginningOfDocument, to: newClosestPosition)
    let newHitRange = try #require(input.characterRange(at: probePoint))
    let newHitOffset = input.offset(from: input.beginningOfDocument, to: newHitRange.start)
    #expect(recorder.textWillChangeCount == 1)
    #expect(recorder.textDidChangeCount == 1)
    #expect(textDuringWillChange == "iiii")
    #expect(textDuringDidChange == "WWWW")
    #expect(caretDuringWillChange == oldCaret)
    #expect(caretDuringDidChange == newCaret)
    #expect(selectionRectsDuringWillChange == oldSelectionRects)
    #expect(selectionRectsDuringDidChange == newSelectionRects)
    #expect(closestOffsetDuringWillChange == oldClosestOffset)
    #expect(closestOffsetDuringDidChange == newClosestOffset)
    #expect(hitOffsetDuringWillChange == oldHitOffset)
    #expect(hitOffsetDuringDidChange == newHitOffset)
    #expect(newCaret.midX > oldCaret.midX + 20)
  }

  @Test
  func movingDisplayedTextMovesSelectionWithoutTextNotifications() throws {
    let label = label(with: "move", size: CGSize(width: 150, height: 50))
    label.verticalAlignment = .center
    label.layer.display()
    let input: any UITextInput = label
    input.selectedTextRange = documentRange(for: input)
    let selection = try #require(input.selectedTextRange)
    let before = input.firstRect(for: selection)
    let origin = label.textFrame.origin
    let recorder = TextInputDelegateRecorder()
    input.inputDelegate = recorder

    label.bounds.size.height += 100
    let dy = label.textFrame.origin.y - origin.y
    try #require(dy > 0)
    #expect(abs(input.firstRect(for: selection).minY - before.minY - dy) < 0.001)
    #expect(input.selectedTextRange == selection)
    #expect(recorder.textDidChangeCount == 0)
    #expect(recorder.selectionDidChangeCount == 0)
  }

  @Test
  func `Published document keeps an old endpoint valid while text shrinks`() throws {
    let font = UIFont.systemFont(ofSize: 20)
    let label = label(
      with: NSAttributedString(string: "abcdef", attributes: [.font: font]),
      size: CGSize(width: 400, height: 100))
    let input: any UITextInput = label
    let oldEnd = try #require(input.closestPosition(to: CGPoint(x: 399, y: 10)))
    #expect(input.offset(from: input.beginningOfDocument, to: oldEnd) == 6)
    let oldCaret = input.caretRect(for: oldEnd)
    let recorder = TextInputDelegateRecorder()
    var textDuringWillChange: String?
    var caretDuringWillChange: CGRect?
    recorder.onTextWillChange = { changedInput in
      let range = changedInput.textRange(
        from: changedInput.beginningOfDocument,
        to: changedInput.endOfDocument)
      textDuringWillChange = range.flatMap { changedInput.text(in: $0) }
      caretDuringWillChange = changedInput.caretRect(for: oldEnd)
    }
    input.inputDelegate = recorder

    label.attributedText = NSAttributedString(string: "a", attributes: [.font: font])
    label.layer.display()

    #expect(recorder.textWillChangeCount == 1)
    #expect(recorder.textDidChangeCount == 1)
    #expect(textDuringWillChange == "abcdef")
    #expect(caretDuringWillChange == oldCaret)
    #expect(input.caretRect(for: oldEnd) == .zero)
  }

  @Test
  func `Links retain text interaction precedence`() throws {
    let text = NSMutableAttributedString(
      string: "link plain text",
      attributes: [.font: UIFont.systemFont(ofSize: 18)])
    text.addAttribute(
      .link,
      value: URL(string: "https://example.com")!,
      range: NSRange(location: 0, length: 4))
    let label = label(
      with: text,
      size: CGSize(width: 250, height: 50))
    let interaction = label.textInteraction
    let delegate = try #require(interaction.delegate)
    let interactionShouldBegin = try #require(delegate.interactionShouldBegin)
    let linkPoint = try #require(
      point(in: label, range: NSRange(location: 0, length: 4)))
    let plainTextPoint = try #require(
      point(in: label, range: NSRange(location: 5, length: 5)))
    #expect(!interactionShouldBegin(interaction, linkPoint))
    #expect(interactionShouldBegin(interaction, plainTextPoint))
  }

  @Test
  func `Context menu interaction is installed only for a capable delegate`() throws {
    let text = NSMutableAttributedString(
      string: "link plain text",
      attributes: [.font: UIFont.systemFont(ofSize: 18)])
    text.addAttribute(
      .link,
      value: URL(string: "https://example.com")!,
      range: NSRange(location: 0, length: 4))
    let label = label(
      with: text,
      size: CGSize(width: 250, height: 50))

    label.layer.display()
    #expect(installedContextMenuInteraction(in: label) == nil)

    let recorder = ContextMenuDelegateRecorder()
    label.delegate = recorder
    let interaction = try #require(installedContextMenuInteraction(in: label))
    #expect(interaction.view === label)
    #expect(interaction.delegate === label)
  }

  @Test
  func endingALinkMenuClearsOnlyItsOwnSelection() throws {
    let label = label(
      with: NSAttributedString(string: "link", attributes: [.link: "https://example.com"]),
      size: CGSize(width: 200, height: 50))
    let delegate = ContextMenuDelegateRecorder()
    label.delegate = delegate
    let menu = label.contextMenuInteraction
    let bounds = label.links[0].bounds
    let point = CGPoint(x: bounds.midX, y: bounds.midY)
    func begin() throws -> UIContextMenuConfiguration {
      delegate.configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
      return try #require(label.contextMenuInteraction(menu, configurationForMenuAtLocation: point))
    }
    let first = try begin()
    let second = try begin()
    label.contextMenuInteraction(menu, willEndFor: first, animator: nil)
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == "link")
    label.contextMenuInteraction(menu, willEndFor: second, animator: nil)
    #expect(label.selectedTextRange == nil)

    let third = try begin()
    let end = try #require(label.position(from: label.beginningOfDocument, offset: 2))
    let manual = try #require(label.textRange(from: label.beginningOfDocument, to: end))
    label.selectedTextRange = manual
    label.contextMenuInteraction(menu, willEndFor: third, animator: nil)
    #expect(label.selectedTextRange == manual)

    let fourth = try begin()
    label.contextMenuInteraction(menu, willEndFor: fourth, animator: nil)
    #expect(label.selectedTextRange == manual)
  }

  @Test
  func endingALinkMenuClearsItsAutomaticallyClippedSelection() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 110, height: 60))
    let delegate = ContextMenuDelegateRecorder()
    delegate.configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
    label.delegate = delegate
    label.maximumNumberOfLines = 1
    let font = UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)
    let text = NSAttributedString(string: "01234567890123456789", attributes: [.font: font, .link: "link"])
    label.truncationToken = NSAttributedString(string: "...", attributes: [.font: font, .link: "more"])
    label.attributedText = text
    let displayed = label.textFrame.truncatedAttributedString.string
    try #require(displayed.hasSuffix("..."))

    // Start with the same visible string, but with the dots inside the main link.
    label.bounds.size.width = 380
    label.attributedText = NSAttributedString(string: displayed, attributes: [.font: font, .link: "link"])
    label.layer.display()
    let menu = label.contextMenuInteraction
    let bounds = label.links[0].bounds
    let configuration = try #require(label.contextMenuInteraction(
      menu, configurationForMenuAtLocation: CGPoint(x: bounds.midX, y: bounds.midY)))
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == displayed)

    label.bounds.size.width = 110
    label.attributedText = text
    label.layer.display()
    #expect(label.textFrame.truncatedAttributedString.string == displayed)
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == String(displayed.dropLast(3)))
    label.contextMenuInteraction(menu, willEndFor: configuration, animator: nil)
    #expect(label.selectedTextRange == nil)
  }

  @Test(arguments: [false, true], [false, true])
  func attachingAMenuDelegateUsesOnlyDisplayedLinks(releaseFrame: Bool, reattach: Bool) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 240, height: 60))
    let delegate = ContextMenuDelegateRecorder()
    delegate.configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
    if reattach { label.delegate = delegate }
    label.releasesTextFrameAfterRendering = releaseFrame
    let font = UIFont.systemFont(ofSize: 20)
    func linked(_ text: String) -> NSAttributedString {
      NSAttributedString(string: text, attributes: [.font: font, .link: text])
    }
    label.attributedText = linked("Old")
    label.layer.display()
    let bounds = label.links[0].bounds
    let point = CGPoint(x: bounds.minX + 3, y: bounds.midY)
    label.delegate = nil
    label.attributedText = linked("New")
    try #require(label.links[0].linkAttribute as? String == "New")
    label.delegate = delegate
    let menu = try #require(installedContextMenuInteraction(in: label))
    let configuration = try #require(label.contextMenuInteraction(menu, configurationForMenuAtLocation: point))
    #expect(delegate.lastLink?.linkAttribute as? String == "Old")
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == (releaseFrame ? nil : "Old"))
    label.contextMenuInteraction(menu, willEndFor: configuration, animator: nil)

    label.attributedText = NSAttributedString(string: "Plain", attributes: [.font: font])
    label.layer.display()
    label.attributedText = linked("New")
    try #require(label.links.count == 1)
    #expect(label.contextMenuInteraction(menu, configurationForMenuAtLocation: point) == nil)
    #expect(delegate.callCount == 1)

    label.layer.display()
    let next = try #require(label.contextMenuInteraction(menu, configurationForMenuAtLocation: point))
    #expect(delegate.lastLink?.linkAttribute as? String == "New")
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == "New")
    label.contextMenuInteraction(menu, willEndFor: next, animator: nil)
    #expect(label.selectedTextRange == nil)
  }

  @Test(.requiresWindow, arguments: [false, true])
  func menuPreviewsUseTheDisplayedLinkUntilRedraw(selectable: Bool) throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 240, height: 70))
    let label = STULabel(frame: window.bounds)
    window.addSubview(label)
    defer { label.removeFromSuperview() }
    label.verticalAlignment = .center
    label.isSelectable = selectable
    let delegate = ContextMenuDelegateRecorder()
    delegate.configuration = UIContextMenuConfiguration(
      identifier: "custom ID" as NSString, previewProvider: nil, actionProvider: nil)
    label.delegate = delegate
    label.attributedText = NSAttributedString(
      string: "Open", attributes: [.link: "https://example.com", .font: UIFont.systemFont(ofSize: 18)])
    label.layer.display()
    let menu = label.contextMenuInteraction
    let original = label.links[0].bounds
    let first = try #require(label.contextMenuInteraction(
      menu, configurationForMenuAtLocation: CGPoint(x: original.midX, y: original.midY)))
    label.bounds.size.height += 40
    let bounds = label.links[0].bounds
    let center = CGPoint(x: bounds.midX, y: bounds.midY)
    let dismissal = try #require(label.contextMenuInteraction(
      menu, configuration: first, dismissalPreviewForItemWithIdentifier: first.identifier))
    #expect(center.y > original.midY)
    #expect(dismissal.target.center == center)
    label.contextMenuInteraction(menu, willEndFor: first, animator: nil)
    #expect(label.interactions.contains { $0 is UITextInteraction } == selectable)

    label.text = "next"
    try #require(label.links.count == 0)
    // Changing delegates must not publish the pending layout.
    let nextDelegate = ContextMenuDelegateRecorder()
    nextDelegate.configuration = delegate.configuration
    label.delegate = nextDelegate
    let configuration = try #require(label.contextMenuInteraction(menu, configurationForMenuAtLocation: center))
    #expect(configuration === nextDelegate.configuration)
    let preview = try #require(label.contextMenuInteraction(
      menu, configuration: configuration, highlightPreviewForItemWithIdentifier: configuration.identifier))
    #expect(preview.target.container === label)
    #expect(preview.target.center == center)
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == "Open")

    label.layer.display()
    #expect(label.contextMenuInteraction(
      menu, configuration: configuration, dismissalPreviewForItemWithIdentifier: configuration.identifier) == nil)
    #expect(label.selectedTextRange == nil)
    #expect(label.contextMenuInteraction(menu, configurationForMenuAtLocation: center) == nil)
    #expect(nextDelegate.callCount == 1)
  }

  @Test
  func `Link context menu interaction installation and delegate forwarding`() throws {
    let text = NSMutableAttributedString(
      string: "link plain text",
      attributes: [.font: UIFont.systemFont(ofSize: 18)])
    text.addAttribute(
      .link,
      value: URL(string: "https://example.com")!,
      range: NSRange(location: 0, length: 4))
    let label = label(
      with: text,
      size: CGSize(width: 250, height: 50))
    let interaction = label.contextMenuInteraction
    #expect(label.interactions.contains { $0 === interaction })
    #expect(interaction.view === label)
    #expect(interaction.delegate === label)

    let linkPoint = try #require(
      point(in: label, range: NSRange(location: 0, length: 4)))
    #expect(
      label.contextMenuInteraction(
        interaction,
        configurationForMenuAtLocation: linkPoint) == nil)

    let recorder = ContextMenuDelegateRecorder()
    let configuration = UIContextMenuConfiguration(
      identifier: nil,
      previewProvider: nil,
      actionProvider: nil)
    recorder.configuration = configuration
    label.delegate = recorder

    #expect(
      label.contextMenuInteraction(
        interaction,
        configurationForMenuAtLocation: linkPoint) === configuration)
    #expect(recorder.callCount == 1)
    #expect(recorder.lastLabel === label)
    #expect(recorder.lastLink === label.links[0])
    #expect(recorder.lastLocation == linkPoint)

    // Relayout can prepare new link geometry while UIKit is still interacting with the old display.
    label.attributedText = NSAttributedString(string: "replacement")
    try #require(label.links.count == 0)
    let shouldBegin = try #require(label.textInteraction.delegate?.interactionShouldBegin)
    #expect(!shouldBegin(label.textInteraction, linkPoint))
    #expect(label.contextMenuInteraction(interaction, configurationForMenuAtLocation: linkPoint) === configuration)
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == "link")
    label.layer.display()
    #expect(shouldBegin(label.textInteraction, linkPoint))
    #expect(label.contextMenuInteraction(interaction, configurationForMenuAtLocation: linkPoint) == nil)
    #expect(label.selectedTextRange == nil)

    label.attributedText = text
    label.layer.display()
    #expect(
      label.contextMenuInteraction(
        interaction,
        configurationForMenuAtLocation: CGPoint(x: -100, y: -100)) == nil)
    #expect(recorder.callCount == 2)

    recorder.configuration = nil
    #expect(
      label.contextMenuInteraction(
        interaction,
        configurationForMenuAtLocation: linkPoint) == nil)
    #expect(recorder.callCount == 3)

    label.delegate = nil
    #expect(
      label.contextMenuInteraction(
        interaction,
        configurationForMenuAtLocation: linkPoint) == nil)
    #expect(recorder.callCount == 3)
  }

  @Test(arguments: [false, true])
  func regionalIndicatorCaretsPreserveGeometryAcrossLines(reverse: Bool) throws {
    let font = UIFont.systemFont(ofSize: 24)
    let flag = "🇦🇺"
    let singleFlag = NSAttributedString(string: flag, attributes: [.font: font])
    let flagWidth = CGFloat(CTLineGetTypographicBounds(
      CTLineCreateWithAttributedString(singleFlag), nil, nil, nil))
    let text = NSAttributedString(
      string: String(repeating: flag, count: 600), attributes: [.font: font])
    let label = label(with: text, size: CGSize(width: 7 * flagWidth + 0.1, height: 30_000))
    let input: any UITextInput = label
    let frame = label.textFrame
    let lines = Array(frame.textFrame.lines)
    try #require(lines.count > 1)
    #expect(input.offset(from: input.beginningOfDocument, to: input.endOfDocument) == text.length)

    for line in reverse ? Array(lines.reversed()) : lines {
      let range = line.rangeInTruncatedString
      try #require(range.location % flag.utf16.count == 0)
      try #require(range.length % flag.utf16.count == 0)
      var offsets = Array(stride(from: 0, to: range.length, by: flag.utf16.count))
      if reverse { offsets.reverse() }
      for offset in offsets {
        let start = try #require(input.position(
          from: input.beginningOfDocument, offset: range.location + offset))
        let end = try #require(input.position(from: start, offset: flag.utf16.count))
        let flagRange = try #require(input.textRange(from: start, to: end))
        let left = try #require(input.position(within: flagRange, farthestIn: .left))
        let right = try #require(input.position(within: flagRange, farthestIn: .right))
        let expectedLeft = frame.origin.x + line.baselineOrigin.x
          + CGFloat(offset / flag.utf16.count) * flagWidth
        #expect(abs(input.caretRect(for: left).midX - expectedLeft) < 0.01)
        #expect(abs(input.caretRect(for: right).midX - expectedLeft - flagWidth) < 0.01)
      }
    }
  }

  @Test(arguments: ["لا", "لإ", "الله"])
  func arabicLigaturesPreserveLogicalCaretTraversal(text: String) throws {
    let label = label(
      with: NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 24)]),
      size: CGSize(width: 300, height: 80))
    let input: any UITextInput = label
    let beginning = input.beginningOfDocument
    let end = input.endOfDocument
    #expect(input.caretRect(for: beginning).midX > input.caretRect(for: end).midX)

    for direction in [UITextLayoutDirection.left, .right] {
      var position = direction == .left ? beginning : end
      let expectedOffsets = direction == .left
        ? Array(0...text.utf16.count)
        : Array((0...text.utf16.count).reversed())
      for (step, expectedOffset) in expectedOffsets.enumerated() {
        if step > 0 {
          let previousX = input.caretRect(for: position).midX
          position = try #require(input.position(from: position, in: direction, offset: 1))
          let nextX = input.caretRect(for: position).midX
          #expect(direction == .left ? nextX < previousX : nextX > previousX)
        }
        #expect(input.offset(from: beginning, to: position) == expectedOffset)
      }
      #expect(input.position(from: position, in: direction, offset: 1) == nil)
    }
  }

  @Test(arguments: ["لا \u{200D}abc", "يّ\u{200D}abc", "abc אבג\u{200D}"])
  func zeroWidthJoinersAtBidiBoundariesDoNotExpandHitAreas(_ text: String) throws {
    let label = label(with: text, size: CGSize(width: 240, height: 60))
    let input: any UITextInput = label
    let frame = label.textFrame
    let bounds = input.firstRect(for: try #require(documentRange(for: input)))
    // Exercise the same cached path UIKit takes when dragging a selection.
    _ = input.caretRect(for: input.beginningOfDocument)
    for x in stride(from: bounds.minX + 0.5, to: bounds.maxX, by: 2) {
      let point = CGPoint(x: x, y: bounds.midY)
      let cluster = frame.rangeOfGraphemeCluster(closestTo: point, ignoringTrailingWhitespace: true)
      let hit = try #require(input.characterRange(at: point))
      let range = NSRange(
        location: input.offset(from: input.beginningOfDocument, to: hit.start),
        length: input.offset(from: hit.start, to: hit.end))
      #expect(range == cluster.range.rangeInTruncatedString)
    }
  }

  @Test
  func arabicLigatureHitTestingAndSelectionFollowVisualOrder() throws {
    let label = label(
      with: NSAttributedString(string: "لا", attributes: [.font: UIFont.systemFont(ofSize: 24)]),
      size: CGSize(width: 300, height: 80))
    let input: any UITextInput = label
    let document = try #require(documentRange(for: input))
    let bounds = input.firstRect(for: document)
    try #require(bounds.width > 0)
    for (fraction, character) in [(CGFloat(0.25), "ا"), (CGFloat(0.75), "ل")] {
      let point = CGPoint(x: bounds.minX + fraction * bounds.width, y: bounds.midY)
      let range = try #require(input.characterRange(at: point))
      #expect(input.text(in: range) == character)
      let selection = input.firstRect(for: range)
      #expect(fraction < 0.5 ? selection.midX < bounds.midX : selection.midX > bounds.midX)
    }
  }

  @Test(arguments: [false, true])
  func menuOnlyLabelsReleaseTheDisplayedFrame(disableSelectionFirst: Bool) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 240, height: 60))
    let delegate = ContextMenuDelegateRecorder()
    delegate.configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
    label.delegate = delegate
    label.isSelectable = true
    label.attributedText = NSAttributedString(string: "Link", attributes: [.link: "link"])
    weak var displayedFrame: STUTextFrame?
    autoreleasepool {
      label.layer.display()
      displayedFrame = label.textFrame.textFrame
      if disableSelectionFirst { label.isSelectable = false }
      label.releasesTextFrameAfterRendering = true
      if !disableSelectionFirst { label.isSelectable = false }
    }
    #expect(displayedFrame == nil)
    let bounds = label.links[0].bounds
    let menu = label.contextMenuInteraction
    let configuration = try #require(label.contextMenuInteraction(
      menu, configurationForMenuAtLocation: CGPoint(x: bounds.midX, y: bounds.midY)))
    #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == "Link")
    label.contextMenuInteraction(menu, willEndFor: configuration, animator: nil)
    #expect(label.selectedTextRange == nil)
  }

  @Test(arguments: [false, true])
  func disabledSelectionHonorsTextFrameReleaseAcrossRedraws(transientSelection: Bool) {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 80))
    label.font = .systemFont(ofSize: 24)
    label.text = "Release inactive selection layout"

    weak var selectedFrame: STUTextFrame?
    autoreleasepool {
      label.isSelectable = true
      label.layer.display()
      selectedFrame = label.textFrame.textFrame
      let input: any UITextInput = label
      input.selectedTextRange = input.textRange(
        from: input.beginningOfDocument, to: input.endOfDocument)
      label.isSelectable = false
      label.releasesTextFrameAfterRendering = true
    }
    #expect(selectedFrame == nil)

    weak var redrawnFrame: STUTextFrame?
    autoreleasepool {
      if transientSelection {
        // Link menus may temporarily select text while ordinary selection is disabled.
        let input: any UITextInput = label
        input.selectedTextRange = input.textRange(
          from: input.beginningOfDocument, to: input.endOfDocument)
      }
      label.text = "Redrawn with selection still disabled"
      label.layer.display()
      #expect(!label.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil))
      redrawnFrame = label.textFrame.textFrame
      // Release the frame recreated by the explicit layout query above.
      label.releasesTextFrameAfterRendering = true
    }
    #expect(redrawnFrame == nil)
  }

  @Test
  func `Accessibility element does not retain label`() {
    weak var weakLabel: STULabel?
    autoreleasepool {
      let label = STULabel(frame: CGRect(x: 0, y: 0, width: 200, height: 50))
      label.text = "Accessible text"
      #expect(!label.accessibilityElements.isEmpty)
      weakLabel = label
    }
    #expect(weakLabel == nil)
  }
}
