import STULabelSwift
import Testing

@MainActor
private final class AccessibilityLinkDelegate: NSObject, STULabelDelegate {
  var activatedLink: STUTextLink?
  var activationPoint: CGPoint?

  func label(_ label: STULabel, link: STUTextLink, wasTappedAt point: CGPoint) {
    activatedLink = link
    activationPoint = point
  }
}

@MainActor
struct AccessibilityLinkTests {
  @Test
  func wideLinkSearchKeepsTheFirstClosestLinkAfterMovingTheText() throws {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = 6
    let text = NSMutableAttributedString()
    for i in 0..<40 {
      text.append(NSAttributedString(
        string: i.isMultiple(of: 3) ? "A much longer link\n" : "Link\n",
        attributes: [.link: "\(i)", .font: UIFont.systemFont(ofSize: 15), .paragraphStyle: paragraph]))
    }
    let renderer = STULabelPrerenderer(traitCollection: .current)
    renderer.maximumNumberOfLines = 0
    renderer.attributedText = text
    for top in [CGFloat(0), 21] {
      renderer.setMaxWidth(480, maxHeight: 2000, contentInsets: UIEdgeInsets(top: top, left: top, bottom: 0, right: 0))
      let links = renderer.links
      try #require(links.count == 40)
      for i in 0..<(links.count - 1) {
        let rect = links[i].bounds
        let midY = (rect.maxY + links[i + 1].bounds.minY) / 2
        for point in [CGPoint(x: rect.minX + 1, y: midY), CGPoint(x: rect.maxX + 30, y: rect.midY)] {
          let distances = (0..<links.count).map {
            links[$0].findRect(closestTo: point, maxDistance: .greatestFiniteMagnitude)!.distance
          }
          let closest = links[distances.firstIndex(of: distances.min()!)!]
          #expect(links.link(closestTo: point, maxDistance: .greatestFiniteMagnitude) === closest)
          #expect(links.link(closestTo: point, maxDistance: 0) == nil)
        }
      }
    }
  }

  @Test
  func linkIncludesItsLeadingStyleEvenWhenThatStyleHasNoInk() throws {
    let text = NSMutableAttributedString(
      string: "\u{200B}Open", attributes: [.link: "all", .font: UIFont.systemFont(ofSize: 18)])
    text.addAttribute(.foregroundColor, value: UIColor.red, range: NSRange(0..<1))
    let frame = STUTextFrame(STUShapedString(text), size: CGSize(width: 200, height: 40), displayScale: 2)
    let links = frame.rectsForAllLinksInTruncatedString(frameOrigin: .zero)
    try #require(links.count == 1)
    #expect(links[0].rangeInOriginalString == NSRange(0..<text.length))
    #expect(links[0].rangeInTruncatedString == NSRange(0..<text.length))
    #expect(links[0].rectCount == 1)
    #expect(links[0].bounds.width > 0)
  }

