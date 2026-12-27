// Copyright 2018 Stephan Tolksdorf

@preconcurrency import CoreText
import Foundation
import STULabelSwift
import Testing

private func createTypesetter(_ string: NSAttributedString) -> CTTypesetter {
  let ts = CTTypesetterCreateWithAttributedStringAndOptions(
    string, [kCTTypesetterOptionAllowUnboundedLayout: true] as CFDictionary)
  return ts!
}

nonisolated private final class DerivedShapedString: STUShapedString {
  let marker: Int
  init(_ text: NSAttributedString, marker: Int) {
    self.marker = marker
    super.init(text, defaultBaseWritingDirection: .leftToRight, cancellationFlag: nil)!
  }
}

struct ShapedStringTests {
  @Test
  func initializerPreservesShapedStringSubclass() {
    let text = NSAttributedString(string: "abc")
    let shaped = DerivedShapedString(text, marker: 37)
    #expect(shaped.marker == 37)
    #expect(shaped.attributedString.string == text.string)
  }

  @MainActor
  @Test
  func clippingTriesTheExactMinimumScaleWhenTheNextStepLosesAParagraph() {
    let text = NSMutableAttributedString(
      string: "A\n", attributes: [.font: UIFont(name: "HelveticaNeue", size: 18)!])
    text.append(NSAttributedString(string: "A\nA\n", attributes: [.font: UIFont(name: "Georgia", size: 32)!]))
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    func clipped(minimumScale: CGFloat) -> STUTextFrame {
      let options = STUTextFrameOptions {
        $0.minimumTextScaleFactor = minimumScale
        $0.textScaleFactorStepSize = 1.0 / 128
        $0.lastLineTruncationMode = .clip
      }
      return STUTextFrame(shaped, size: CGSize(width: 65, height: 76), displayScale: 2, options: options)
    }
    // A clipped trial at the first whole step above 0.8 cannot establish that all the text fits.
    #expect(clipped(minimumScale: 103.0 / 128).paragraphs.count == 2)
    let frame = clipped(minimumScale: 0.8)
    #expect(frame.textScaleFactor == 0.8)
    #expect(frame.paragraphs.count == 3)
    #expect(frame.truncatedAttributedString.string == text.string)
  }

  @MainActor
  @Test(arguments: ["A\nB", "\nB"], [CGFloat(20), 100])
  func scalingTextWithForcedLineBreakRespectsMaximumLineCount(_ text: String, height: CGFloat) {
    let font = UIFont.systemFont(ofSize: 18)
    let options = STUTextFrameOptions { builder in
      builder.maximumNumberOfLines = 1
      builder.minimumTextScaleFactor = 0.5
    }
    func frame(_ text: String) -> STUTextFrame {
      STUTextFrame(
        STUShapedString(NSAttributedString(string: text, attributes: [.font: font]),
                        defaultBaseWritingDirection: .leftToRight),
        size: CGSize(width: 200, height: height), displayScale: 0, options: options)
    }
    let truncated = frame(text)
    let visibleText = text.prefix(while: { $0 != "\n" }) + "…"
    let reference = frame(String(visibleText))
    #expect(truncated.lines.count == 1)
    #expect(truncated.flags.contains(.isTruncated))
    #expect(truncated.truncatedAttributedString.string == visibleText)
    #expect(abs(truncated.textScaleFactor - reference.textScaleFactor) < 0.0001)
  }

