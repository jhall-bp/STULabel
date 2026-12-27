// Copyright 2018 Stephan Tolksdorf

import Foundation
import STULabelSwift
import Testing

@MainActor
struct TextFrameLayoutInfoTests {
  @Test
  func cancelledInitializationLeavesOtherFramesIntact() throws {
    let text = NSAttributedString(string: "first second", attributes: [.font: UIFont.systemFont(ofSize: 18)])
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    let size = CGSize(width: 200, height: 50)
    var flag = STUCancellationFlag()
    let first = try #require(STUTextFrame(shaped, stringRange: NSRange(0..<5), size: size,
                                          displayScale: 2, cancellationFlag: &flag))
    STUCancellationFlagSetCancelled(&flag)
    let cancelled = STUTextFrame(shaped, size: size, displayScale: 2, cancellationFlag: &flag)
    #expect(cancelled == nil)

    let second = STUTextFrame(shaped, stringRange: NSRange(6..<12), size: size, displayScale: 2)
    #expect(first !== second)
    #expect(first.truncatedAttributedString.string == "first")
    #expect(second.truncatedAttributedString.string == "second")
  }

  @Test
  func cancellationDuringScalingDiscardsAnIncompleteTrial() {
    let style = NSMutableParagraphStyle()
    style.hyphenationFactor = 1
    let text = NSAttributedString(
      string: String(repeating: "antidisestablishmentarianism ", count: 18),
      attributes: [.font: UIFont(name: "HelveticaNeue", size: 18)!, .paragraphStyle: style])
    let shaped = STUShapedString(text)
    var flag = STUCancellationFlag()
    withUnsafeMutablePointer(to: &flag) { pointer in
      var pass = 0
      let options = STUTextFrameOptions {
        $0.minimumTextScaleFactor = 0.4
        $0.textScaleFactorStepSize = 1 / 128
        $0.lastLineTruncationMode = .clip
        $0.lastHyphenationLocationInRangeFinder = { _, range in
          // Cancel on the first line after the layouter restarts at a new scale.
          if range.location == 0 {
            pass += 1
            if pass == 2 { STUCancellationFlagSetCancelled(pointer) }
          }
          return STUHyphenationLocation(index: range.location, hyphen: 45, options: [])
        }
      }
      let frame = STUTextFrame(shaped, size: CGSize(width: 85, height: 400),
                               displayScale: 2, options: options, cancellationFlag: pointer)
      #expect(pass == 2)
      #expect(frame == nil)
    }
  }

  @Test
  func pathRectangularityAccountsForPartialAndSeparatedSpans() throws {
    func frame(_ s: String) -> STUTextFrame {
      let text = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: 18)])
      let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
      return STUTextFrame(shaped, size: CGSize(width: 320, height: 200), displayScale: 2)
    }
    for (s, end) in [("A\nSecond sentence", 8), ("abc אבג def", 5)] {
      let f = frame(s)
      let selected = f.range(forRangeInOriginalString: NSRange(0..<end))
      let rects = f.rects(for: selected, frameOrigin: .zero)
      try #require(rects.rectCount == 2)
      let first = rects.rect(at: 0)
      let second = rects.rect(at: 1)
      let outside = CGPoint(x: (first.maxX + second.maxX) / 2, y: first.midY)
      let gap = CGPoint(x: (first.maxX + second.minX) / 2, y: first.midY)
      let point = rects.textLineRange.length == 1 ? gap : outside
      let path = rects.createPath(with: .zero, cornerRadius: 0, extendTextLinesToCommonHorizontalBounds: true,
                                  fillTextLineGaps: true, transform: nil)
      #expect(rects.bounds.contains(point))
      #expect(!path.contains(point))
      #expect(!rects.pathWithTextLinesExtendedToCommonHorizontalBoundsAndFilledTextLineGapsIsRectangular,
              "Unexpected rectangle for \(s)")
      let all = f.rects(for: f.indices, frameOrigin: .zero)
      #expect(all.pathWithTextLinesExtendedToCommonHorizontalBoundsAndFilledTextLineGapsIsRectangular)
    }
  }

  private func expectEqual(
    _ actual: CGFloat, _ expected: CGFloat, accuracyInULP: CGFloat,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(abs(actual - expected) <= accuracyInULP * expected.ulp, sourceLocation: sourceLocation)
  }

  private func expectEqual(
    _ actual: CGFloat, _ expected: CGFloat,
    accuracyInFloat32ULP: CGFloat, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(
      abs(actual - expected) <= accuracyInFloat32ULP * CGFloat(Float32(expected).ulp),
      sourceLocation: sourceLocation)
  }

  private func assertLayoutInfoConsistency(_ tf: STUTextFrame, origin: CGPoint) {
    let info0 = tf.layoutInfo(frameOrigin: origin, displayScale: nil)
    let info1 = tf.layoutInfo(frameOrigin: origin)
    let s: CGFloat = 0.5
    let info2 = tf.layoutInfo(frameOrigin: origin, displayScale: s)

    let tfo = STUTextFrameWithOrigin(tf, origin, displayScale: s)
    let info2b = tfo.layoutInfo
    #expect(info2b.firstBaseline == info2.firstBaseline)
    #expect(info2b.lastBaseline == info2.lastBaseline)

    for info in [info1, info2, info2b] {
      #expect(info0.lineCount == info.lineCount)
      #expect(info0.flags == info.flags)
      #expect(info0.layoutMode == info.layoutMode)
      #expect(info0.consistentAlignment == info.consistentAlignment)
      #expect(info0.textScaleFactor == info.textScaleFactor)
      #expect(info0.size == info.size)
      #expect(info0.minX == info.minX)
      #expect(info0.maxX == info.maxX)
      #expect(info0.firstLineHeight == info.firstLineHeight)
      #expect(info0.firstLineHeightAboveBaseline == info.firstLineHeightAboveBaseline)
      #expect(info0.lastLineHeight == info.lastLineHeight)
      #expect(info0.lastLineHeightBelowBaseline == info.lastLineHeightBelowBaseline)
      #expect(
        info0.lastLineHeightBelowBaselineWithoutSpacing
          == info.lastLineHeightBelowBaselineWithoutSpacing)
      #expect(
        info0.lastLineHeightBelowBaselineWithMinimalSpacing
          == info.lastLineHeightBelowBaselineWithMinimalSpacing)
    }

    #expect(Int(info0.lineCount) == tf.lines.count)
    #expect(info0.flags == tf.flags)
    #expect(info0.layoutMode == tf.layoutMode)
    #expect(info0.consistentAlignment == tf.consistentAlignment)
    #expect(info0.textScaleFactor == tf.textScaleFactor)
    #expect(info0.size == tf.size)
    #expect(CGFloat(info0.firstLineHeight) == tf.firstLineHeight)
    #expect(CGFloat(info0.firstLineHeightAboveBaseline) == tf.firstLineHeightAboveBaseline)
    #expect(CGFloat(info0.lastLineHeight) == tf.lastLineHeight)
    #expect(CGFloat(info0.lastLineHeightBelowBaseline) == tf.lastLineHeightBelowBaseline)
    #expect(
      CGFloat(info0.lastLineHeightBelowBaselineWithoutSpacing)
        == tf.lastLineHeightBelowBaselineWithoutSpacing)
    #expect(
      CGFloat(info0.lastLineHeightBelowBaselineWithMinimalSpacing)
        == tf.lastLineHeightBelowBaselineWithMinimalSpacing)

    #expect(Int(info0.lineCount) == tfo.lines.count)
    #expect(info0.flags == tfo.flags)
    #expect(info0.layoutMode == tfo.layoutMode)
    #expect(info0.consistentAlignment == tfo.consistentAlignment)
    #expect(info0.textScaleFactor == tfo.textScaleFactor)
    #expect(info0.size == tf.size)
    #expect(CGFloat(info0.firstLineHeight) == tfo.firstLineHeight)
    #expect(CGFloat(info0.firstLineHeightAboveBaseline) == tfo.firstLineHeightAboveBaseline)
    #expect(CGFloat(info0.lastLineHeight) == tfo.lastLineHeight)
    #expect(CGFloat(info0.lastLineHeightBelowBaseline) == tfo.lastLineHeightBelowBaseline)
    #expect(
      CGFloat(info0.lastLineHeightBelowBaselineWithoutSpacing)
        == tfo.lastLineHeightBelowBaselineWithoutSpacing)
    #expect(
      CGFloat(info0.lastLineHeightBelowBaselineWithMinimalSpacing)
        == tfo.lastLineHeightBelowBaselineWithMinimalSpacing)

    #expect(
      CGFloat(info0.firstBaseline) == tf.firstBaseline(frameOriginY: origin.y, displayScale: nil))
    #expect(
      CGFloat(info0.lastBaseline) == tf.lastBaseline(frameOriginY: origin.y, displayScale: nil))
    #expect(CGFloat(info1.firstBaseline) == tf.firstBaseline(frameOriginY: origin.y))
    #expect(CGFloat(info1.lastBaseline) == tf.lastBaseline(frameOriginY: origin.y))
    #expect(
      CGFloat(info2.firstBaseline) == tf.firstBaseline(frameOriginY: origin.y, displayScale: s))
    #expect(CGFloat(info2.lastBaseline) == tf.lastBaseline(frameOriginY: origin.y, displayScale: s))

    if !tf.lines.isEmpty {
      let firstLine = tf.lines.first!
      let lastLine = tf.lines.last!
      #expect(
        tf.firstBaseline(frameOriginY: origin.y, displayScale: nil)
          == firstLine.baselineOrigin(textFrameOrigin: origin, displayScale: nil).y)
      #expect(
        tf.firstBaseline(frameOriginY: origin.y, displayScale: s)
          == firstLine.baselineOrigin(textFrameOrigin: origin, displayScale: s).y)

      #expect(
        tf.lastBaseline(frameOriginY: origin.y, displayScale: nil)
          == lastLine.baselineOrigin(textFrameOrigin: origin, displayScale: nil).y)
      #expect(
        tf.lastBaseline(frameOriginY: origin.y, displayScale: s)
          == lastLine.baselineOrigin(textFrameOrigin: origin, displayScale: s).y)

      if tf.lines.count == 1 {
        #expect(tf.firstBaseline == tf.lastBaseline)
        #expect(tf.firstLineHeight == tf.lastLineHeight)
      }
    }

    #expect(tf.firstBaseline == tf.firstBaseline(frameOriginY: 0, displayScale: nil))
    #expect(tf.lastBaseline == tf.lastBaseline(frameOriginY: 0, displayScale: nil))

    for line in tf.lines {
      #expect(line.baselineOrigin == line.baselineOrigin(textFrameOrigin: .zero, displayScale: nil))

      #expect(
        line.typographicBounds == line.typographicBounds(textFrameOrigin: .zero, displayScale: nil))

      let bo = line.baselineOrigin(textFrameOrigin: .zero, displayScale: nil)
      let width = line.width
      let ascent = line.ascent
      let descent = line.descent
      let leading = line.leading

      let bounds0 = line.typographicBounds(textFrameOrigin: origin, displayScale: nil)
      let bounds2 = line.typographicBounds(textFrameOrigin: origin, displayScale: s)

      let minX = origin.x + bo.x
      expectApproximatelyEqual(minX, bounds0.origin.x, tolerance: minX.ulp)
      let minY = origin.y + bo.y - CGFloat((Float32(ascent) + Float32(leading) / 2))
      expectApproximatelyEqual(minY, bounds0.origin.y, tolerance: 8 * minY.ulp)

      expectApproximatelyEqual(width, bounds0.size.width, tolerance: width.ulp)
      let height = CGFloat(Float32(ascent) + Float32(descent) + Float32(leading))
      expectApproximatelyEqual(height, bounds0.size.height, tolerance: height.ulp)

      expectApproximatelyEqual(minX, bounds2.origin.x, tolerance: minX.ulp)
      expectApproximatelyEqual(width, bounds2.size.width, tolerance: width.ulp)
      expectApproximatelyEqual(height, bounds2.size.height, tolerance: height.ulp)

      let minY2 =
        ceilToScale(origin.y + bo.y, s) - CGFloat((Float32(ascent) + Float32(leading) / 2))
      expectApproximatelyEqual(minY2, bounds2.origin.y, tolerance: minY2.ulp)
    }

    #expect(tfo.firstBaseline == tf.firstBaseline(frameOriginY: origin.y, displayScale: s))
    #expect(tfo.lastBaseline == tf.lastBaseline(frameOriginY: origin.y, displayScale: s))
    #expect(tfo.layoutBounds == tf.layoutBounds(frameOrigin: origin, displayScale: s))

    #expect(
      tf.firstBaseline(frameOriginY: origin.y, displayScale: s)
        == ceilToScale(origin.y + tf.firstBaseline(frameOriginY: 0, displayScale: nil), s))

    #expect(
      tf.lastBaseline(frameOriginY: origin.y, displayScale: s)
        == ceilToScale(origin.y + tf.lastBaseline(frameOriginY: 0, displayScale: nil), s))

    if let ts = tf.displayScale {
      #expect(
        tf.firstBaseline(frameOriginY: origin.y)
          == ceilToScale(
            origin.y + tf.firstBaseline(frameOriginY: 0, displayScale: nil),
            ts))
      #expect(
        tf.lastBaseline(frameOriginY: origin.y)
          == ceilToScale(
            origin.y + tf.lastBaseline(frameOriginY: 0, displayScale: nil),
            ts))
    }

    for i in tf.lines.indices {
      let a = tf.lines[i]
      let b = tfo.lines[i]

      #expect(a.lineIndex == b.lineIndex)
      #expect(a.isFirstLine == b.isFirstLine)
      #expect(a.isLastLine == b.isLastLine)
      #expect(a.isFirstLineInParagraph == b.isFirstLineInParagraph)
      #expect(a.isLastLineInParagraph == b.isLastLineInParagraph)
      #expect(a.paragraphIndex == b.paragraphIndex)
      #expect(a.range == b.range)
      #expect(a.rangeInTruncatedString == b.rangeInTruncatedString)
      #expect(
        a.trailingWhitespaceInTruncatedStringUTF16Length
          == b.trailingWhitespaceInTruncatedStringUTF16Length)
      #expect(a.rangeInOriginalString == b.rangeInOriginalString)
      #expect(a.excisedRangeInOriginalString == b.excisedRangeInOriginalString)
      #expect(a.isFollowedByTerminatorInOriginalString == b.isFollowedByTerminatorInOriginalString)
      #expect(a.baselineOrigin(textFrameOrigin: origin, displayScale: s) == b.baselineOrigin)
      #expect(a.width == b.width)
      #expect(a.ascent == b.ascent)
      #expect(a.descent == b.descent)
      #expect(a.leading == b.leading)
      #expect(a.typographicBounds(textFrameOrigin: origin, displayScale: s) == b.typographicBounds)
      #expect(a.hasTruncationToken == b.hasTruncationToken)
      #expect(a.isTruncatedAsRightToLeftLine == b.isTruncatedAsRightToLeftLine)
      #expect(a.hasInsertedHyphen == b.hasInsertedHyphen)
      #expect(a.paragraphBaseWritingDirection == b.paragraphBaseWritingDirection)
      #expect(a.textFlags == b.textFlags)
      #expect(a.nonTokenTextFlags == b.nonTokenTextFlags)
      #expect(a.tokenTextFlags == b.tokenTextFlags)
      #expect(a.leftPartWidth == b.leftPartWidth)
      #expect(a.tokenWidth == b.tokenWidth)
    }

  }

  private func assertLayoutInfoConsistency(_ tf: STUTextFrame) {
    assertLayoutInfoConsistency(tf, origin: .zero)
    assertLayoutInfoConsistency(tf, origin: CGPoint(x: 100.25, y: 200))
    assertLayoutInfoConsistency(tf, origin: CGPoint(x: 100.25, y: 201.75))
  }

  @Test
  func paragraphRangesHaveUsableEndpoints() throws {
    let text = STUShapedString(
      NSAttributedString(
        string: "First paragraph\nSecond paragraph\nThird paragraph",
        attributes: [.font: UIFont.systemFont(ofSize: 18)]))
    for maximumLines in [0, 1] {
      let frame = STUTextFrame(
        text, size: CGSize(width: 150, height: 200), displayScale: 1,
        options: STUTextFrameOptions { $0.maximumNumberOfLines = maximumLines })
      try #require(frame.paragraphs.count == 3)
      for paragraph in frame.paragraphs {
        let range = paragraph.range
        let expected = frame.range(forRangeInTruncatedString: paragraph.rangeInTruncatedString)
        try #require(range.lowerBound.lineIndex == expected.lowerBound.lineIndex)
        try #require(range.upperBound.lineIndex == expected.upperBound.lineIndex)
        #expect(
          frame.rangeInOriginalString(for: range) == frame.rangeInOriginalString(for: expected))
        if paragraph.truncationToken == nil {
          let tokenRange = paragraph.rangeOfTruncationToken
          #expect(tokenRange.isEmpty)
          #expect(tokenRange.lowerBound.lineIndex == expected.upperBound.lineIndex)
          #expect(
            tokenRange.lowerBound.utf16IndexInTruncatedString
              == paragraph.rangeInTruncatedString.upperBound)
        }
      }
    }
  }

  @Test
  func linkRectsUseTheRequestedDisplayScale() throws {
    let frame = STUTextFrame(
      STUShapedString(
        NSAttributedString(
          string: "Link", attributes: [.font: UIFont.systemFont(ofSize: 18), .link: "details"])),
      size: CGSize(width: 100, height: 100), displayScale: 1)
    let origin = CGPoint(x: 0, y: 0.25)
    let positionedFrame = STUTextFrameWithOrigin(frame, origin, displayScale: 4)
    let rects = positionedFrame.rects(for: frame.indices)
    let links = positionedFrame.rectsForAllLinksInTruncatedString()
    try #require(links.count == 1)
    #expect(links[0].bounds == rects.bounds)
    let defaultLinks = frame.rectsForAllLinksInTruncatedString(frameOrigin: origin)
    try #require(defaultLinks.count == 1)
    #expect(defaultLinks[0].baselineForTextLine(at: 0) != links[0].baselineForTextLine(at: 0))
  }

  @Test
  func textRectArraysCompareGeometryAndUseFrameLineIndices() throws {
    let frame = STUTextFrame(
      STUShapedString(NSAttributedString(
        string: "a\nb\nc", attributes: [.font: UIFont.systemFont(ofSize: 18)])),
      size: CGSize(width: 100, height: 200), displayScale: 0)
    let range = frame.range(forRangeInOriginalString: NSRange(location: 2, length: 3))
    let origin = CGPoint(x: 4, y: 7)
    let rects = frame.rects(for: range, frameOrigin: origin)
    let sameRects = frame.rects(for: range, frameOrigin: origin)
    let shiftedRects = frame.rects(for: range, frameOrigin: CGPoint(x: 5, y: 7))

    #expect(rects.isEqual(sameRects))
    #expect(rects.hash == sameRects.hash)
    #expect(!rects.isEqual(shiftedRects))
    try #require(rects.textLineRange == NSRange(location: 1, length: 2))
    #expect(
      rects.baselineForTextLine(at: 1)
        == frame.lines[1].baselineOrigin.y + origin.y)
  }

  @Test
  func rectAndLinkEqualityPreservesProxySemantics() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
    label.attributedText = NSAttributedString(
      string: "Link", attributes: [.font: UIFont.systemFont(ofSize: 18), .link: "details"])
    let links = label.links
    try #require(links.count == 1)
    let nativeLink = links[0]
    let frame = label.textFrame
    let range = frame.textFrame.range(forRangeInOriginalString: nativeLink.rangeInOriginalString)
    let rects = frame.rects(for: range)
    let equivalentLink = STUTextLink(
      linkAttributeValue: nativeLink.linkAttribute,
      rangeInOriginalString: nativeLink.rangeInOriginalString,
      rangeInTruncatedString: nativeLink.rangeInTruncatedString, rects)
    let differentLink = STUTextLink(
      linkAttributeValue: "other",
      rangeInOriginalString: nativeLink.rangeInOriginalString,
      rangeInTruncatedString: nativeLink.rangeInTruncatedString, rects)
    let groups: [[STUTextRectArray]] = [
      [rects, STUTextRectArray(rects), STUTextRectArray(STUTextRectArray(rects))],
      [nativeLink, equivalentLink, STUTextRectArray(nativeLink), STUTextRectArray(equivalentLink)],
      [differentLink],
    ]

    for (leftGroup, leftValues) in groups.enumerated() {
      for (rightGroup, rightValues) in groups.enumerated() {
        for left in leftValues {
          for right in rightValues where left !== right {
            #expect(left.isEqual(right) == (leftGroup == rightGroup))
            if leftGroup == rightGroup {
              #expect(left.hash == right.hash)
            }
          }
        }
      }
    }
  }

  @Test
  func emptySubrangesPreserveTheirOriginalPosition() {
    let text = NSAttributedString(
      string: "Ab\nCd", attributes: [.font: UIFont.systemFont(ofSize: 18)])
    let shaped = STUShapedString(text)
    let size = CGSize(width: 200, height: 90)
    let options = STUTextFrameOptions { $0.minimumTextScaleFactor = 0.5 }
    for location in 0...text.length {
      let range = NSRange(location: location, length: 0)
      let frame = STUTextFrame(
        shaped, stringRange: range, size: size, displayScale: 2, options: options)
      #expect(frame.rangeInOriginalString == range)
      #expect(frame.originalAttributedString == text)
      #expect(frame.truncatedAttributedString.length == 0)
      #expect(frame.lines.isEmpty)
      #expect(frame.paragraphs.isEmpty)
      #expect(frame.indices.isEmpty)
      #expect(frame.rangeInOriginalString(for: frame.indices) == range)
      #expect(frame.size == size)
    }
  }

  @Test
  func subrangeStartingInAStyleFromThePreviousParagraph() {
    let text = NSMutableAttributedString(
      string: "Ab\nCdef", attributes: [.font: UIFont.systemFont(ofSize: 18)])
    text.addAttribute(.foregroundColor, value: UIColor.red, range: NSRange(5..<7))
    let shaped = STUShapedString(text)
    let size = CGSize(width: 200, height: 90)
    for range in [NSRange(3..<5), NSRange(4..<7), NSRange(3..<7)] {
      let frame = STUTextFrame(shaped, stringRange: range, size: size, displayScale: 2)
      #expect(frame.truncatedAttributedString == text.attributedSubstring(from: range))
      #expect(frame.lines.count == 1)
      #expect(
        frame.paragraphs.first?.excisedRangeInOriginalString
          == NSRange(location: range.upperBound, length: 0))
      #expect(frame.rangeInOriginalString(for: frame.indices) == range)
      #expect(!frame.imageBounds(frameOrigin: .zero).isEmpty)
    }
  }

  @Test
  func subrangeStartingBetweenCRAndLF() {
    let shaped = STUShapedString(
      NSAttributedString(string: "B\r\nCd", attributes: [.font: UIFont.systemFont(ofSize: 18)]))
    let frame = STUTextFrame(
      shaped, stringRange: NSRange(2..<3), size: CGSize(width: 26, height: 21), displayScale: 2)
    #expect(frame.truncatedAttributedString.string == "\n")
    #expect(frame.paragraphs.first?.paragraphTerminatorInOriginalStringUTF16Length == 1)
    #expect(frame.rangeInOriginalString(for: frame.indices) == NSRange(2..<3))
  }

  @Test
  func `Empty text frame`() {
    let tf = STUTextFrame(
      STUShapedString.empty(withDefaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 12, height: 34), displayScale: 5)
    let origin = CGPoint(x: 5, y: 6)
    let info = tf.layoutInfo(frameOrigin: CGPoint(x: 5, y: 6))
    #expect(info.lineCount == 0)
    #expect(tf.lines.count == 0)
    #expect(tf.paragraphs.count == 0)
    #expect(info.flags == [.hasMaxTypographicWidth])
    #expect(tf.flags == [.hasMaxTypographicWidth])
    #expect(info.layoutMode == .default)
    #expect(tf.layoutMode == .default)
    #expect(info.consistentAlignment == .left)
    #expect(tf.consistentAlignment == .left)
    #expect(info.textScaleFactor == 1)
    #expect(tf.textScaleFactor == 1)
    #expect(info.size == CGSize(width: 12, height: 34))
    #expect(tf.size == CGSize(width: 12, height: 34))
    #expect(info.minX == 5)
    #expect(info.maxX == 5)
    #expect(info.firstBaseline == 6)
    #expect(tf.firstBaseline(frameOriginY: origin.y) == 6)
    #expect(info.lastBaseline == 6)
    #expect(tf.lastBaseline(frameOriginY: origin.y) == 6)
    #expect(info.firstLineHeight == 0)
    #expect(tf.firstLineHeight == 0)
    #expect(info.firstLineHeightAboveBaseline == 0)
    #expect(tf.firstLineHeightAboveBaseline == 0)
    #expect(info.lastLineHeight == 0)
    #expect(tf.lastLineHeight == 0)
    #expect(info.lastLineHeightBelowBaseline == 0)
    #expect(tf.lastLineHeightBelowBaseline == 0)
    #expect(info.lastLineHeightBelowBaselineWithoutSpacing == 0)
    #expect(tf.lastLineHeightBelowBaselineWithoutSpacing == 0)
    #expect(info.lastLineHeightBelowBaselineWithMinimalSpacing == 0)
    #expect(tf.lastLineHeightBelowBaselineWithMinimalSpacing == 0)
    let bounds = tf.layoutBounds(frameOrigin: origin)
    #expect(bounds == info.layoutBounds)
  }

  @Test
  func `Layout info`() {
    let font1 = UIFont(name: "HelveticaNeue", size: 20)!
    let font2 = UIFont(name: "HelveticaNeue", size: 16)!
    let font1b = UIFont(name: "GeezaPro", size: 20)!
    let font2b = UIFont(name: "GeezaPro", size: 16)!

    let g: CGFloat = 3
    assert(g > font1.leading)

    let paraStyle = NSMutableParagraphStyle()
    paraStyle.lineSpacing = g

    let font1LineHeight = font1.ascender - font1.descender + g
    let font2LineHeight = font2.ascender - font2.descender + g

    ({
      let text = NSAttributedString(
        string: "الاختبار 1",
        attributes: [.font: font1, .paragraphStyle: paraStyle])
      let width =
        STUTextFrame(
          STUShapedString(text), size: CGSize(width: 200, height: 100),
          displayScale: 0, options: nil
        ).layoutBounds.size.width / 2
      let tf = STUTextFrame(
        STUShapedString(text), size: CGSize(width: width, height: 100),
        displayScale: 3,
        options: STUTextFrameOptions { (b) in
          b.textLayoutMode = .textKit
          b.minimumTextScaleFactor = 0.1
          b.maximumNumberOfLines = 1
        })
      let s: CGFloat = 0.5
      #expect(tf.textScaleFactor == s)
      #expect(tf.lines.count == 1)

      expectEqual(tf.firstLineHeight, s * font1LineHeight, accuracyInFloat32ULP: 2)

      expectEqual(
        tf.firstLineHeightAboveBaseline, s * font1.ascender,
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lastLineHeightBelowBaseline, s * (-font1.descender + g),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lastLineHeightBelowBaselineWithMinimalSpacing,
        s * (-font1.descender + font1.leading),
        accuracyInFloat32ULP: 3)

      expectEqual(
        tf.lastLineHeightBelowBaselineWithoutSpacing, s * (-font1.descender),
        accuracyInFloat32ULP: 1)

      expectEqual(tf.firstBaseline, ceilToScale(s * font1.ascender, 3), accuracyInULP: 1)

      expectEqual(
        tf.lines.first!.ascent, s * max(font1.ascender, font1b.ascender),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.first!.descent, s * max(-font1.descender, -font1b.descender),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.first!.leading, s * max(font1.leading, font1b.leading),
        accuracyInFloat32ULP: 1)

      assertLayoutInfoConsistency(tf)
    })()

    ({
      let text = NSAttributedString(
        [("الاختبار 1\n", [.font: font1]), ("الاختبار 2", [.font: font2])],
        [.paragraphStyle: paraStyle])

      let width =
        STUTextFrame(
          STUShapedString(text), size: CGSize(width: 200, height: 100),
          displayScale: 0, options: nil
        ).layoutBounds.size.width / 2
      let tf = STUTextFrame(
        STUShapedString(text), size: CGSize(width: width, height: 100),
        displayScale: 3,
        options: STUTextFrameOptions { (b) in
          b.textLayoutMode = .textKit
          b.minimumTextScaleFactor = 0.1
          b.maximumNumberOfLines = 2
        })
      let s: CGFloat = 0.5
      #expect(tf.textScaleFactor == s)
      #expect(tf.lines.count == 2)

      expectEqual(tf.firstLineHeight, s * font1LineHeight, accuracyInFloat32ULP: 2)
      expectEqual(tf.lastLineHeight, s * font2LineHeight, accuracyInFloat32ULP: 2)

      expectEqual(
        tf.firstLineHeightAboveBaseline, s * font1.ascender,
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lastLineHeightBelowBaseline, s * (-font2.descender + g),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lastLineHeightBelowBaselineWithMinimalSpacing,
        s * (-font2.descender + font2.leading),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lastLineHeightBelowBaselineWithoutSpacing, s * (-font2.descender),
        accuracyInFloat32ULP: 1)

      expectEqual(tf.firstBaseline, ceilToScale(s * font1.ascender, 3), accuracyInULP: 1)

      expectEqual(
        tf.lastBaseline, ceilToScale(s * (font1LineHeight + font2.ascender), 3),
        accuracyInULP: 1)

      expectEqual(
        tf.lines.first!.ascent, s * max(font1.ascender, font1b.ascender),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.first!.descent, s * max(-font1.descender, -font1b.descender),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.first!.leading, s * max(font1.leading, font1b.leading),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.last!.ascent, s * max(font2.ascender, font2b.ascender),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.last!.descent, s * max(-font2.descender, -font2b.descender),
        accuracyInFloat32ULP: 1)

      expectEqual(
        tf.lines.last!.leading, s * max(font2.leading, font2b.leading),
        accuracyInFloat32ULP: 1)

      assertLayoutInfoConsistency(tf)
    })()
  }

  @Test
  func hitTestingEmptyLinesWithDifferentIndents() {
    let style = NSMutableParagraphStyle()
    style.firstLineHeadIndent = 20
    let string = NSMutableAttributedString(string: "\n\n")
    string.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 1, length: 1))
    let frame = STUTextFrame(
      STUShapedString(string), size: CGSize(width: 100, height: 100), displayScale: 2)
    #expect(frame.layoutBounds.width == 20)
    #expect(frame.lines.allSatisfy { $0.width == 0 })
    let hit = frame.rangeOfGraphemeCluster(
      closestTo: CGPoint(x: 40, y: 20), ignoringTrailingWhitespace: true, frameOrigin: .zero)
    #expect(hit.range == frame.indices.lowerBound..<frame.indices.lowerBound)
    #expect(hit.bounds == .zero)
  }

  @Test
  func hitTestAlignsTheGraphemeAtTheFrameOrigin() {
    let string = NSAttributedString(string: "A", attributes: [.font: UIFont.systemFont(ofSize: 18)])
    let frame = STUTextFrame(
      STUShapedString(string), size: CGSize(width: 100, height: 100), displayScale: 2)
    let origin = CGPoint(x: 1.25, y: 0.25)
    let bounds = frame.lines[0].typographicBounds(textFrameOrigin: origin, displayScale: 2)
    let hit = frame.rangeOfGraphemeCluster(
      closestTo: CGPoint(x: bounds.midX, y: bounds.midY), ignoringTrailingWhitespace: true,
      frameOrigin: origin, displayScale: 2)
    #expect(hit.range == frame.indices)
    #expect(hit.bounds.minY == bounds.minY)
  }

}
