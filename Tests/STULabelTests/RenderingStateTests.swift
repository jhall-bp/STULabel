import Foundation
import STULabelSwift
import Testing
import UIKit

nonisolated private struct PreviewAccentTrait: UITraitDefinition {
  static let defaultValue = 0
}

nonisolated private final class RenderingObservations: @unchecked Sendable {
  private let lock = NSLock()
  private var values: [(scale: CGFloat, traits: UITraitCollection, linkColor: UIColor?)] = []

  func draw(_ parameters: STULabelDrawingBlockParameters) {
    lock.withLock {
      values.append((abs(parameters.context.ctm.a), UITraitCollection.current, parameters.options?.overrideLinkColor))
    }
    parameters.draw()
  }

  func take() -> [(scale: CGFloat, traits: UITraitCollection, linkColor: UIColor?)] {
    lock.withLock {
      let result = values
      values.removeAll()
      return result
    }
  }
}

@MainActor
struct RenderingStateTests {
  @Test(arguments: ["", nil] as [String?], [false, true])
  func changingTraitsWhileEmptyDiscardsTheCachedDefaultFont(
    emptyText: String?, resetFont: Bool
  ) throws {
    let layer = STULabelLayer()
    layer.renderingTraitCollection = UITraitCollection { $0.preferredContentSizeCategory = .small }
    layer.text = "Old"
    let old = try #require(layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)

    layer.text = emptyText
    if resetFont { layer.font = nil }
    layer.renderingTraitCollection = UITraitCollection {
      $0.preferredContentSizeCategory = .accessibilityExtraLarge
      #if targetEnvironment(macCatalyst)
      // Category changes alone can leave the preferred body font unchanged on Mac.
      $0.legibilityWeight = .bold
      #endif
    }

    let expected = UIFont.preferredFont(forTextStyle: .body, compatibleWith: layer.renderingTraitCollection)
    try #require(old != expected)
    #expect(layer.font == expected)
    layer.text = "Replacement"
    let actual = layer.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
    #expect(actual == expected)
  }

  @Test(arguments: [false, true])
  func reassigningTheOriginalTextReplacesStyleEdits(afterReadingCache: Bool) {
    let layer = STULabelLayer()
    let font = UIFont.systemFont(ofSize: 20)
    let text = NSAttributedString(string: "Original", attributes: [.font: font, .foregroundColor: UIColor.red])
    layer.attributedText = text
    layer.font = .systemFont(ofSize: 42)
    layer.textColor = .blue
    layer.textAlignment = .right
    if afterReadingCache { _ = layer.attributedText }
    layer.attributedText = text

    #expect(layer.font == font)
    #expect(layer.textColor == .red)
    #expect(layer.textAlignment == .natural)
    #expect(layer.attributedText == text)
  }

  @Test
  func fontAndColorGapsAreIndependentAcrossStyleRuns() {
    checkAttributeGaps(varyFont: false)
    checkAttributeGaps(varyFont: true)
  }