  @MainActor
  @Test(arguments: [STULastLineTruncationMode.end, .clip])
  func scalingPreservesCharactersThatFitBeforeAForcedBreak(_ mode: STULastLineTruncationMode) {
    let font = UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)
    let options = STUTextFrameOptions {
      $0.maximumNumberOfLines = 1
      $0.minimumTextScaleFactor = 0.5
      $0.lastLineTruncationMode = mode
    }
    func frame(_ text: String, width: CGFloat) -> STUTextFrame {
      STUTextFrame(
        STUShapedString(NSAttributedString(string: text, attributes: [.font: font])),
        size: CGSize(width: width, height: 100), displayScale: 2, options: options)
    }
    let visible = mode == .clip ? "AAAA" : "AAAA…"
    let naturalWidth = frame(visible, width: 200).lines[0].width
    for fraction in [CGFloat(0.70), 0.799, 0.81, 0.9, 0.99] {
      let width = naturalWidth * fraction
      let forced = frame("AAAA\nB", width: width)
      let reference = frame(visible, width: width)
      #expect(reference.truncatedAttributedString.string == visible)
      #expect(forced.truncatedAttributedString.string.prefix(while: { !$0.isNewline }) == visible)
      #expect(forced.textScaleFactor == reference.textScaleFactor)
      #expect(forced.lines[0].width <= width + 0.001)
    }
  }

  @MainActor
  @Test
  func scalingWithALineLimitDoesNotDependOnExcessHeight() {
    let text = String(repeating: "Read my article. ", count: 5)
    let font = UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)
    let shaped = STUShapedString(NSAttributedString(string: text, attributes: [.font: font]))
    let options = STUTextFrameOptions {
      $0.maximumNumberOfLines = 3
      $0.minimumTextScaleFactor = 0.5
    }
    func frame(height: CGFloat) -> STUTextFrame {
      STUTextFrame(shaped, size: CGSize(width: 210, height: height), displayScale: 2, options: options)
    }
    let measured = frame(height: 120)
    let unbounded = frame(height: .greatestFiniteMagnitude)
    #expect(measured.lines.count == 3)
    #expect(unbounded.truncatedAttributedString.string == text)
    #expect(unbounded.textScaleFactor == measured.textScaleFactor)
    #expect(unbounded.lines.map(\.rangeInOriginalString) == measured.lines.map(\.rangeInOriginalString))
  }

  @MainActor
  @Test
  func scalingSoftWrappedParagraphsFitsBeforeTruncating() {
    let text = "AAAA AAAA\nAAAA AAAA"
    let frame = STUTextFrame(
      STUShapedString(NSAttributedString(
        string: text, attributes: [.font: UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)]),
        defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 70, height: 100), displayScale: 0,
      options: STUTextFrameOptions { builder in
        builder.maximumNumberOfLines = 2
        builder.minimumTextScaleFactor = 0.5
      })
    #expect(frame.lines.count == 2)
    #expect(!frame.flags.contains(.isTruncated))
    #expect(frame.truncatedAttributedString.string == text)
    #expect(frame.textScaleFactor > 0.5 && frame.textScaleFactor < 1)
  }

  @MainActor
  @Test
  func baselineOffsetDoesNotCarryIntoFollowingFallbackFontRun() throws {
    let font = try #require(UIFont(name: "Helvetica", size: 18))
    let raised = NSAttributedString(string: "A", attributes: [.font: font, .baselineOffset: 20])
    let normal = NSAttributedString(string: "界", attributes: [.font: font])
    let combined = NSMutableAttributedString(attributedString: raised)
    combined.append(normal)
    func frame(_ string: NSAttributedString) -> STUTextFrame {
      STUTextFrame(STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
                   size: CGSize(width: 1000, height: 100), displayScale: 0)
    }
    let raisedFrame = frame(raised)
    let normalFrame = frame(normal)
    let combinedFrame = frame(combined)
    let raisedLine = try #require(raisedFrame.lines.first)
    let normalLine = try #require(normalFrame.lines.first)
    let combinedLine = try #require(combinedFrame.lines.first)
    #expect(abs(combinedLine.ascent - max(raisedLine.ascent, normalLine.ascent)) < 0.0001)
    #expect(abs(combinedLine.descent - max(raisedLine.descent, normalLine.descent)) < 0.0001)
  }

  @MainActor
  @Test(arguments: ["A", "A   ", "A\r\n"])
  func discardedTruncationTokenDoesNotIncreaseLineStringRange(_ text: String) throws {
    let frame = STUTextFrame(
      STUShapedString(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 18)]),
                      defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 1, height: 100), displayScale: 0,
      options: STUTextFrameOptions { builder in
        builder.maximumNumberOfLines = 1
        builder.truncationToken = NSAttributedString(string: "LONG TOKEN")
      })
    #expect(frame.truncatedAttributedString.string == text)
    let line = try #require(frame.lines.first)
    #expect(line.rangeInTruncatedString == NSRange(location: 0, length: 1))
    #expect(line.trailingWhitespaceInTruncatedStringUTF16Length == text.utf16.count - 1)
  }

  @MainActor
  @Test(arguments: [
    "\u{2069}אבג",
    "\u{2069}\u{2069}אבג",
    "\u{2069}\u{2066}abc\u{2069}אבג",
  ])
  func unmatchedDirectionalIsolatesDoNotHideParagraphDirection(_ text: String) {
    let string = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 18)])
    let frame = STUTextFrame(
      STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 1000, height: 100), displayScale: 0)
    #expect(frame.paragraphs[0].baseWritingDirection == .rightToLeft)
  }

  @MainActor
  @Test(arguments: [false, true])
  func hitTestingLongRunsRespectsExactBoundariesAndNegativeAdvances(negativeKern: Bool) throws {
    var attributes: [NSAttributedString.Key: Any] = [.font: UIFont(name: "HelveticaNeue", size: 15.23)!]
    if negativeKern { attributes[.kern] = -6 }
    let text = NSAttributedString(string: String(repeating: "Wi", count: 32), attributes: attributes)
    let line = CTLineCreateWithAttributedString(text)
    let run = try #require((CTLineGetGlyphRuns(line) as? [CTRun])?.first)
    try #require(CTRunGetGlyphCount(run) == text.length)
    var end = 0.0
    let edges = (0..<text.length).map { i in
      end += CTRunGetTypographicBounds(run, CFRange(location: i, length: 1), nil, nil, nil)
      return end
    }
    let frame = STUTextFrame(
      STUShapedString(text, defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 1000, height: 100), displayScale: 0)
    try #require(frame.lines.count == 1)
    for edge in [edges[17], edges[46], edges[58]] {
      for x in [edge.nextDown, edge, edge.nextUp, edge + 1] {
        let expected = edges.firstIndex { x < $0 } ?? (text.length - 1)
        let hit = frame.rangeOfGraphemeCluster(
          closestTo: CGPoint(x: x, y: 8), ignoringTrailingWhitespace: true, frameOrigin: .zero)
        #expect(hit.range.rangeInTruncatedString == NSRange(location: expected, length: 1))
      }
    }
  }

  @MainActor
  @Test
  func hitTestingGlyphThatRepresentsManyGraphemeClusters() throws {
    let text = "abcdefghijklmnopq"
    let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
    let glyph = CTFontGetGlyphWithName(font, "A" as CFString)
    let glyphInfo = try #require(CTGlyphInfoCreateWithGlyph(glyph, font, text as CFString))
    let string = NSAttributedString(
      string: text,
      attributes: [
        .font: font,
        NSAttributedString.Key(kCTGlyphInfoAttributeName as String): glyphInfo,
      ])
    // Require the platform to exercise the oversized glyph-to-string mapping.
    let line = CTLineCreateWithAttributedString(string)
    try #require(CTLineGetGlyphCount(line) == 1)
    let frame = STUTextFrame(
      STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 1000, height: 100), displayScale: 0)
    let bounds = frame.layoutBounds
    let cluster = frame.rangeOfGraphemeCluster(
      closestTo: CGPoint(x: bounds.midX, y: bounds.midY),
      ignoringTrailingWhitespace: true, frameOrigin: .zero)
    #expect(cluster.range == frame.indices)
    #expect(!cluster.bounds.isEmpty)

    let firstCharacter = frame.range(forRangeInOriginalString: NSRange(location: 0, length: 1))
    let imageBounds = frame.imageBounds(frameOrigin: .zero)
    #expect(!imageBounds.isEmpty)
    #expect(frame.imageBounds(for: firstCharacter, frameOrigin: .zero) == imageBounds)
  }

  @MainActor
  @Test
  func untruncatedSubstringCacheIsReleasedWithTextFrame() {
    let shapedString = STUShapedString(
      NSAttributedString(string: "prefix retained substring suffix",
                         attributes: [.font: UIFont.systemFont(ofSize: 18)]),
      defaultBaseWritingDirection: .leftToRight)
    weak var cachedSubstring: NSAttributedString?
    autoreleasepool {
      let frame = STUTextFrame(
        shapedString, stringRange: NSRange(location: 7, length: 18),
        size: CGSize(width: 1000, height: 100), displayScale: 0)
      #expect(!frame.flags.contains(.isTruncated))
      cachedSubstring = frame.truncatedAttributedString
      #expect(cachedSubstring?.string == "retained substring")
      withExtendedLifetime(frame) {
        #expect(cachedSubstring != nil)
      }
    }
    withExtendedLifetime(shapedString) {
      #expect(cachedSubstring == nil)
    }
  }

  @Test
  func `CTTypesetter thread safety`() {
    var random = TypesetterTestRandom(seed: 123)

    for translation in [
      udhr.translationsByLanguageCode["en"]!,
      udhr.translationsByLanguageCode["ar"]!,
      udhr.translationsByLanguageCode["hi"]!,
      udhr.translationsByLanguageCode["zh-Hant"]!,
    ] {
      let attributedString =
        translation.asAttributedString(
          titleAttributes: [.font: UIFont.systemFont(ofSize: 32)],
          bodyAttributes: [
            .font: UIFont(
              name: "HoeflerText-Regular",
              size: 16)!
          ],
          paragraphSeparator: " ")

      let string = attributedString.string
      let indices = Array(string.indices)
      let indexCount = Int32(indices.count)

      struct TestCase {
        let index: Int
        let maxWidth: Double
        let length: Int
        let length2: Int
        let width: Double
        let width2: Double
      }

      let typesetter0 = createTypesetter(attributedString)

      func randomTestCase() -> TestCase {
        let index = indices[random.index(upperBound: indexCount)].utf16Offset(in: string)
        let maxWidth = random.unitInterval() * 1000
        let length = CTTypesetterSuggestLineBreak(typesetter0, index, maxWidth)
        if length < 0 {
          fatalError()
        }
        let length2 = CTTypesetterSuggestClusterBreak(typesetter0, index, maxWidth)
        let line = CTTypesetterCreateLine(typesetter0, CFRangeMake(index, length))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let line2 = CTTypesetterCreateLine(typesetter0, CFRangeMake(index, length2))
        let width2 = CTLineGetTypographicBounds(line2, nil, nil, nil)
        return TestCase(
          index: index, maxWidth: maxWidth, length: length, length2: length2,
          width: width, width2: width2)
      }

      for j in 0..<10 {
        let testCases = (0..<1000).map { _ in randomTestCase() }
        let typesetter = createTypesetter(attributedString)
        DispatchQueue.concurrentPerform(iterations: testCases.count) { @Sendable testCaseIndex in
          let tc = testCases[testCaseIndex]
          let c = (j + testCaseIndex) % 5
          switch c {
          case 0, 1:
            let length = CTTypesetterSuggestLineBreak(typesetter, tc.index, tc.maxWidth)
            #expect(length == tc.length)
            let line = CTTypesetterCreateLine(typesetter, CFRangeMake(tc.index, tc.length))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            #expect(width == tc.width)
            if c == 0 { break }
            fallthrough
          case 2:
            let length2 = CTTypesetterSuggestClusterBreak(typesetter, tc.index, tc.maxWidth)
            #expect(length2 == tc.length2)
            let line = CTTypesetterCreateLine(typesetter, CFRangeMake(tc.index, tc.length2))
            let width2 = CTLineGetTypographicBounds(line, nil, nil, nil)
            #expect(width2 == tc.width2)
          case 3:
            let line = CTTypesetterCreateLine(typesetter, CFRangeMake(tc.index, tc.length))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            #expect(width == tc.width)
          case 4:
            let line = CTTypesetterCreateLine(typesetter, CFRangeMake(tc.index, tc.length2))
            let width2 = CTLineGetTypographicBounds(line, nil, nil, nil)
            #expect(width2 == tc.width2)
          default: break
          }
        }
      }
    }
  }
}

/// A reproducible minstd_rand sequence for the typesetter stress test.
private struct TypesetterTestRandom {
  private var state: Int32
  private static let modulus: Int32 = 2_147_483_647

  init(seed: Int32) {
    precondition(0 <= seed && seed < Self.modulus - 1)
    state = seed + 1
  }

  private mutating func next() -> Int32 {
    state = Int32(Int64(state) * 48_271 % Int64(Self.modulus))
    return state
  }

  mutating func index(upperBound: Int32) -> Int {
    precondition(upperBound > 0)
    let cutoff = Self.modulus % upperBound
    var value = next()
    while value < cutoff {
      value = next()
    }
    return Int(value % upperBound)
  }

  mutating func unitInterval() -> Double {
    let modulus = Double(Self.modulus)
    return Double(next()) / modulus + Double(next()) / (modulus * modulus)
  }
}
