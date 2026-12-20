import STULabelSwift
import Testing
import UIKit

@MainActor
private final class LinkTouch: UITouch {
  var point = CGPoint.zero

  override func location(in view: UIView?) -> CGPoint { point }
}

@MainActor
private final class LinkTapRecorder: NSObject, STULabelDelegate {
  var tapped: [STUTextLink] = []

  func label(_ label: STULabel, link: STUTextLink, wasTappedAt point: CGPoint) {
    tapped.append(link)
  }
}

@MainActor
struct LinkOverlayTests {
  private func overlayStyle(_ color: UIColor) -> STULabelOverlayStyle {
    let builder = STULabelOverlayStyleBuilder(nil)
    builder.color = color
    builder.fadeInDuration = 0
    builder.fadeOutDuration = 0
    return STULabelOverlayStyle(builder)
  }

  @Test
  func touchLifetimeWithoutAnOverlay() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 50))
    let recorder = LinkTapRecorder()
    label.delegate = recorder
    label.activeLinkOverlayStyle = nil
    label.attributedText = NSAttributedString(string: "Link", attributes: [.link: "link"])
    label.layer.display()
    try #require(label.links.count == 1)
    let link = label.links[0]
    let point = CGPoint(x: link.bounds.midX, y: link.bounds.midY)
    let touch = LinkTouch()
    touch.point = point

    label.touchesBegan([touch], with: nil)
    try #require(label.activeLink == link)
    label.touchesCancelled([touch], with: nil)
    #expect(label.activeLink == nil)

    label.touchesBegan([touch], with: nil)
    touch.point = CGPoint(x: label.bounds.maxX, y: point.y)
    label.touchesMoved([touch], with: nil)
    #expect(label.activeLink == nil)
    label.touchesEnded([touch], with: nil)
    #expect(recorder.tapped.isEmpty)

    touch.point = point
    label.touchesBegan([touch], with: nil)
    #expect(label.activeLink == link)
    label.touchesEnded([touch], with: nil)
    #expect(recorder.tapped == [link])
    #expect(label.activeLink == nil)
  }

  @Test(arguments: [false, true])
  func changingOverlayStyleKeepsTheMovedActiveLink(initiallyHasOverlay: Bool) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 300, height: 50))
    label.verticalAlignment = .center
    label.activeLinkOverlayStyle = initiallyHasOverlay ? overlayStyle(.red) : nil
    label.attributedText = NSAttributedString(
      string: "Open details", attributes: [
        .font: UIFont.systemFont(ofSize: 18),
        .link: URL(string: "https://example.com/details")!,
      ])
    label.layer.display()
    try #require(label.links.count == 1)
    let originalBounds = label.links[0].bounds

    let touch = LinkTouch()
    touch.point = CGPoint(x: originalBounds.midX, y: originalBounds.midY)
    label.touchesBegan([touch], with: nil)
    defer { label.touchesCancelled([touch], with: nil) }
    try #require(label.activeLink != nil)

    // Move the touch with the centered text while preserving its layout.
    touch.point.y += 100
    label.bounds.size.height = 250
    label.layoutIfNeeded()
    let expectedBounds = originalBounds.offsetBy(dx: 0, dy: 100)
    let movedBounds = try #require(label.activeLink).bounds
    try #require(abs(movedBounds.minY - expectedBounds.minY) < 0.00001)
    try #require(abs(movedBounds.maxY - expectedBounds.maxY) < 0.00001)
    if initiallyHasOverlay {
      let overlay = try #require(label.layer.sublayers?.first { $0 is CAShapeLayer })
      #expect(overlay.position == CGPoint(x: 0, y: 100))
    }

    label.activeLinkOverlayStyle = overlayStyle(.blue)

    let overlay = try #require(label.layer.sublayers?.first { $0 is CAShapeLayer })
    #expect(overlay.position == CGPoint(x: 0, y: 100))
    let activeLink = try #require(label.activeLink)
    #expect(abs(activeLink.bounds.minY - expectedBounds.minY) < 0.00001)
    #expect(abs(activeLink.bounds.maxY - expectedBounds.maxY) < 0.00001)
    #expect(activeLink.rangeInOriginalString == NSRange(location: 0, length: 12))

    label.activeLinkOverlayStyle = nil
    #expect(label.activeLink == activeLink)
    #expect(overlay.superlayer == nil)
  }
}

@MainActor
private final class LinkDragSession: NSObject, UIDragSession {
  var localContext: Any?
  let items = [UIDragItem]()
  let allowsMoveOperation = false
  let isRestrictedToDraggingApplication = false
  var point = CGPoint.zero
  func location(in view: UIView) -> CGPoint { point }
  func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool { false }
  func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool { false }
}

@MainActor
private final class RedrawingLinkDelegate: NSObject, STULabelDelegate {
  var redrawDuringPermission = false
  var keepsLink = false
  private(set) var didRedraw = false

