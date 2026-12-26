// Copyright 2018 Stephan Tolksdorf

import STULabel.DynamicTypeFontScaling
import Testing

private final class LabelWithOverridePreferredContentSizeCategory: UILabel {
  var preferredContentSizeCategory: UIContentSizeCategory = .unspecified {
    didSet {
      traitOverrides.preferredContentSizeCategory = preferredContentSizeCategory
      updateTraitsIfNeeded()
    }
  }
}

private final class STULabelWithOverridePreferredContentSizeCategory: STULabel {
  var preferredContentSizeCategory: UIContentSizeCategory = .unspecified {
    didSet {
      traitOverrides.preferredContentSizeCategory = preferredContentSizeCategory
      updateTraitsIfNeeded()
    }
  }
}

@MainActor
struct DynamicTypeFontScalingTests {

  @Test
  func `default fonts use each layer's rendering environment`() {
    let largeTraits = UITraitCollection(preferredContentSizeCategory: .large)
    let accessibilityTraits = UITraitCollection {
      $0.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
      #if targetEnvironment(macCatalyst)
      $0.legibilityWeight = .bold
      #endif
    }

    let largeLayer = STULabelLayer()
    largeLayer.renderingTraitCollection = largeTraits
    largeLayer.text = "Large"
    let largeFont = largeLayer.font
    #expect(
      largeFont
        == UIFont.preferredFont(forTextStyle: .body, compatibleWith: largeTraits))
    #expect(largeLayer.font === largeFont)

