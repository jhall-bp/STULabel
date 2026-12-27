// Copyright 2018 Stephan Tolksdorf

import CoreText
import STULabel
import SnapshotTesting
import Testing
import UIKit

@MainActor
struct TruncationTests {
  let displayScale: CGFloat = 2

  let font = UIFont(name: "HelveticaNeue", size: 18)!

  func textFrame(
    _ attributedString: NSAttributedString, width: CGFloat = 1000,
    maxLineCount: Int = 0,
    lastLineTruncationMode: STULastLineTruncationMode = .end,
    truncationToken: NSAttributedString? = nil
  )
    -> STUTextFrame
  {
    let options = STUTextFrameOptions { builder in
      builder.textLayoutMode = .textKit
      builder.defaultTextAlignment = .start
      builder.lastLineTruncationMode = lastLineTruncationMode
      builder.maximumNumberOfLines = maxLineCount
      builder.truncationToken = truncationToken
    }
    let frame = STUTextFrame(
      STUShapedString(
        attributedString,
        defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: width, height: 10000),
      displayScale: displayScale,
      options: options)
    return frame
  }

  func textFrame(
    _ string: String, font: UIFont? = nil, width: CGFloat = 1000, maxLineCount: Int = 0,
    lastLineTruncationMode: STULastLineTruncationMode = .end,
    truncationToken: NSAttributedString? = nil
  )
    -> STUTextFrame
  {
    let attributes: StringAttributes = [.font: font ?? self.font]
    return textFrame(
      NSAttributedString(string: string, attributes: attributes), width: width,
      maxLineCount: maxLineCount,
      lastLineTruncationMode: lastLineTruncationMode,
      truncationToken: truncationToken)
  }

  func typographicWidth(_ attributedString: NSAttributedString, width: CGFloat = 1000) -> CGFloat {
    return textFrame(attributedString, width: width).layoutBounds.size.width
  }

  func typographicWidth(_ string: String, font: UIFont? = nil, width: CGFloat = 1000) -> CGFloat {
    return textFrame(string, font: font, width: width).layoutBounds.size.width
  }

