// Copyright 2018 Stephan Tolksdorf

import CoreText
import STULabelSwift
import SnapshotTesting
import Testing
import UIKit

@MainActor
@Suite(.snapshots(record: .missing))
struct TextFrameImageBoundsTests {
  private func checkCachedBounds(_ frame: STUTextFrame) {
    let first = frame.imageBounds(frameOrigin: .zero)
    let cached = frame.imageBounds(frameOrigin: .zero)
    #expect(abs(first.minX - cached.minX) < 0.00001)
    #expect(abs(first.minY - cached.minY) < 0.00001)
    #expect(abs(first.maxX - cached.maxX) < 0.00001)
    #expect(abs(first.maxY - cached.maxY) < 0.00001)
  }

  @Test
  func cachedGlyphBoundsPreserveBackgroundImageBounds() {
    let frame = STUTextFrame(
      STUShapedString(NSAttributedString(
        string: "Background", attributes: [
          .font: UIFont.systemFont(ofSize: 18), .backgroundColor: UIColor.red,
        ]), defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 200, height: 100), displayScale: 0)
    checkCachedBounds(frame)
  }

  @Test(arguments: [false, true])
  func cachedGlyphBoundsPreserveDecoratedShadows(partialShadow: Bool) {
    let shadow = NSShadow()
    shadow.shadowOffset = CGSize(width: -10, height: 6)
    shadow.shadowBlurRadius = 3
    shadow.shadowColor = UIColor.black
    let text = NSMutableAttributedString(
      string: "Gyps", attributes: [.font: UIFont(name: "HelveticaNeue", size: 24)!])
    let all = NSRange(0..<text.length)
    if partialShadow {
      text.addAttribute(.strokeWidth, value: -12, range: all)
      text.addAttribute(.shadow, value: shadow, range: NSRange(0..<1))
    } else {
      text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: all)
      text.addAttribute(.shadow, value: shadow, range: all)
    }
    let frame = STUTextFrame(
      STUShapedString(text), size: CGSize(width: 200, height: 100), displayScale: 2)
    checkCachedBounds(frame)
  }

  @Test
  func `CTRun and CTLine image bounds do not account for stroke and underline decorations`() {
    func ctLine(_ string: String, _ attributes: StringAttributes) -> CTLine {
      return CTLineCreateWithAttributedString(
        NSAttributedString(string: string, attributes: attributes))
    }

    let line = ctLine("x", [:])
    let strokedLine = ctLine("x", [.strokeColor: UIColor.black, .strokeWidth: 100])
    let underlinedLine = ctLine("x", [.underlineStyle: NSUnderlineStyle.thick.rawValue])

    #expect(CTLineGetImageBounds(line, nil) == CTLineGetImageBounds(strokedLine, nil))
    #expect(CTLineGetImageBounds(line, nil) == CTLineGetImageBounds(underlinedLine, nil))
  }

  func image(
    _ textFrame: STUTextFrame,
    _ range: Range<STUTextFrame.Index>? = nil,
    _ options: STUTextFrame.DrawingOptions? = nil,
    displayScale: CGFloat = 2
  ) -> UIImage {
    let bounds = ceilToScale(
      textFrame.imageBounds(
        for: range, frameOrigin: .zero,
        displayScale: displayScale, options: options),
      displayScale
    )
    .insetBy(-1)
    return createImage(
      bounds.size, scale: displayScale, backgroundColor: .white, .rgb,
      { context in
        context.addRect(CGRect(origin: .zero, size: bounds.size).insetBy(1 - 0.5 / displayScale))
        context.setLineWidth(1 / displayScale)
        context.setStrokeColor(UIColor.red.withAlphaComponent(1 / 3.0).cgColor)
        context.drawPath(using: .stroke)
        textFrame.draw(
          range: range, at: -bounds.origin, in: context, contextBaseCTM_d: 1,
          pixelAlignBaselines: true, options: options)
      })
  }

  @Test
  func `Underline image bounds`() {
    let font1 = UIFont(name: "HelveticaNeue", size: 17)!
    let font2 = UIFont(name: "HelveticaNeue", size: 32)!

    do {
      let string = NSMutableAttributedString()
      string.append(
        NSAttributedString(
          string: ". ",
          attributes: [
            .font: font1,
            .underlineStyle: NSUnderlineStyle.double.rawValue,
          ]))
      string.append(
        NSAttributedString(
          string: " .",
          attributes: [
            .font: font2,
            .underlineStyle: NSUnderlineStyle.double.rawValue,
          ]))
      let tf = STUTextFrame(
        STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
        size: CGSize(width: 100, height: 100), displayScale: 2)
      assertSnapshot(
        of: self.image(tf, tf.range(forRangeInOriginalString: NSRange(1...2))),
        as: .image, named: "double")
    }

    do {
      let string = NSMutableAttributedString()
      let shadow = NSShadow()
      shadow.shadowOffset = CGSize(width: 5, height: 2)
      string.append(
        NSAttributedString(
          string: ". ",
          attributes: [
            .font: font1,
            .underlineStyle: NSUnderlineStyle.thick.rawValue,
            .shadow: shadow,
          ]))
      string.append(
        NSAttributedString(
          string: " .",
          attributes: [
            .font: font2,
            .underlineStyle: NSUnderlineStyle.thick.rawValue,
            .underlineColor: UIColor.blue,
            .shadow: shadow,
          ]))
      let tf = STUTextFrame(
        STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
        size: CGSize(width: 100, height: 100), displayScale: 2)
      assertSnapshot(
        of: self.image(tf, tf.range(forRangeInOriginalString: NSRange(1...2))),
        as: .image, named: "thick_black_blue_shadow")
    }

    do {
      let string = NSMutableAttributedString()
      let shadow = NSShadow()
      shadow.shadowOffset = CGSize(width: -5, height: -2)
      shadow.shadowBlurRadius = 0.5
      string.append(
        NSAttributedString(
          string: ". ",
          attributes: [
            .font: font2,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .shadow: shadow,
          ]))
      string.append(
        NSAttributedString(
          string: " .",
          attributes: [
            .font: font2,
            .underlineStyle: NSUnderlineStyle.thick.rawValue,
          ]))
      let tf = STUTextFrame(
        STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
        size: CGSize(width: 100, height: 100), displayScale: 2)
      assertSnapshot(
        of: self.image(tf, tf.range(forRangeInOriginalString: NSRange(1...2))),
        as: .image, named: "shadow_single_thick")
    }
  }

  @Test
  func `Partial ligature image bounds`() {
    let font = UIFont(name: "HoeflerText-Regular", size: 18)!
    // Let's use the opportunity to also test highlighting the partial ligatures with a shadow.
    let shadow = NSShadow()
    shadow.shadowOffset = CGSize(width: 3, height: 3)
    shadow.shadowBlurRadius = 0
    let options = STUTextFrame.DrawingOptions()
    options.highlightStyle = STUTextHighlightStyle { b in
      b.setShadow(
        offset: CGSize(width: 3, height: 3),
        blurRadius: 0, color: nil)
    }
    let tf = STUTextFrame(
      STUShapedString(NSAttributedString(string: "ffiffk", attributes: [.font: font])),
      size: CGSize(width: 100, height: 100), displayScale: nil)
    assertSnapshot(
      of: self.image(
        tf, tf.range(forRangeInOriginalString: NSRange(2...3)),
        options),
      as: .image.platformReference, named: "if_with_shadow")
  }

  @Test
  func `Stroke image bounds`() {
    let font = UIFont(name: "HelveticaNeue", size: 32)!
    let string = NSAttributedString(
      string: "LL",
      attributes: [
        .font: font,
        .foregroundColor: UIColor.lightGray,
        .strokeWidth: -1,
        .strokeColor: UIColor.blue,
      ])
    let tf = STUTextFrame(
      STUShapedString(string, defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 100, height: 100), displayScale: 2)

    assertSnapshot(of: self.image(tf), as: .image, named: "LL_stroked")

    let options = STUTextFrame.DrawingOptions()
    options.highlightStyle = STUTextHighlightStyle { b in
      b.setStroke(width: 0, color: UIColor.clear, doNotFill: false)
    }
    assertSnapshot(of: self.image(tf, nil, options), as: .image.platformReference, named: "LL_unstroked")

    options.highlightRange = STUTextRange(range: NSRange(1...1), type: .rangeInOriginalString)
    options.highlightStyle = STUTextHighlightStyle { b in
      b.setStroke(width: 1.5, color: UIColor.cyan, doNotFill: true)
    }
    assertSnapshot(of: self.image(tf, nil, options), as: .image, named: "LL_differently_stroked")
  }

  // TODO
}
