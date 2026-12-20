import Foundation
import STULabelSwift
import Testing

@MainActor
private final class ReviewTouch: UITouch {
  var point: CGPoint = .zero
  override func location(in view: UIView?) -> CGPoint { point }
}

@MainActor
func reviewUIWorkloads() -> [ReviewWorkload] {
  let bounds = CGRect(x: 0, y: 0, width: 300, height: 60)

  func touchWorkload(movingOverlay: Bool) -> ReviewWorkload {
    let label = STULabel(frame: bounds)
    label.verticalAlignment = .center
    let style = STULabelOverlayStyleBuilder(nil)
    style.color = .red
    style.fadeInDuration = 0
    style.fadeOutDuration = 0
    label.activeLinkOverlayStyle = movingOverlay ? STULabelOverlayStyle(style) : nil
    label.attributedText = NSAttributedString(string: "Open details", attributes: [.link: "details"])
    label.layer.display()
    let rect = label.links[0].bounds
    let touch = ReviewTouch()
    let touches: Set<UITouch> = [touch]
    let bytes = class_getInstanceSize(STULabel.self)
    let name = movingOverlay ? "06/touch/overlay-move" : "06/touch/no-overlay"
    return ReviewWorkload(name, movingOverlay ? 2_000 : 20_000) {
      touch.point = CGPoint(x: rect.midX, y: rect.midY)
      label.touchesBegan(touches, with: nil)
      if movingOverlay {
        touch.point.y += 100
        label.bounds.size.height += 200
      }
      label.touchesMoved(touches, with: nil)
      let active = label.activeLink != nil
      label.touchesCancelled(touches, with: nil)
      if movingOverlay { label.bounds = bounds }
      // Raw Objective-C instance size, excluding allocator padding and referenced objects.
      return active ? bytes : 0
    }
  }

  func accessibilityWorkload(_ name: String, repeats: Int, iterations: Int) -> ReviewWorkload {
    let label = STULabel(frame: bounds)
    label.isEnabled = false  // Isolate the threshold decision from link activation handlers.
    label.maximumNumberOfLines = 1
    label.text = String(repeating: "Review cafe\u{301} 🇦🇺 ", count: repeats)
    label.layer.display()
    return ReviewWorkload(name, iterations) {
      // No links. Invalidate just the element, keeping the same laid-out text.
      label.accessibilityElementSeparatesLinkElements.toggle()
      return label.accessibilityElement.separatesParagraphs ? 2 : 1
    }
  }

  let plain = STULabel(frame: bounds)
  plain.text = "Plain accessible text"
  plain.accessibilityElementParagraphSeparationCharacterThreshold = 0
  plain.layer.display()
  let retention = ReviewWorkload("11/accessibility/plain-frame-retained", 3_000) {
    weak var frame: STUTextFrame?
    autoreleasepool {
      plain.accessibilityElementSeparatesLinkElements.toggle()
      plain.releasesTextFrameAfterRendering = false
      frame = plain.textFrame.textFrame
      _ = plain.accessibilityElement
      plain.releasesTextFrameAfterRendering = true
    }
    return frame == nil ? 0 : 1
  }

  let custom = STULabel(frame: bounds)
  custom.attributedText = NSAttributedString(string: "Custom", attributes: [.link: NSNumber(value: 42)])
  custom.layer.display()
  let element = firstAccessibilitySubelement(of: custom.accessibilityElement)!
  let activation = ReviewWorkload("11/accessibility/unsupported-link-activation", 50_000) {
    withExtendedLifetime(custom) { element.accessibilityActivate() ? 1 : 0 }
  }

  let guided = STULabel(frame: bounds)
  guided.text = "First line\nSecond line"
  guided.maximumNumberOfLines = 0
  _ = guided.contentLayoutGuide
  _ = guided.firstBaselineAnchor
  _ = guided.lastBaselineAnchor
  guided.updateConstraintsIfNeeded()
  let top = guided.constraints.first { $0.identifier == "contentInsets.top" }!
  let constraints = ReviewWorkload("17/constraints/content-and-baseline-guides", 16_000) {
    guided.contentInsets.top = guided.contentInsets.top == 0 ? 4 : 0
    guided.setNeedsUpdateConstraints()
    guided.updateConstraintsIfNeeded()
    return Int(top.constant)
  }

  return [
    touchWorkload(movingOverlay: false),
    touchWorkload(movingOverlay: true),
    accessibilityWorkload("10/accessibility/short", repeats: 2, iterations: 4_000),
    accessibilityWorkload("10/accessibility/long", repeats: 512, iterations: 50),
    retention, activation, constraints,
  ]
}