  @Test
  func fontlessTextUsesTheCoreTextRunFontForLayoutAndTruncation() throws {
    let text = NSAttributedString(string: "No explicit attributes on this line.")
    let line = CTLineCreateWithAttributedString(text)
    let run = try #require((CTLineGetGlyphRuns(line) as? [CTRun])?.first)
    let defaultFont = try #require(
      (CTRunGetAttributes(run) as NSDictionary)[NSAttributedString.Key.font] as? UIFont)
    let explicit = NSAttributedString(string: text.string, attributes: [.font: defaultFont])
    let token = NSAttributedString(string: "[…]")
    let implicitFrame = textFrame(text, width: 117, maxLineCount: 1, truncationToken: token)
    let explicitFrame = textFrame(explicit, width: 117, maxLineCount: 1, truncationToken: token)
    let result = implicitFrame.truncatedAttributedString
    try #require(result.string.hasSuffix(token.string))
    #expect(result.string == explicitFrame.truncatedAttributedString.string)
    #expect(implicitFrame.layoutBounds == explicitFrame.layoutBounds)
    #expect(result.attribute(.font, at: result.length - 1, effectiveRange: nil) as? UIFont == defaultFont)
  }

  @Test
  func shadowDrawingVisitsTheTruncationTokenOnlyOnItsOwnLine() throws {
    let shadow = NSShadow()
    shadow.shadowColor = UIColor.black
    shadow.shadowOffset = CGSize(width: 1, height: 1)
    let text = NSAttributedString(
      string: "MMMMMMMM", attributes: [.font: UIFont.systemFont(ofSize: 33), .shadow: shadow])
    let token = NSAttributedString(
      string: "… read more", attributes: [.font: UIFont.systemFont(ofSize: 7)])
    let frame = textFrame(text, width: 68, maxLineCount: 2, truncationToken: token)
    try #require(frame.lines.count == 2)
    try #require(frame.truncatedAttributedString.string.hasSuffix(token.string))
    #expect(image(frame).size.width > 0)
  }

  @Test
  func clippingUsesTheLastVisibleParagraphForTheStringLength() {
    let frame = textFrame("First\r\nSecond\nThird", maxLineCount: 1, lastLineTruncationMode: .clip)
    #expect(frame.truncatedAttributedString.string == "First\r\n")
    #expect(frame.truncatedStringUTF16Length == 7)
    #expect(frame.indices.rangeInTruncatedString == NSRange(0..<7))
    #expect(frame.rangeInOriginalString(for: frame.indices) == NSRange(0..<7))
  }

  @Test
  func clippingASliceKeepsOnlyTheStylesAndTerminatorsOfVisibleLines() {
    let text = NSMutableAttributedString(string: "before\r\nA\r\nB\r\nC\r\nD", attributes: [.font: font])
    text.addAttribute(.link, value: "hidden", range: (text.string as NSString).range(of: "C"))
    let options = STUTextFrameOptions {
      $0.maximumNumberOfLines = 2
      $0.lastLineTruncationMode = .clip
    }
    let frame = STUTextFrame(
      STUShapedString(text, defaultBaseWritingDirection: .leftToRight),
      stringRange: NSRange(7..<(text.length - 1)), size: CGSize(width: 240, height: 200),
      displayScale: 2, options: options)
    #expect(frame.rangeInOriginalString == NSRange(7..<11))
    #expect(frame.truncatedAttributedString.string == "\nA\r\n")
    #expect(frame.paragraphs.count == 2)
    #expect(frame.rectsForAllLinksInTruncatedString(frameOrigin: .zero).count == 0)
  }

  @Test(arguments: [STULastLineTruncationMode.start, .middle, .end])
  func largeExcisionPreservesEarlierTokensAndRetainedStyles(mode: STULastLineTruncationMode) throws {
    let scope = STUTruncationScope(
      maximumNumberOfLines: 1, lastLineTruncationMode: .end,
      truncationToken: NSAttributedString(string: "*", attributes: [.link: "first"]))
    let text = NSMutableAttributedString(
      string: "A very long first paragraph with its own token.\n",
      attributes: [.font: font, .stuTruncationScope: scope])
    text.append(NSAttributedString(string: "Start ", attributes: [.font: font, .link: "start"]))
    text.append(NSAttributedString(
      string: String(repeating: "sample ", count: 2048), attributes: [.font: font]))
    text.append(NSAttributedString(string: " end", attributes: [.font: font, .foregroundColor: UIColor.red]))
    let frame = textFrame(
      text, width: 150, maxLineCount: 2, lastLineTruncationMode: mode,
      truncationToken: NSAttributedString(string: "[…]", attributes: [.link: "more"]))

    try #require(frame.lines.count == 2)
    let expected = NSMutableAttributedString(attributedString: text)
    for paragraph in frame.paragraphs.reversed() {
      let token = try #require(paragraph.truncationToken)
      expected.replaceCharacters(in: paragraph.excisedRangeInOriginalString, with: token)
    }
    #expect(frame.truncatedAttributedString.isEqual(to: expected))
    #expect(frame.truncatedStringUTF16Length == expected.length)
  }

  @Test(arguments: ["\u{B}", "\u{C}", "\u{85}", "\u{2028}"])
  func aSliceCanStartAfterOrEndBeforeALineSeparator(_ separator: String) {
    let string = "AB" + separator + "CD" + separator + "EF"
    let shaped = STUShapedString(
      NSAttributedString(string: string, attributes: [.font: font]),
      defaultBaseWritingDirection: .leftToRight)
    let options = STUTextFrameOptions { $0.maximumNumberOfLines = 1 }
    func preview(_ range: Range<Int>) -> String {
      STUTextFrame(
        shaped, stringRange: NSRange(range), size: CGSize(width: 200, height: 80),
        displayScale: displayScale, options: options
      ).truncatedAttributedString.string
    }
    #expect(preview(0..<8) == "AB…")
    #expect(preview(0..<1) == "A")
    #expect(preview(3..<8) == "CD…")
    #expect(preview(6..<8) == "EF")
  }

  @Test
  func tokenIgnoresChangesInTrailingWhitespaceButSeesTheLastOmittedWord() throws {
    let text = NSMutableAttributedString(
      string: "Long first paragraph\r\nSecond \u{200B}\r\n \t\u{2028}Last",
      attributes: [.font: font, .foregroundColor: UIColor.blue, .link: "same"])
    let invisible = (text.string as NSString).range(of: "\u{200B}")
    text.addAttribute(.foregroundColor, value: UIColor.red, range: invisible)
    text.removeAttribute(.link, range: NSRange((text.length - 1)..<text.length))
    let frame = textFrame(text, width: 75, maxLineCount: 1)
    let token = try #require(frame.paragraphs[0].truncationToken)
    #expect(token.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor == .blue)
    #expect(token.attribute(.link, at: 0, effectiveRange: nil) == nil)
  }

  @Test
  func aScopedTokenMapsAcrossHiddenParagraphsUpToTheRetainedCRLF() throws {
    let scope = STUTruncationScope(
      maximumNumberOfLines: 1, lastLineTruncationMode: .end,
      truncationToken: NSAttributedString(string: "*", attributes: [.link: "more"]))
    let text = NSMutableAttributedString(
      string: "A\r\nB\r\nC\r\n", attributes: [.font: font, .stuTruncationScope: scope])
    text.append(NSAttributedString(string: "D", attributes: [.font: font, .link: "next"]))
    let frame = textFrame(text)
    #expect(frame.truncatedAttributedString.string == "A*\r\nD")
    let token = frame.range(forRangeInOriginalString: NSRange(6..<7))
    #expect(token.rangeInTruncatedString == NSRange(1..<2))
    #expect(frame.rangeOfLastTruncationToken == token)
    let (original, _) = frame.rangeInOriginalStringAndTruncationTokenIndex(for: token.lowerBound)
    #expect(original == NSRange(1..<7))
    let newline = frame.range(forRangeInOriginalString: NSRange(7..<9))
    #expect(newline.rangeInTruncatedString == NSRange(2..<4))
    #expect(frame.rangeInOriginalString(for: token) == NSRange(1..<7))
    #expect(frame.rangeInOriginalString(for: newline) == NSRange(7..<9))
    #expect(frame.range(forRangeInOriginalString: NSRange(9..<10)).rangeInTruncatedString == NSRange(4..<5))
    let links = frame.rectsForAllLinksInTruncatedString(frameOrigin: .zero)
    try #require(links.count == 2)
    #expect(links[0].rangeInTruncatedString == token.rangeInTruncatedString)
    #expect(links[0].rangeInOriginalString == original)
    #expect(
      links.link(
        matchingAttributeValue: "more", rangeInOriginalString: NSRange(6..<7),
        rangeInTruncatedString: token.rangeInTruncatedString) === links[0])
    #expect(links[1].rangeInTruncatedString == NSRange(4..<5))
    #expect(links[1].rangeInOriginalString == NSRange(9..<10))

    let clipped = textFrame(text, maxLineCount: 1, lastLineTruncationMode: .clip)
    #expect(clipped.truncatedAttributedString.string == "A*")
    #expect(clipped.truncatedStringUTF16Length == 2)
    let clippedToken = clipped.rangeOfLastTruncationToken
    #expect(clippedToken.rangeInTruncatedString == NSRange(1..<2))
    #expect(clipped.rangeInOriginalString(for: clippedToken) == NSRange(1..<7))
    let clippedLinks = clipped.rectsForAllLinksInTruncatedString(frameOrigin: .zero)
    try #require(clippedLinks.count == 1)
    #expect(clippedLinks[0].rangeInOriginalString == original)
    for i in 1..<7 {
      #expect(clipped.index(forUTF16IndexInOriginalString: i, indexInTruncationToken: 0) == clippedToken.lowerBound)
    }
    #expect(clipped.range(forRangeInOriginalString: NSRange(4..<5)) == clippedToken)
    #expect(clipped.rangeInOriginalStringAndTruncationTokenIndex(for: clippedToken.lowerBound).0 == NSRange(1..<7))
  }

  @Test
  func truncationAdjusterCanMeasureAnotherFrame() {
    let text = NSAttributedString(string: "Hello from a long paragraph of text.", attributes: [.font: font])
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    let size = CGSize(width: 120, height: 40)
    let options = STUTextFrameOptions { builder in
      builder.maximumNumberOfLines = 1
      builder.truncationRangeAdjuster = { _, _, excised in
        let prefix = STUTextFrame(shaped, stringRange: NSRange(0..<5), size: size, displayScale: 2)
        let end = prefix.lines[0].rangeInOriginalString.upperBound
        return NSRange(min(end, excised.location)..<excised.upperBound)
      }
    }
    let frame = STUTextFrame(shaped, size: size, displayScale: displayScale, options: options)
    #expect(frame.truncatedAttributedString.string == "Hello…")
  }

  @Test
  func startTruncationCrossesMultipleOpposingRuns() throws {
    let frame = textFrame(
      "أَوْ\u{2067}x\u{2069}ကြွေகொ\u{FE0F}ကြွေ 🏳️‍🌈",
      font: .systemFont(ofSize: 22), width: 80, maxLineCount: 1, lastLineTruncationMode: .start)
    let line = try #require(frame.lines.first)
    #expect(line.width <= 80)
    #expect(frame.truncatedAttributedString.string.hasPrefix("…"))
    #expect(frame.truncatedAttributedString.string.hasSuffix("🏳️‍🌈"))
  }

  @Test(arguments: [CGFloat(50), 80])
  func middleTruncationKeepsReorderedRunsContiguous(width: CGFloat) throws {
    // The digits run left to right inside a right-to-left span. Removing only
    // the digits can leave the Arabic text and emoji in the string but offscreen.
    let text = NSAttributedString(
      string: "ក្ស\u{200B}\u{200B}\u{2060}يّ👍🏼12\u{2067}x\u{2069}",
      attributes: [.font: UIFont.systemFont(ofSize: 22), .ligature: 1])
    let frame = textFrame(text, width: width, maxLineCount: 1, lastLineTruncationMode: .middle)
    let line = try #require(frame.lines.first)
    #expect(line.width <= width)
    let visible = frame.truncatedAttributedString.string.unicodeScalars.filter {
      !$0.properties.isDefaultIgnorableCodePoint
    }
    #expect(String(visible) == "ក្ស…x")
  }

  @Test(arguments: [NSWritingDirection.leftToRight, .rightToLeft])
  func blankFirstParagraphCanDisplayOnlyTheTruncationToken(direction: NSWritingDirection) throws {
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = direction
    let text = NSAttributedString(
      string: "\nNext paragraph", attributes: [.font: font, .paragraphStyle: paragraph])
    let frame = textFrame(text, width: 100, maxLineCount: 1)
    let line = try #require(frame.lines.first)
    #expect(frame.truncatedAttributedString.string == "…")
    #expect(line.width == line.tokenWidth)
    #expect(line.width > 0)
  }

  @Test
  func startTruncationInheritsOnlyFromOmittedText() throws {
    let font = UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)
    let text = NSMutableAttributedString(
      string: "XXXXXXXXXX", attributes: [.font: font, .foregroundColor: UIColor.red])
    // Force a second attribute run within the red omission.
    text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(1..<2))
    text.addAttribute(.foregroundColor, value: UIColor.blue, range: NSRange(8..<10))
    let frame = textFrame(
      text, width: 3.25 * typographicWidth("X", font: font), maxLineCount: 1,
      lastLineTruncationMode: .start, truncationToken: NSAttributedString(string: "*"))
    let token = try #require(frame.paragraphs[0].truncationToken)
    #expect(frame.truncatedAttributedString.string == "*XX")
    #expect(token.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor == .red)
    #expect(!(token is NSMutableAttributedString))
  }

  @Test
  func publishedTokenMatchesMeasuredLineWhenInheritedFontOscillates() throws {
    let small = UIFont.monospacedSystemFont(ofSize: 16, weight: .regular)
    let large = UIFont.monospacedSystemFont(ofSize: 32, weight: .regular)
    let text = NSMutableAttributedString(string: "XXXXX", attributes: [.font: small])
    for index in [1, 3] {
      text.addAttribute(.font, value: large, range: NSRange(location: index, length: 1))
    }
    // A small token leaves room for two letters and inherits the large font.
    // A large token leaves room for one letter and inherits the small font.
    let frame = textFrame(
      text, width: 5.25 * typographicWidth("X", font: small), maxLineCount: 1,
      truncationToken: NSAttributedString(string: "XX"))
    let token = try #require(frame.paragraphs[0].truncationToken)
    let width = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(token), nil, nil, nil)
    #expect(abs(frame.lines[0].tokenWidth - CGFloat(width)) < 0.001)
    #expect(!(token is NSMutableAttributedString))
  }

  @Test
  func matchingLinkSplitByMiddleTruncation() throws {
    let text = NSAttributedString(
      string: "abcdefghijklmnopqrstuvwxyz", attributes: [.font: font, .link: "source"])
    let token = NSAttributedString(string: "…", attributes: [.font: font, .link: "token"])
    let frame = textFrame(
      text, width: 100, maxLineCount: 1, lastLineTruncationMode: .middle, truncationToken: token)
    let links = frame.rectsForAllLinksInTruncatedString(frameOrigin: .zero)
    try #require(links.count == 3)
    let prefix = links[0]
    let suffix = links[2]
    #expect(
      links.link(
        matchingAttributeValue: "source", rangeInOriginalString: NSRange(0..<1),
        rangeInTruncatedString: suffix.rangeInTruncatedString) === suffix)
    #expect(
      links.link(
        matchingAttributeValue: "source", rangeInOriginalString: NSRange(25..<26),
        rangeInTruncatedString: prefix.rangeInTruncatedString) === prefix)
    #expect(
      links.link(
        matchingAttributeValue: "source", rangeInOriginalString: NSRange(25..<26),
        rangeInTruncatedString: links[1].rangeInTruncatedString) === prefix)
  }

  func image(_ textFrame: STUTextFrame) -> UIImage {
    let bounds = ceilToScale(textFrame.layoutBounds, displayScale).insetBy(-1)
    return createImage(
      bounds.size, scale: displayScale, backgroundColor: .white, .grayscale,
      { context in
        textFrame.draw(
          at: -bounds.origin, in: context, contextBaseCTM_d: 1,
          pixelAlignBaselines: true)
      })
  }

  @Test
  func archivedTruncationScopePreservesCustomToken() throws {
    let token = NSAttributedString(string: "[more]", attributes: [.font: font])
    let scope = STUTruncationScope(
      maximumNumberOfLines: 1, lastLineTruncationMode: .end, truncationToken: token)
    let archive = try NSKeyedArchiver.archivedData(
      withRootObject: scope, requiringSecureCoding: true)
    let unarchived = try NSKeyedUnarchiver.unarchivedObject(
      ofClass: STUTruncationScope.self, from: archive)
    let decoded = try #require(unarchived)
    let text = NSAttributedString(
      string: "A paragraph that requires several lines of text",
      attributes: [.font: font, .stuTruncationScope: decoded])
    let frame = textFrame(text, width: 140)

    #expect(frame.lines.count == 1)
    #expect(frame.truncatedAttributedString.string.hasSuffix("[more]"))
  }

  @Test(arguments: [STULastLineTruncationMode.start, .middle, .end])
  nonisolated func `Long regional indicator runs truncate at flag boundaries`(
    mode: STULastLineTruncationMode
  ) throws {
    let options = STUTextFrameOptions {
      $0.textLayoutMode = .textKit
      $0.defaultTextAlignment = .start
      $0.lastLineTruncationMode = mode
      $0.maximumNumberOfLines = 1
    }
    let frame = STUTextFrame(
      STUShapedString(
        NSAttributedString(
          string: String(repeating: "🇦🇺", count: 1200),
          attributes: [.font: UIFont.systemFont(ofSize: 20)]),
        defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 12000, height: 10000), displayScale: 2, options: options)
    try #require(frame.lines.count == 1)
    let excisedRange = try #require(frame.lines[0].excisedRangeInOriginalString)
    #expect(excisedRange.length > 0)
    #expect(excisedRange.length < 4800)
    #expect(excisedRange.location % 4 == 0)
    #expect(NSMaxRange(excisedRange) % 4 == 0)
  }

  @Test
  func `Left-to-right line-end truncation`() {
    let width = typographicWidth("Test") + typographicWidth("…")
    let f = textFrame("Testing", width: width + 0.001, maxLineCount: 1)

    #expect(
      f.truncatedAttributedString.isEqual(
        NSAttributedString(string: "Test…", attributes: [.font: font])))
    #expect(f.rangeInOriginalString == NSRange(0..<7))
    #expect(f.rangeOfLastTruncationToken == f.range(forRangeInTruncatedString: NSRange(4..<5)))
    let prefix = f.range(forRangeInTruncatedString: NSRange(0..<4))
    #expect(f.range(forRangeInOriginalString: NSRange(0..<4)) == prefix)
    #expect(f.rangeInOriginalString(for: prefix) == NSRange(0..<4))
    let tokenStart = prefix.upperBound
    #expect(f.rangeInOriginalString(for: tokenStart..<tokenStart) == NSRange(4..<4))
    #expect(f.range(forRangeInOriginalString: NSRange(4..<5)) == f.rangeOfLastTruncationToken)
    let paras = f.paragraphs
    #expect(paras[0].rangeInOriginalString == NSRange(0..<7))
    #expect(paras[0].excisedRangeInOriginalString == NSRange(4..<7))
    #expect(paras[0].rangeInTruncatedString == NSRange(0..<5))
    let lines = f.lines
    #expect(lines.count == 1)
    #expect(lines[0].rangeInOriginalString == NSRange(0..<7))
    #expect(lines[0].excisedRangeInOriginalString == NSRange(4..<7))
    #expect(lines[0].rangeInTruncatedString == NSRange(0..<5))
  }

  @Test
  func `Single-character token font selection`() {
    let font = UIFont(name: "HoeflerText-Regular", size: 17)!
    let width =
      typographicWidth("XX", font: font)
      + typographicWidth("…", font: UIFont(name: "PingFangSC-Regular", size: font.pointSize)!)
    do {
      let f = textFrame(
        "X测测X", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle)
      assertSnapshot(of: image(f), as: .image.platformReference, named: "PingFang")
    }
    do {
      let f = textFrame(
        "X测测X", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle,
        truncationToken: NSAttributedString(string: "…", attributes: [.font: font]))
      assertSnapshot(of: image(f), as: .image.platformReference, named: "Hoefler")
    }

    do {
      let f = textFrame(
        "X测X测X", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle)
      assertSnapshot(of: image(f), as: .image.platformReference, named: "PingFang")
    }

    do {
      let f = textFrame(
        "X测X测XX", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle)
      assertSnapshot(of: image(f), as: .image.platformReference, named: "PingFang")
    }

    do {
      let f = textFrame(
        "XX测X测X", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle)
      assertSnapshot(of: image(f), as: .image.platformReference, named: "Hoefler")
    }

    do {
      let f = textFrame(
        "XX测X测X测X", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle)
      assertSnapshot(of: image(f), as: .image.platformReference, named: "Hoefler")
    }

    do {
      let f = textFrame(
        "XX测测X测X测X", font: font, width: width + 1, maxLineCount: 1,
        lastLineTruncationMode: .middle)
      assertSnapshot(of: image(f), as: .image.platformReference, named: "PingFang")
    }
  }

}