  private func checkAttributeGaps(varyFont: Bool) {
    let layer = STULabelLayer()
    layer.renderingTraitCollection = UITraitCollection(preferredContentSizeCategory: .accessibilityLarge)
    let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: layer.renderingTraitCollection)
    let regular = UIFont.systemFont(ofSize: 13)
    let bold = UIFont.boldSystemFont(ofSize: 13)
    let parts = ["A", "🌍", "e\u{301}", "文"]
    // Cover every combination of presence and absence, including overlapping gaps.
    for fonts in 0..<(1 << parts.count) {
      for colors in 0..<(1 << parts.count) {
        let input = NSMutableAttributedString()
        let expected = NSMutableAttributedString()
        for (i, part) in parts.enumerated() {
          var attributes: StringAttributes = [.underlineStyle: i % 2]
          if fonts & (1 << i) != 0 { attributes[.font] = varyFont && i % 2 == 1 ? bold : regular }
          if colors & (1 << i) != 0 { attributes[.foregroundColor] = UIColor.red }
          input.append(NSAttributedString(string: part, attributes: attributes))
          attributes[.font] = attributes[.font] ?? body
          attributes[.foregroundColor] = attributes[.foregroundColor] ?? UIColor.label
          expected.append(NSAttributedString(string: part, attributes: attributes))
        }
        let snapshot = NSAttributedString(attributedString: input)
        layer.attributedText = snapshot
        #expect(layer.attributedText == expected, "Font mask \(fonts), color mask \(colors), varying font \(varyFont)")
        #expect(input == snapshot)
      }
    }
  }

  @Test
  func fullyStyledTextKeepsImmutableInputAndCopiesMutableInput() {
    let text = NSAttributedString([
      ("First", [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: UIColor.blue]),
      (" second", [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.label]),
    ])
    let layer = STULabelLayer()
    layer.attributedText = text
    #expect(layer.attributedText === text)

    let mutable = NSMutableAttributedString(attributedString: text)
    layer.attributedText = mutable
    mutable.removeAttribute(.font, range: NSRange(0..<mutable.length))
    #expect(layer.attributedText == text)
  }

  @Test
  func resettingAnAttributedColorPreservesParagraphStyles() throws {
    let layer = STULabelLayer()
    let paragraph = NSMutableParagraphStyle()
    paragraph.headIndent = 7
    let input = NSMutableAttributedString(string: "A\nB", attributes: [.foregroundColor: UIColor.red])
    input.addAttributes([.paragraphStyle: paragraph, .foregroundColor: UIColor.blue], range: NSRange(2..<3))
    layer.attributedText = input
    layer.textColor = nil
    layer.textAlignment = .center
    let output = try #require(layer.attributedText)
    #expect(layer.textColor == .label)
    for i in [0, 2] {
      #expect(output.attribute(.foregroundColor, at: i, effectiveRange: nil) as? UIColor == .label)
      let style = try #require(output.attribute(.paragraphStyle, at: i, effectiveRange: nil) as? NSParagraphStyle)
      #expect(style.alignment == .center)
      #expect(style.headIndent == (i == 0 ? 0 : 7))
    }
    #expect(paragraph.alignment == .natural)
  }

  @Test(arguments: [false, true])
  func clearingTextWorksAcrossRepresentations(afterReadingCache: Bool) {
    let layer = STULabelLayer()
    layer.attributedText = NSAttributedString(string: "Attributed")
    layer.text = nil
    #expect(layer.text.isEmpty)
    #expect(layer.attributedText.length == 0)

    layer.text = "Plain"
    if afterReadingCache { _ = layer.attributedText }
    layer.attributedText = nil
    #expect(layer.text.isEmpty)

    layer.text = "Shaped"
    if afterReadingCache { _ = layer.shapedText }
    layer.shapedText = nil
    #expect(layer.text.isEmpty)
    #expect(layer.shapedText.length == 0)
  }

  @Test(arguments: [false, true])
  func replacingPreparedContentUsesThePrerenderedText(matchingTraits: Bool) {
    let targetTraits = UITraitCollection {
      $0.userInterfaceStyle = .dark
      $0.displayScale = 1
    }
    let sourceTraits = matchingTraits ? targetTraits : UITraitCollection {
      $0.userInterfaceStyle = .light
      $0.displayScale = 1
    }
    let layer = STULabelLayer()
    layer.renderingTraitCollection = targetTraits
    layer.text = "Previous content"
    // Preparing text without displaying it is useful during a cell's sizing pass.
    _ = layer.shapedText

    let prerenderer = STULabelPrerenderer(traitCollection: sourceTraits)
    prerenderer.attributedText = NSAttributedString(string: "Replacement content")
    prerenderer.setSize(CGSize(width: 300, height: 80), contentInsets: .zero, options: [])
    prerenderer.render()
    layer.configure(with: prerenderer)

    #expect(layer.text == "Replacement content")
    #expect(layer.textFrame.originalAttributedString.string == "Replacement content")
  }

  @Test(arguments: [CGFloat(1), CGFloat(3)])
  func prerenderingReusesImagesAtTheRequestedRasterScale(rasterScale: CGFloat) {
    let traits = UITraitCollection {
      $0.userInterfaceStyle = .dark
      $0.displayScale = 3
    }
    let observations = RenderingObservations()
    let prerenderer = STULabelPrerenderer(traitCollection: traits)
    prerenderer.displayScale = rasterScale
    prerenderer.attributedText = NSAttributedString(string: "Prerendered content")
    prerenderer.setSize(CGSize(width: 300, height: 80), contentInsets: .zero, options: [])
    prerenderer.drawingBlock = { observations.draw($0) }
    prerenderer.render()
    #expect(observations.take().count == 1)

    let layer = STULabelLayer()
    layer.renderingTraitCollection = traits
    layer.configure(with: prerenderer)
    #expect(layer.contentsScale == rasterScale)
    #expect(layer.textFrame.textFrame === prerenderer.textFrame)
    #expect(layer.contents != nil)
    layer.displayIfNeeded()
    #expect(observations.take().isEmpty)
  }

  @Test
  func offscreenTilesKeepTheRequestedRasterScale() throws {
    let observations = RenderingObservations()
    let layer = STULabelLayer()
    layer.contentsScale = 3
    layer.bounds = CGRect(x: 0, y: 0, width: 200, height: 2400)
    layer.maximumNumberOfLines = 0
    layer.attributedText = NSAttributedString(
      string: String(repeating: "A line of text\n", count: 100),
      attributes: [.font: UIFont.systemFont(ofSize: 20)])
    layer.drawingBlock = { observations.draw($0) }
    layer.drawingBlockImageBounds = .viewBounds
    layer.display()
    let tiledContent = try #require(layer.sublayers?.first)
    _ = observations.take()
    tiledContent.layoutIfNeeded()
    tiledContent.display()

    let draws = observations.take()
    #expect(!draws.isEmpty)
    #expect(draws.allSatisfy { $0.scale == 3 })
  }

  @Test(.requiresWindow)
  func linkPreviewDrawingKeepsTheSourceEnvironment() throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 240, height: 120))
    let controller = UIViewController()
    window.rootViewController = controller
    window.makeKeyAndVisible()
    defer { window.isHidden = true }
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 200, height: 80))
    label.overrideUserInterfaceStyle = .dark
    label.traitOverrides[PreviewAccentTrait.self] = 7
    controller.view.addSubview(label)
    label.tintColor = .red
    label.attributedText = NSAttributedString(
      string: "Link",
      attributes: [.font: UIFont.systemFont(ofSize: 20),
                   .link: URL(string: "https://example.com")!])
    let observations = RenderingObservations()
    label.drawingBlock = { observations.draw($0) }
    label.layoutIfNeeded()
    label.layer.display()
    let sourceTraits = label.traitCollection
    let link = label.links[0]
    _ = observations.take()

    // Force layout for the next draw while the old link is still visible.
    let pending = RenderingObservations()
    label.text = "Replacement"
    label.drawingBlock = { pending.draw($0) }
    label.tintColor = .blue
    label.traitOverrides[PreviewAccentTrait.self] = 11
    try #require(label.links.count == 0)
    let preview = try #require(label.targetedPreview(for: link, dragItem: nil))

    let ambientTraits = UITraitCollection {
      $0.userInterfaceStyle = .light
      $0.displayScale = 1
      $0[PreviewAccentTrait.self] = 9
    }
    ambientTraits.performAsCurrent {
      _ = UIGraphicsImageRenderer(size: preview.view.bounds.size).image { context in
        preview.view.layer.render(in: context.cgContext)
      }
      #expect(UITraitCollection.current.userInterfaceStyle == .light)
      #expect(UITraitCollection.current[PreviewAccentTrait.self] == 9)
    }

    let draws = observations.take()
    #expect(!draws.isEmpty)
    #expect(pending.take().isEmpty)
    // UIKit's performAsCurrent may add private traits, so compare rendering dependencies
    // directly rather than requiring equality of the entire collection.
    for draw in draws {
      #expect(draw.linkColor == .red)
      #expect(draw.traits.userInterfaceStyle == .dark)
      #expect(draw.traits[PreviewAccentTrait.self] == 7)
      #expect(draw.traits.displayScale == sourceTraits.displayScale)
      #expect(draw.traits.displayGamut == sourceTraits.displayGamut)
      #expect(draw.traits.layoutDirection == sourceTraits.layoutDirection)
      #expect(draw.traits.preferredContentSizeCategory == sourceTraits.preferredContentSizeCategory)
      #expect(draw.traits.accessibilityContrast == sourceTraits.accessibilityContrast)
      #expect(draw.traits.legibilityWeight == sourceTraits.legibilityWeight)
      #expect(draw.traits.userInterfaceLevel == sourceTraits.userInterfaceLevel)
      #expect(draw.traits.horizontalSizeClass == sourceTraits.horizontalSizeClass)
      #expect(draw.traits.verticalSizeClass == sourceTraits.verticalSizeClass)
    }
  }
}