    let accessibilityLayer = STULabelLayer()
    accessibilityLayer.renderingTraitCollection = accessibilityTraits
    accessibilityLayer.text = "Accessibility"
    let accessibilityFont = accessibilityLayer.font
    #expect(
      accessibilityFont
        == UIFont.preferredFont(forTextStyle: .body, compatibleWith: accessibilityTraits))
    #expect(accessibilityLayer.font === accessibilityFont)
    #expect(accessibilityFont != largeFont)
  }

  @Test
  func `plain and partially attributed text share the trait-correct default font`() {
    let traits = UITraitCollection(
      preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
    let expectedFont = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits)
    let explicitFont = UIFont.systemFont(ofSize: 13)
    let layer = STULabelLayer()
    layer.renderingTraitCollection = traits

    layer.text = "Plain"
    #expect(layer.font == expectedFont)
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont == expectedFont)

    layer.attributedText = NSAttributedString([
      ("Default", [:]),
      (" explicit", [.font: explicitFont]),
    ])
    #expect(layer.font == expectedFont)
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont == expectedFont)
    #expect(
      layer.attributedText.attribute(.font, at: 8, effectiveRange: nil) as? UIFont == explicitFont)
  }

  @Test
  func missingDefaultsPreserveAdjacentLinksAndExplicitStyles() {
    let traits = UITraitCollection(preferredContentSizeCategory: .extraExtraLarge)
    let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits)
    let fixed = UIFont.systemFont(ofSize: 13)
    let text = NSAttributedString([
      ("A", [.link: "first"]),
      ("B", [.link: "second"]),
      ("C", [.foregroundColor: UIColor.red]),
      ("D", [.font: fixed]),
      ("E", [.font: fixed, .foregroundColor: UIColor.blue]),
    ])
    let expected = NSAttributedString([
      ("A", [.link: "first", .font: body, .foregroundColor: UIColor.label]),
      ("B", [.link: "second", .font: body, .foregroundColor: UIColor.label]),
      ("C", [.font: body, .foregroundColor: UIColor.red]),
      ("D", [.font: fixed, .foregroundColor: UIColor.label]),
      ("E", [.font: fixed, .foregroundColor: UIColor.blue]),
    ])
    let layer = STULabelLayer()
    layer.renderingTraitCollection = traits
    layer.attributedText = text
    #expect(layer.attributedText == expected)
    let prerenderer = STULabelPrerenderer(traitCollection: traits)
    prerenderer.attributedText = text
    #expect(prerenderer.shapedText.attributedString == expected)
    #expect(prerenderer.attributedText == text)
  }

  @Test
  func `enabling font adjustment immediately applies the current category`() {
    let largeTraits = UITraitCollection(preferredContentSizeCategory: .large)
    let accessibilityCategory = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
    let accessibilityTraits = UITraitCollection(
      preferredContentSizeCategory: accessibilityCategory)
    let label = STULabelWithOverridePreferredContentSizeCategory()
    label.preferredContentSizeCategory = .large
    label.text = "Default"
    let largeFont = label.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
    #expect(
      largeFont
        == UIFont.preferredFont(forTextStyle: .body, compatibleWith: largeTraits))

    label.preferredContentSizeCategory = accessibilityCategory
    #expect(
      label.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont == largeFont)

    label.adjustsFontForContentSizeCategory = true
    let expectedFont = UIFont.preferredFont(
      forTextStyle: .body, compatibleWith: accessibilityTraits)
    #expect(label.font == expectedFont)
    #expect(
      label.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont == expectedFont)

    label.adjustsFontForContentSizeCategory = false
    label.preferredContentSizeCategory = .large
    #expect(label.font == expectedFont)
    label.text = "Replacement"
    #expect(
      label.font == UIFont.preferredFont(forTextStyle: .body, compatibleWith: largeTraits))

    let explicitFont = UIFont.systemFont(ofSize: 13)
    let attributedLabel = STULabelWithOverridePreferredContentSizeCategory()
    attributedLabel.preferredContentSizeCategory = .large
    attributedLabel.attributedText = NSAttributedString([
      ("Default", [:]),
      (" explicit", [.font: explicitFont]),
    ])
    attributedLabel.preferredContentSizeCategory = accessibilityCategory
    attributedLabel.adjustsFontForContentSizeCategory = true
    #expect(
      attributedLabel.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        == expectedFont)
    #expect(
      attributedLabel.attributedText.attribute(.font, at: 8, effectiveRange: nil) as? UIFont
        == explicitFont)

    attributedLabel.adjustsFontForContentSizeCategory = false
    attributedLabel.preferredContentSizeCategory = .large
    #expect(
      attributedLabel.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        == expectedFont)
    attributedLabel.text = "Replacement"
    #expect(
      attributedLabel.font
        == UIFont.preferredFont(forTextStyle: .body, compatibleWith: largeTraits))
  }

  enum TextSource: CaseIterable {
    case plain, attributed, shaped, prerendered
  }

  @Test(arguments: TextSource.allCases)
  func explicitFontsAssignedAfterEnablingAdjustment(_ source: TextSource) {
    let label = STULabelWithOverridePreferredContentSizeCategory()
    label.preferredContentSizeCategory = .accessibilityExtraLarge
    label.adjustsFontForContentSizeCategory = true

    let small = UITraitCollection(preferredContentSizeCategory: .small)
    let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: small)
    let metrics = UIFontMetrics(forTextStyle: .headline)
    let base = UIFont.systemFont(ofSize: 20)
    func capped(_ traits: UITraitCollection) -> UIFont {
      metrics.scaledFont(for: base, maximumPointSize: 22, compatibleWith: traits)
    }
    let text = NSAttributedString([
      ("A", [.font: font]),
      ("B", [.font: capped(small)]),
    ])
    switch source {
    case .plain:
      label.font = font
      label.text = "A"
    case .attributed:
      label.attributedText = text
    case .shaped:
      label.shapedText = STUShapedString(text)
    case .prerendered:
      let prerenderer = STULabelPrerenderer(traitCollection: label.traitCollection)
      prerenderer.attributedText = text
      prerenderer.setSize(CGSize(width: 200, height: 100), contentInsets: .zero, options: [])
      prerenderer.render()
      label.configure(with: prerenderer)
    }

    func assignedFont(at index: Int) -> UIFont? {
      label.attributedText.attribute(.font, at: index, effectiveRange: nil) as? UIFont
    }
    #expect(assignedFont(at: 0) == font)
    if source != .plain { #expect(assignedFont(at: 1) == capped(small)) }

    label.preferredContentSizeCategory = .extraExtraExtraLarge
    let traits = label.traitCollection
    #expect(assignedFont(at: 0) == UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits))
    if source != .plain { #expect(assignedFont(at: 1) == capped(traits)) }
  }

  @Test(arguments: [false, true])
  func `replacement text retires an implicit font preserved across a trait change`(
    readBeforeChange: Bool
  ) {
    let largeTraits = UITraitCollection(preferredContentSizeCategory: .large)
    let accessibilityTraits = UITraitCollection(
      preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
    let accessibilityFont = UIFont.preferredFont(
      forTextStyle: .body, compatibleWith: accessibilityTraits)
    let layer = STULabelLayer()
    layer.renderingTraitCollection = largeTraits
    layer.text = "Initial"
    let largeFont = UIFont.preferredFont(forTextStyle: .body, compatibleWith: largeTraits)
    if readBeforeChange {
      #expect(layer.font == largeFont)
      _ = layer.attributedText
    }

    layer.renderingTraitCollection = accessibilityTraits
    #expect(layer.font == largeFont)
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont == largeFont)

    layer.text = "Replacement"
    #expect(layer.font == accessibilityFont)
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        == accessibilityFont)
  }

  @Test
  func `an attributed default does not become the replacement plain text font`() {
    let largeTraits = UITraitCollection(preferredContentSizeCategory: .large)
    let accessibilityTraits = UITraitCollection(
      preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
    let largeFont = UIFont.preferredFont(forTextStyle: .body, compatibleWith: largeTraits)
    let accessibilityFont = UIFont.preferredFont(
      forTextStyle: .body, compatibleWith: accessibilityTraits)
    let explicitFont = UIFont.systemFont(ofSize: 13)
    let layer = STULabelLayer()
    layer.renderingTraitCollection = largeTraits
    layer.attributedText = NSAttributedString([
      ("Default", [:]),
      (" explicit", [.font: explicitFont]),
    ])
    _ = layer.shapedText

    layer.renderingTraitCollection = accessibilityTraits
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont == largeFont)

    layer.text = "Plain replacement"
    #expect(layer.font == accessibilityFont)

    layer.attributedText = NSAttributedString([
      ("New default", [:]),
      (" explicit", [.font: explicitFont]),
    ])
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        == accessibilityFont)
    #expect(
      layer.attributedText.attribute(.font, at: 11, effectiveRange: nil) as? UIFont
        == explicitFont)
  }

  @Test
  func `explicit fonts survive trait changes and replacement text`() {
    let largeTraits = UITraitCollection(preferredContentSizeCategory: .large)
    let accessibilityTraits = UITraitCollection(
      preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
    let explicitFont = UIFont.systemFont(ofSize: 13)
    let layer = STULabelLayer()
    layer.renderingTraitCollection = largeTraits
    layer.font = explicitFont
    layer.text = "Initial"
    _ = layer.attributedText

    layer.renderingTraitCollection = accessibilityTraits
    layer.text = "Replacement"
    #expect(layer.font === explicitFont)
    #expect(
      layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        === explicitFont)

    layer.attributedText = NSAttributedString(
      string: "Attributed", attributes: [.font: explicitFont])
    layer.renderingTraitCollection = largeTraits
    layer.text = "Plain replacement"
    #expect(layer.font === explicitFont)
  }

  @Test(arguments: [false, true], [false, true])
  func `Prerendered defaults follow the consuming rendering environment`(
    matchingTraits: Bool, partiallyAttributed: Bool
  ) {
    let prerendererTraits = UITraitCollection(
      preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
    let consumerTraits = matchingTraits
      ? prerendererTraits
      : UITraitCollection(preferredContentSizeCategory: .large)
    let explicitFont = UIFont.systemFont(ofSize: 13)
    let attributedText = partiallyAttributed
      ? NSAttributedString([
        ("Implicit", [:]),
        (" explicit", [.font: explicitFont]),
      ])
      : NSAttributedString(string: "Implicit")

    let prerenderer = STULabelPrerenderer(traitCollection: prerendererTraits)
    prerenderer.attributedText = attributedText
    prerenderer.setSize(
      CGSize(width: 1_000, height: 1_000), contentInsets: .zero, options: [])
    prerenderer.render()
    let prerenderedText = prerenderer.shapedText.attributedString
    let prerendererFont = UIFont.preferredFont(
      forTextStyle: .body, compatibleWith: prerendererTraits)
    #expect(
      prerenderedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        == prerendererFont)
    #expect(
      prerenderedText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        === UIColor.label)

    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 1_000, height: 1_000))
    label.traitOverrides.preferredContentSizeCategory = consumerTraits.preferredContentSizeCategory
    label.updateTraitsIfNeeded()
    label.configure(with: prerenderer)

    let expectedFont = UIFont.preferredFont(forTextStyle: .body, compatibleWith: consumerTraits)
    #expect(label.font == expectedFont)
    #expect(
      label.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        == expectedFont)
    #expect(
      label.attributedText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        === UIColor.label)
    if partiallyAttributed {
      #expect(
        label.attributedText.attribute(.font, at: 9, effectiveRange: nil) as? UIFont
          === explicitFont)
    }

    let direct = STULabelLayer()
    direct.renderingTraitCollection = consumerTraits
    direct.attributedText = attributedText
    let fittingSize = CGSize(width: 1_000, height: 1_000)
    #expect(label.sizeThatFits(fittingSize) == direct.sizeThatFits(fittingSize))

    label.traitOverrides.preferredContentSizeCategory = .extraExtraExtraLarge
    label.updateTraitsIfNeeded()
    label.text = "Replacement"
    let replacementTraits = UITraitCollection(
      preferredContentSizeCategory: .extraExtraExtraLarge)
    #expect(
      label.font
        == UIFont.preferredFont(forTextStyle: .body, compatibleWith: replacementTraits))
  }

  @Test
  func `canonical content size categories are decoded correctly`() {
    let categories: [UIContentSizeCategory] = [
      .extraSmall,
      .small,
      .medium,
      .large,
      .extraLarge,
      .extraExtraLarge,
      .extraExtraExtraLarge,
      .accessibilityMedium,
      .accessibilityLarge,
      .accessibilityExtraLarge,
      .accessibilityExtraExtraLarge,
      .accessibilityExtraExtraExtraLarge,
    ]
    let font = UIFont.preferredFont(
      forTextStyle: .caption2,
      compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))

    for category in categories {
      let expectedFont = UIFont.preferredFont(
        forTextStyle: .caption2,
        compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
      #expect(font.stu_fontAdjusted(forContentSizeCategory: category) == expectedFont)
    }
  }

  @Test
  func `adjusted font respects the content size category`() {
    let fixedFont = UIFont.systemFont(ofSize: 16)

    #expect(fixedFont == fixedFont.stu_fontAdjusted(forContentSizeCategory: .extraLarge))
    // The second call tests a different code path.
    #expect(fixedFont == fixedFont.stu_fontAdjusted(forContentSizeCategory: .extraLarge))

    #expect(
      fixedFont
        == fixedFont.stu_fontAdjusted(
          forContentSizeCategory:
            UIContentSizeCategory(rawValue: "doesn't exist")))

    let preferredFont = UIFont.preferredFont(
      forTextStyle: .caption2,
      compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
    let label = LabelWithOverridePreferredContentSizeCategory()

    label.adjustsFontForContentSizeCategory = true
    label.preferredContentSizeCategory = .large
    label.font = preferredFont
    label.preferredContentSizeCategory = .extraExtraLarge
    #expect(label.font == UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: label.traitCollection))
    #expect(label.font == preferredFont.stu_fontAdjusted(forContentSizeCategory: .extraExtraLarge))
    #expect(label.font == preferredFont.stu_fontAdjusted(forContentSizeCategory: .extraExtraLarge))
    label.preferredContentSizeCategory = .extraSmall
    #expect(label.font == preferredFont.stu_fontAdjusted(forContentSizeCategory: .extraSmall))

    // UILabel no longer scales a preferred font after its size is changed.
    let preferredFont2 = UIFont.preferredFont(
      forTextStyle: .body,
      compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
    let preferredFont3 = preferredFont2.withSize(32)
    label.preferredContentSizeCategory = .large
    label.font = preferredFont3
    label.preferredContentSizeCategory = .extraSmall
    #expect(label.font == preferredFont3)

    label.preferredContentSizeCategory = .large
    #expect(label.font == preferredFont3)

    // UILabel scales preferred fonts with a changed symbolic trait.
    let italicPreferredFont = UIFont(
      descriptor: preferredFont2.fontDescriptor
        .withSymbolicTraits([.traitItalic])!,
      size: preferredFont2.pointSize)
    label.font = italicPreferredFont
    label.preferredContentSizeCategory = .extraSmall
    #expect(label.font == italicPreferredFont.stu_fontAdjusted(forContentSizeCategory: .extraSmall))
    // The adjusted font encodes the text style needed for UIKit to scale it.
    #expect(
      italicPreferredFont.stu_fontAdjusted(forContentSizeCategory: .extraSmall)
        == UIFont.preferredFont(
          forTextStyle: italicPreferredFont.fontDescriptor
            .object(forKey: .textStyle)
            as! UIFont.TextStyle,
          compatibleWith: UITraitCollection(
            preferredContentSizeCategory: .extraSmall)))

    let scaledPreferredFont =
      UIFontMetrics(forTextStyle: .body)
      .scaledFont(
        for: preferredFont2, maximumPointSize: 25,
        compatibleWith: UITraitCollection(preferredContentSizeCategory: .extraSmall))

    label.preferredContentSizeCategory = .extraSmall
    label.font = scaledPreferredFont
    label.preferredContentSizeCategory = .large
    // UIKit preserves maximum-point-size metadata, so these visually identical fonts are no
    // longer equal on current systems.
    #expect(label.font.pointSize == preferredFont2.pointSize)
    #expect(
      scaledPreferredFont.stu_fontAdjusted(forContentSizeCategory: .large).pointSize
        == preferredFont2.pointSize)
    label.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
    let cappedBody = UIFontMetrics(forTextStyle: .body)
      .scaledFont(for: preferredFont2, maximumPointSize: 25, compatibleWith: label.traitCollection)
    #expect(label.font.pointSize == cappedBody.pointSize)
    #expect(
      label.font.pointSize
        == scaledPreferredFont.stu_fontAdjusted(forContentSizeCategory: .large)
        .stu_fontAdjusted(
          forContentSizeCategory:
            .accessibilityExtraExtraExtraLarge
        ).pointSize)

    label.preferredContentSizeCategory = .large

    let helvetica = UIFont(name: "HelveticaNeue", size: 20)!
    let headline = UIFontMetrics(forTextStyle: .headline)
    let scaledHelvetica = headline
      .scaledFont(
        for: helvetica,
        compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
    #expect(scaledHelvetica.pointSize == 20)
    label.font = scaledHelvetica

    label.font = scaledHelvetica
    label.preferredContentSizeCategory = .extraExtraLarge
    #expect(label.font == headline.scaledFont(for: helvetica, compatibleWith: label.traitCollection))
    #expect(
      label.font == scaledHelvetica.stu_fontAdjusted(forContentSizeCategory: .extraExtraLarge))
    #expect(
      label.font == scaledHelvetica.stu_fontAdjusted(forContentSizeCategory: .extraExtraLarge))

    label.preferredContentSizeCategory = .large

    let scaledHelvetica2 = headline
      .scaledFont(
        for: helvetica, maximumPointSize: 22,
        compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
    #expect(scaledHelvetica2.pointSize == 20)

    // UIFont isEqual doesn't compare the text style and maximum point size
    // (which is problematic), but UILabel uses it to optimize invalidation when assigning to the
    // font property (which is arguably a bug), so we set the font first to some unequal value.
    label.font = fixedFont
    label.font = scaledHelvetica2
    label.preferredContentSizeCategory = .extraExtraExtraLarge
    let cappedHeadline = headline.scaledFont(
      for: helvetica, maximumPointSize: 22, compatibleWith: label.traitCollection)
    #expect(label.font == cappedHeadline)
    #expect(
      label.font == scaledHelvetica2.stu_fontAdjusted(forContentSizeCategory: .extraExtraExtraLarge)
    )
    #expect(
      label.font == scaledHelvetica2.stu_fontAdjusted(forContentSizeCategory: .extraExtraExtraLarge)
    )

    label.preferredContentSizeCategory = .small
    label.font = fixedFont
    label.font = scaledHelvetica
    label.preferredContentSizeCategory = .extraExtraLarge
    #expect(label.font == headline.scaledFont(for: helvetica, compatibleWith: label.traitCollection))
    #expect(
      label.font == scaledHelvetica.stu_fontAdjusted(forContentSizeCategory: .extraExtraLarge))
    label.font = nil
  }

  @Test
  func alternatingFontsPreserveOtherAttributesAndPartialRunBoundaries() {
    let small = UITraitCollection(preferredContentSizeCategory: .extraSmall)
    let fonts = [
      UIFont.preferredFont(forTextStyle: .body, compatibleWith: small),
      UIFont.systemFont(ofSize: 17),
      UIFont.preferredFont(forTextStyle: .headline, compatibleWith: small),
      UIFont.monospacedSystemFont(ofSize: 14, weight: .bold),
      UIFont.preferredFont(forTextStyle: .title1, compatibleWith: small),
    ]
    let text = NSMutableAttributedString()
    let expected = NSMutableAttributedString()
    for i in 0..<16 {
      let font = fonts[i % fonts.count]
      let link = "link \(i)"
      let adjusted = font.stu_fontAdjusted(forContentSizeCategory: .extraLarge)
      text.append(NSAttributedString(string: "abc", attributes: [.font: font, .link: link]))
      expected.append(NSAttributedString(string: "abc", attributes: [.font: adjusted, .link: link]))
    }
    let original = NSAttributedString(attributedString: text)
    let copy = text.stu_copyWithFontsAdjusted(forContentSizeCategory: .extraLarge)
    #expect(copy == expected)
    #expect(copy !== text)
    #expect(text == original)
    for i in [0, text.length - 1] {
      expected.setAttributes(text.attributes(at: i, effectiveRange: nil), range: NSRange(location: i, length: 1))
    }
    text.stu_adjustFonts(in: NSRange(1..<(text.length - 1)), forContentSizeCategory: .extraLarge)
    #expect(text == expected)
  }

  @Test
  func `attributed string fonts respect the content size category`() {
    let category: UIContentSizeCategory = .extraSmall
    let traitCollection = UITraitCollection(preferredContentSizeCategory: category)
    let font1 = UIFont.preferredFont(forTextStyle: .body)
    let scaledFont1 = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traitCollection)
    let font2 = UIFont.preferredFont(forTextStyle: .title1)
    let scaledFont2 = UIFont.preferredFont(forTextStyle: .title1, compatibleWith: traitCollection)
    let fixedFont = UIFont.systemFont(ofSize: 16)

    let string1 = NSAttributedString()
    #expect(string1 === string1.stu_copyWithFontsAdjusted(forContentSizeCategory: category))
    let string2 = NSAttributedString(string: "test")
    #expect(string2 === string2.stu_copyWithFontsAdjusted(forContentSizeCategory: category))
    let string3 = NSAttributedString(string: "test", attributes: [.font: fixedFont])
    #expect(string3 === string3.stu_copyWithFontsAdjusted(forContentSizeCategory: category))

    #expect(
      NSAttributedString(string: "Test", attributes: [.font: font1])
        .stu_copyWithFontsAdjusted(forContentSizeCategory: category)
        == NSAttributedString(string: "Test", attributes: [.font: scaledFont1]))

    let string = NSMutableAttributedString()
    #expect(string !== string.stu_copyWithFontsAdjusted(forContentSizeCategory: category))
    string.stu_adjustFonts(in: NSRange(), forContentSizeCategory: category)

    string.append(NSAttributedString(string: "a", attributes: [.font: fixedFont]))
    string.append(
      NSAttributedString(
        string: "b",
        attributes: [
          .font: fixedFont,
          .foregroundColor: UIColor.red,
        ]))
    let string4 = string.copy() as! NSAttributedString
    #expect(string4 === string4.stu_copyWithFontsAdjusted(forContentSizeCategory: category))
    string.stu_adjustFonts(in: NSRange(0..<string.length), forContentSizeCategory: category)
    #expect(string == string4)

    string.append(NSAttributedString(string: "c", attributes: [.font: font1]))
    string.append(NSAttributedString(string: "d", attributes: [.font: font2]))
    string.append(
      NSAttributedString(
        string: "e",
        attributes: [
          .font: font2,
          .foregroundColor: UIColor.red,
        ]))
    string.append(NSAttributedString(string: "f"))

    string.stu_adjustFonts(in: NSRange(2..<6), forContentSizeCategory: category)
    #expect(string.string == "abcdef")
    #expect(string.attribute(.font, at: 2, effectiveRange: nil) as! UIFont == scaledFont1)
    #expect(string.attribute(.font, at: 3, effectiveRange: nil) as! UIFont == scaledFont2)
    #expect(
      (string.attributes(at: 4, effectiveRange: nil) as NSObject).isEqual(
        ([NSAttributedString.Key.font: scaledFont2, .foregroundColor: UIColor.red]) as NSObject))
    #expect((string.attributes(at: 5, effectiveRange: nil) as NSObject).isEqual(([:]) as NSObject))

  }
}