  @Test
  func separateAccessibilityParagraphsRespectWhichStringIsSpoken() {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 220, height: 150))
    label.maximumNumberOfLines = 0
    label.accessibilityElementParagraphSeparationCharacterThreshold = 0
    let scope = STUTruncationScope(
      maximumNumberOfLines: 1, lastLineTruncationMode: .end, truncationToken: NSAttributedString(string: "!"))
    let text = NSMutableAttributedString(
      string: "First\nSecond\nThird\n", attributes: [.stuTruncationScope: scope])
    text.append(NSAttributedString(string: "After"))
    label.attributedText = text
    label.layer.display()
    func spoken(_ original: Bool) -> [String] {
      label.accessibilityElementRepresentsUntruncatedText = original
      let container: UIAccessibilityElement = label.accessibilityElement
      return (container.accessibilityElements ?? []).compactMap { ($0 as? UIAccessibilityElement)?.accessibilityLabel }
    }
    #expect(spoken(false) == ["First!", "After"])
    #expect(spoken(true) == ["First", "Second", "Third", "After"])
  }

  @Test(arguments: [false, true])
  func nearestLinkRectangleMatchesAFullScanAfterMovingTheText(overlappingLines: Bool) throws {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = overlappingLines ? 0 : 6
    if overlappingLines { paragraph.maximumLineHeight = 12 }
    let text = NSMutableAttributedString()
    for i in 0..<36 {
      let size: CGFloat = overlappingLines && i.isMultiple(of: 3) ? 38 : 15
      text.append(NSAttributedString(
        string: i.isMultiple(of: 2) ? "Short\n" : "Longer link text\n",
        attributes: [.font: UIFont.systemFont(ofSize: size), .link: "one", .paragraphStyle: paragraph]))
    }
    let renderer = STULabelPrerenderer(traitCollection: .current)
    renderer.maximumNumberOfLines = 0
    renderer.attributedText = text
    let inset = UIEdgeInsets(top: 21, left: 11, bottom: 0, right: 0)
    for insets in [UIEdgeInsets.zero, inset] {
      renderer.setMaxWidth(480, maxHeight: 2500, contentInsets: insets)
      try #require(renderer.links.count == 1)
      let link = renderer.links[0]
      let rects = (0..<link.rectCount).map { link.rect(at: $0) }
      try #require(rects.count == 36)
      for (i, rect) in rects.enumerated() {
        let next = rects[min(i + 1, rects.count - 1)]
        for point in [CGPoint(x: rect.midX, y: rect.midY), CGPoint(x: rect.maxX + 7, y: rect.midY),
                      CGPoint(x: rect.minX, y: (rect.maxY + next.minY) / 2)] {
          let distances = rects.map { r in
            hypot(max(0, r.minX - point.x, point.x - r.maxX), max(0, r.minY - point.y, point.y - r.maxY))
          }
          let hit = try #require(link.findRect(closestTo: point, maxDistance: .greatestFiniteMagnitude))
          #expect(hit.index == distances.firstIndex(of: distances.min()!))
          #expect(abs(hit.distance - distances[hit.index]) < 1e-6)
          #expect(link.findRect(closestTo: point, maxDistance: 0)?.index == distances.firstIndex(of: 0))
        }
      }
    }
  }

  @Test
  func plainAccessibilityElementsDoNotKeepReleasedFramesAlive() {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
    label.text = "Plain text"
    label.layer.display()
    weak var frame: STUTextFrame?
    let element = autoreleasepool {
      frame = label.textFrame.textFrame
      let element = label.accessibilityElement
      label.releasesTextFrameAfterRendering = true
      return element
    }
    #expect(frame == nil)
    #expect(label.accessibilityElement === element)
  }

  @Test
  func wholeTextLinkActivatesAfterItsFrameIsReleased() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 60))
    let delegate = AccessibilityLinkDelegate()
    label.delegate = delegate
    label.attributedText = NSAttributedString(string: "Custom", attributes: [.link: NSNumber(value: 42)])
    weak var frame: STUTextFrame?
    let element = try autoreleasepool {
      // Publishing the displayed links also borrows the frame during display.
      label.layer.display()
      frame = label.textFrame.textFrame
      let element = try #require(firstAccessibilitySubelement(of: label.accessibilityElement))
      label.releasesTextFrameAfterRendering = true
      return element
    }
    #expect(frame == nil)
    #expect(element.accessibilityActivate())
    #expect(delegate.activatedLink === label.links[0])
  }

  @Test
  func unsupportedLinkWithoutADelegateDoesNotReportActivation() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 60))
    label.attributedText = NSAttributedString(string: "Custom", attributes: [.link: NSNumber(value: 42)])
    label.layer.display()
    let element = try #require(firstAccessibilitySubelement(of: label.accessibilityElement))
    #expect(!element.accessibilityActivate())
  }

  @Test
  func omittedRotorLinkPreservesTrimmedLabel() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 240, height: 100))
    label.maximumNumberOfLines = 0
    label.accessibilityElementSeparatesLinkElements = false
    let text = NSMutableAttributedString(string: "Visit here \n")
    text.addAttribute(.link, value: "visible", range: NSRange(6..<10))
    text.addAttribute(.link, value: "newline", range: NSRange(11..<12))
    label.attributedText = text
    label.layer.display()
    let element = try #require(firstAccessibilitySubelement(of: label.accessibilityElement))
    #expect(element.accessibilityLabel == "Visit here")
    let rotor = try #require(element.accessibilityCustomRotors?.first)
    let predicate = UIAccessibilityCustomRotorSearchPredicate()
    predicate.searchDirection = .next
    let first = try #require(rotor.itemSearchBlock(predicate))
    #expect((first.targetElement as? UIAccessibilityElement)?.accessibilityLabel == "here")
    predicate.currentItem = first
    #expect(rotor.itemSearchBlock(predicate) == nil)
  }

  @Test
  func paragraphSeparationCountsGraphemesInTheRepresentedText() {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
    label.maximumNumberOfLines = 0
    label.accessibilityElementParagraphSeparationCharacterThreshold = 4
    label.text = "A\n🇦🇺e\u{301}"
    #expect(!label.accessibilityElement.separatesParagraphs)
    label.text = "A\n🇦🇺e\u{301}B"
    #expect(label.accessibilityElement.separatesParagraphs)

    label.maximumNumberOfLines = 1
    label.accessibilityElementRepresentsUntruncatedText = false
    #expect(!label.accessibilityElement.separatesParagraphs)
    label.accessibilityElementRepresentsUntruncatedText = true
    #expect(label.accessibilityElement.separatesParagraphs)
  }

  @Test
  func dragDescriptorsFollowBothDragInteractionSetters() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 200, height: 50))
    label.attributedText = NSAttributedString(
      string: "Link", attributes: [.link: URL(string: "https://example.com")!])
    label.layer.display()
    func hasDragDescriptor() throws -> Bool {
      let element = try #require(firstAccessibilitySubelement(of: label.accessibilityElement))
      return element.accessibilityDragSourceDescriptors?.isEmpty == false
    }
    label.dragInteractionEnabled = true
    #expect(try hasDragDescriptor())
    label.dragInteraction.isEnabled = false
    #expect(try !hasDragDescriptor())
    label.dragInteractionEnabled = true
    #expect(try hasDragDescriptor())
  }

  @Test(arguments: [CGFloat(130), 300])
  func rtlLinksKeepTheirRangesAndActivationAcrossStyleChanges(width: CGFloat) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: width, height: 200))
    label.maximumNumberOfLines = 0
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = .rightToLeft
    let source = NSMutableAttributedString(
      string: "ראשון 12345 שני 67890 שלישי",
      attributes: [.font: UIFont.systemFont(ofSize: 20), .paragraphStyle: paragraph])
    let words = ["ראשון 12345", "שני 67890", "שלישי"]
    let ranges = words.map { (source.string as NSString).range(of: $0) }
    let urls = try words.indices.map { try #require(URL(string: "https://example.com/\($0)")) }
    for index in words.indices {
      source.addAttribute(.link, value: urls[index], range: ranges[index])
      source.addAttributes(
        [.font: UIFont.boldSystemFont(ofSize: 24), .foregroundColor: UIColor.red],
        range: NSRange(location: ranges[index].location, length: 2))
    }
    label.attributedText = source
    let delegate = AccessibilityLinkDelegate()
    label.delegate = delegate
    label.layer.display()
    try #require(label.links.count == words.count)
    let textElement = try #require(firstAccessibilitySubelement(of: label.accessibilityElement))
    let rotor = try #require(textElement.accessibilityCustomRotors?.first)
    let predicate = UIAccessibilityCustomRotorSearchPredicate()
    predicate.searchDirection = .previous
    let last = try #require(rotor.itemSearchBlock(predicate))
    #expect((last.targetElement as? UIAccessibilityElement)?.accessibilityLabel == words.last)
    predicate.searchDirection = .next

    var results: [UIAccessibilityCustomRotorItemResult] = []
    for index in words.indices {
      let link = label.links[index]
      #expect(link.rangeInOriginalString == ranges[index])
      #expect(link.linkAttribute as? URL == urls[index])
      for rectIndex in 0..<link.rectCount {
        let rect = link.rect(at: rectIndex)
        let point = CGPoint(x: rect.midX, y: rect.midY)
        #expect(link.findRect(closestTo: point, maxDistance: -1) == nil)
        #expect(label.links.link(closestTo: point, maxDistance: -1) == nil)
        #expect(label.links.link(closestTo: point, maxDistance: 0)?.linkAttribute as? URL == urls[index])
      }
      let result = try #require(rotor.itemSearchBlock(predicate))
      results.append(result)
      let element = try #require(result.targetElement as? UIAccessibilityElement)
      #expect(element.accessibilityLabel == words[index])
      #expect(element.accessibilityActivate())
      #expect(delegate.activatedLink?.rangeInOriginalString == ranges[index])
      #expect(delegate.activatedLink?.linkAttribute as? URL == urls[index])
      let point = try #require(delegate.activationPoint)
      #expect(label.links.link(closestTo: point, maxDistance: 0)?.linkAttribute as? URL == urls[index])
      predicate.currentItem = result
    }
    #expect(rotor.itemSearchBlock(predicate) == nil)
    predicate.currentItem = results[0]
    let resumed = try #require(rotor.itemSearchBlock(predicate))
    #expect((resumed.targetElement as? UIAccessibilityElement)?.accessibilityLabel == words[1])
    predicate.searchDirection = .previous
    predicate.currentItem = results[0]
    #expect(rotor.itemSearchBlock(predicate) == nil)
  }

  @Test(arguments: [false, true])
  func activationFollowsDisplayedTextMovement(representsUntruncatedText: Bool) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 50))
    label.verticalAlignment = .center
    label.accessibilityElementRepresentsUntruncatedText = representsUntruncatedText
    label.attributedText = NSAttributedString(
      string: "Open details", attributes: [
        .font: UIFont.systemFont(ofSize: 18),
        .link: URL(string: "https://example.com/details")!,
      ])
    let delegate = AccessibilityLinkDelegate()
    label.delegate = delegate
    label.layer.display()
    let element = try #require(firstAccessibilitySubelement(of: label.accessibilityElement))
    let oldFrame = element.accessibilityFrame

    label.bounds.size.height = 250
    label.layoutIfNeeded()
    label.layer.displayIfNeeded()

    #expect(element.accessibilityFrame.midY > oldFrame.maxY)
    #expect(element.accessibilityActivate())
    let link = try #require(delegate.activatedLink)
    let point = try #require(delegate.activationPoint)
    #expect(link.rangeInOriginalString == NSRange(location: 0, length: 12))
    #expect(link.rectCount > 0)
    #expect(link.bounds.contains(point))
  }
}
