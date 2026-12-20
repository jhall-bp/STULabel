import Foundation
import STULabelSwift
import Testing

@MainActor
private final class ReviewDisplayCounter: NSObject, STULabelLayerDelegate {
  var count = 0

  func labelLayer(_ labelLayer: STULabelLayer, didDisplayTextWith flags: STUTextFrame.Flags,
                  in contentBounds: CGRect) {
    count += 1
  }
}

@MainActor
func reviewRenderWorkloads() -> [ReviewWorkload] {
  let traits = UITraitCollection.current
  let size = CGSize(width: 240, height: 200)
  let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 16),
                                                  .foregroundColor: UIColor.black]
  let short = NSAttributedString(string: "Link", attributes: attributes)
  let paragraph = NSAttributedString(
    string: String(repeating: "A quick brown fox jumps over a lazy dog. ", count: 4),
    attributes: attributes)
  var linkAttributes = attributes
  linkAttributes[.link] = URL(string: "https://example.org")!
  let link = NSAttributedString(string: "Link", attributes: linkAttributes)

  func renderer(_ text: NSAttributedString? = nil) -> STULabelPrerenderer {
    let result = STULabelPrerenderer(traitCollection: traits)
    result.setSize(size, contentInsets: .zero)
    result.maximumNumberOfLines = 0
    result.userInterfaceLayoutDirection = .leftToRight
    result.attributedText = text
    return result
  }

  let replacement = renderer()
  let nonempty = renderer()
  let emptyLayer = STULabelLayer()
  let counter = ReviewDisplayCounter()
  emptyLayer.labelLayerDelegate = counter
  emptyLayer.displaysAsynchronously = true
  let resizing = renderer()
  let moving = renderer(link)
  _ = moving.textFrame
  let plain = renderer(short)
  _ = plain.textFrame
  let offset = UIEdgeInsets(top: 5, left: 12, bottom: 0, right: 0)
  let shared = renderer(short)
  shared.overrideTextColor = .red
  _ = shared.textFrame
  let consumer = STULabelLayer()

  // Run each worker once outside timing. The synchronous main-actor suite keeps its delivery
  // queued until all samples finish. Reconfiguration detaches the previous waiter and clears
  // both local layout caches, so every measurement starts with only the worker's result.
  let published = renderer(paragraph)
  let pendingLink = renderer(link)
  for source in [published, pendingLink] {
    source.render(scheduler: { context, run in run(context) })
  }
  let measuring = STULabelLayer()
  measuring.displaysAsynchronously = true
  let tinting = STULabelLayer()
  tinting.displaysAsynchronously = true
  let narrow = CGSize(width: 120, height: 500)

  let first = renderer(short)
  first.releasesShapedStringAfterRendering = true
  let second = renderer(paragraph)
  second.releasesShapedStringAfterRendering = false
  _ = first.textFrame
  _ = second.textFrame
  let reused = STULabelLayer()

  return [
    ReviewWorkload("01/measure-empty-then-replace", 3_000) {
      replacement.attributedText = nil
      _ = replacement.sizeThatFits
      replacement.attributedText = short
      return 1 + Int(replacement.layoutInfo.lineCount)
    },
    ReviewWorkload("01/replace-nonempty-control", 1_500) {
      nonempty.attributedText = link
      _ = nonempty.sizeThatFits
      nonempty.attributedText = short
      return Int(nonempty.layoutInfo.lineCount)
    },
    ReviewWorkload("01/empty-schedule-and-configure", 16_000) {
      let empty = STULabelPrerenderer(traitCollection: traits)
      empty.setSize(size, contentInsets: .zero)
      let before = counter.count
      empty.render(scheduler: { context, run in run(context) })
      emptyLayer.configure(with: empty)
      return 1 + counter.count - before
    },
    ReviewWorkload("02/refit-short-then-paragraph", 300) {
      resizing.attributedText = short
      resizing.setMaxWidth(size.width, maxHeight: size.height, contentInsets: .zero)
      _ = resizing.sizeThatFits
      resizing.attributedText = paragraph
      return Int(resizing.sizeThatFits.width)
    },
    ReviewWorkload("02/move-plain-frame-control", 50_000) {
      plain.setMaxWidth(size.width, maxHeight: size.height, contentInsets: offset)
      let width = plain.sizeThatFits.width
      plain.setMaxWidth(size.width, maxHeight: size.height, contentInsets: .zero)
      return Int(width - plain.sizeThatFits.width)
    },
    ReviewWorkload("02/move-linked-frame-and-read-bounds", 35_000) {
      moving.setMaxWidth(size.width, maxHeight: size.height, contentInsets: offset)
      let x = moving.links[0].bounds.minX
      moving.setMaxWidth(size.width, maxHeight: size.height, contentInsets: .zero)
      return 1 + Int(x - moving.links[0].bounds.minX)
    },
    ReviewWorkload("03/configure-and-override-color", 25_000) {
      shared.overrideTextColor = .red
      consumer.configure(with: shared)
      consumer.overrideTextColor = .blue
      return shared.overrideTextColor == .red ? 2 : 1
    },
    ReviewWorkload("03/configure-and-retint-pending-link", 20_000) {
      tinting.configure(with: pendingLink)
      tinting.overrideLinkColor = .blue
      return tinting.overrideLinkColor == .blue ? 1 : 0
    },
    ReviewWorkload("08/configure-and-measure-published", 1_000) {
      measuring.configure(with: published)
      return Int(measuring.sizeThatFits(size).height)
    },
    ReviewWorkload("08/configure-and-measure-narrower", 300) {
      measuring.configure(with: published)
      return Int(measuring.sizeThatFits(narrow).height)
    },
    ReviewWorkload("09/configure-two-release-preferences", 30_000) {
      reused.configure(with: first)
      reused.configure(with: second)
      return reused.releasesShapedStringAfterRendering ? 1 : 2
    },
  ]
}
