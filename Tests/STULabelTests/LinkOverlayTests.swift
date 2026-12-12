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