  private func redraw(_ label: STULabel) {
    didRedraw = true
    label.attributedText = NSAttributedString(string: "New", attributes: [.link: keepsLink ? "old" : "new"])
    label.layer.display()
  }

  func label(
    _ label: STULabel, overlayStyleForActiveLink link: STUTextLink,
    withDefault style: STULabelOverlayStyle?
  ) -> STULabelOverlayStyle? {
    redraw(label)
    return style
  }

  func label(
    _ label: STULabel, contextMenuConfigurationForLink link: STUTextLink, at location: CGPoint
  ) -> UIContextMenuConfiguration? {
    redraw(label)
    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
  }

  func label(_ label: STULabel, link: STUTextLink, canBeDraggedFrom point: CGPoint) -> Bool {
    if redrawDuringPermission { redraw(label) }
    return true
  }

  func label(_ label: STULabel, dragItemForLink link: STUTextLink) -> UIDragItem? {
    if !redrawDuringPermission { redraw(label) }
    return UIDragItem(itemProvider: NSItemProvider(object: "Old" as NSString))
  }
}

extension LinkOverlayTests {
  enum Interaction: CaseIterable { case touch, menu, dragPermission, dragItem }

  @Test(arguments: Interaction.allCases, [false, true])
  func redrawDuringLinkCallback(interaction: Interaction, keepsLink: Bool) throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 200, height: 50))
    label.attributedText = NSAttributedString(string: "Old link", attributes: [.link: "old"])
    label.layer.display()
    try #require(label.links.count == 1)
    let bounds = label.links[0].bounds
    let point = CGPoint(x: bounds.midX, y: bounds.midY)
    let delegate = RedrawingLinkDelegate()
    delegate.keepsLink = keepsLink
    delegate.redrawDuringPermission = interaction == .dragPermission
    label.delegate = delegate
    switch interaction {
    case .touch:
      let touch = LinkTouch()
      touch.point = point
      label.touchesBegan([touch], with: nil)
      #expect(label.activeLink?.rangeInTruncatedString == (keepsLink ? NSRange(0..<3) : nil))
      label.touchesCancelled([touch], with: nil)
    case .menu:
      let configuration = label.contextMenuInteraction(
        label.contextMenuInteraction, configurationForMenuAtLocation: point)
      #expect(label.selectedTextRange.flatMap { label.text(in: $0) } == (keepsLink ? "New" : nil))
      #expect((configuration != nil) == keepsLink)
    case .dragPermission, .dragItem:
      let session = LinkDragSession()
      session.point = point
      let items = label.dragInteraction(label.dragInteraction, itemsForBeginning: session)
      #expect(items.count == (keepsLink ? 1 : 0))
      if keepsLink { #expect(items.first?.previewProvider?() != nil) }
    }
    #expect(delegate.didRedraw)
  }
}

@MainActor
private final class LinkDragAnimator: NSObject, UIDragAnimating {
  func addAnimations(_ animations: @escaping () -> Void) { animations() }
  func addCompletion(_ completion: @escaping (UIViewAnimatingPosition) -> Void) { completion(.end) }
}

extension LinkOverlayTests {
  @Test
  func prerenderedImageKeepsDragMaskUntilSessionEnds() throws {
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 200, height: 50))
    label.tintColor = .black
    let source = STULabelPrerenderer(traitCollection: label.traitCollection)
    source.setSize(label.bounds.size, contentInsets: .zero)
    source.attributedText = NSAttributedString(string: "Details", attributes: [
      .link: URL(string: "https://example.com")!, .font: UIFont.systemFont(ofSize: 18)
    ])
    source.overrideLinkColor = label.tintColor
    source.backgroundColor = UIColor.white.cgColor
    source.drawingBlockImageBounds = .viewBounds
    source.drawingBlockColorOptions = [.onlyUsesTextColors]
    source.drawingBlock = { $0.draw() }
    source.render()
    label.configure(with: source)
    try #require(label.layer.contents != nil)
    try #require(label.links.count == 1)
    let bounds = label.links[0].bounds
    let session = LinkDragSession()
    session.point = CGPoint(x: bounds.midX, y: bounds.midY)
    let interaction = label.dragInteraction
    let items = label.dragInteraction(interaction, itemsForBeginning: session)
    try #require(items.count == 1)
    label.dragInteraction(interaction, willAnimateLiftWith: LinkDragAnimator(), session: session)
    label.layer.displayIfNeeded()
    let mask = try #require(label.layer.sublayers?.first?.mask)

    label.configure(with: source)
    #expect((label.layer as CALayer).backgroundColor == UIColor.white.cgColor)
    #expect(label.layer.sublayers?.first?.mask === mask)
    #expect(label.layer.contents == nil)
    label.dragInteraction(interaction, session: session, didEndWith: .copy)
    #expect(label.layer.sublayers?.first?.mask == nil)
  }
}
