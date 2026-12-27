import STULabelSwift
import Testing

@MainActor
private final class SharedPrerenderDisplayDelegate: NSObject, STULabelLayerDelegate {
  var replacement: SharedPrerenderDisplayDelegate?
  var displayCount = 0

  func labelLayer(_ layer: STULabelLayer, shouldDisplayAsynchronouslyWithProposedValue proposed: Bool) -> Bool {
    if let replacement { layer.labelLayerDelegate = replacement }
    return proposed
  }

  func labelLayerTextLayoutWasInvalidated(_ layer: STULabelLayer) {
    if let replacement { layer.labelLayerDelegate = replacement }
  }

  func labelLayer(_ labelLayer: STULabelLayer, didDisplayTextWith flags: STUTextFrame.Flags,
                  in contentBounds: CGRect) {
    displayCount += 1
  }
}

nonisolated private final class PrerendererSubclass: STULabelPrerenderer {
  let storedObject = NSObject()
}

@MainActor
struct SharedPrerendererLifecycleTests {
  private let size = CGSize(width: 240, height: 80)

  @Test
  func abandoningScheduledWorkReleasesSubclassStorageBeforeTheWorkerRuns() throws {
    weak var storedObject: NSObject?
    weak var textAttribute: NSObject?
    var work: (() -> Void)?
    autoreleasepool {
      let renderer = PrerendererSubclass(traitCollection: .current)
      storedObject = renderer.storedObject
      let value = NSObject()
      textAttribute = value
      renderer.setSize(size, contentInsets: .zero)
      renderer.attributedText = NSAttributedString(string: "Queued", attributes: [.init("test"): value])
      renderer.drawingBlock = { _ in Issue.record("Drew an abandoned prerender") }
      renderer.render(scheduler: { context, run in work = { run(context) } })
    }
    #expect(storedObject == nil)
    let run = try #require(work)
    run()
    #expect(textAttribute == nil)
  }

  @Test
  func cancellingWhileResolvingDrawingColorsSkipsDrawing() throws {
    @MainActor final class Owner {
      var renderer: STULabelPrerenderer?
    }
    let owner = Owner()
    var work: (() -> Void)?
    autoreleasepool {
      let renderer = STULabelPrerenderer(traitCollection: .current)
      renderer.setSize(size, contentInsets: .zero)
      renderer.attributedText = NSAttributedString(string: "Cancelled")
      _ = renderer.sizeThatFits
      renderer.overrideTextColor = UIColor { [weak owner] _ in
        MainActor.assumeIsolated { owner?.renderer = nil }
        return .red
      }
      renderer.drawingBlock = { _ in Issue.record("Drew a cancelled prerender") }
      renderer.render(scheduler: { context, run in work = { run(context) } })
      owner.renderer = renderer
    }
    // Run on the main actor so color resolution can release the last owner mid-render.
    let run = try #require(work)
    run()
    #expect(owner.renderer == nil)
  }

  @Test(arguments: [false, true])
  func theLastWaitingLayerKeepsThePrerendererAlive(untilDelivery: Bool) async throws {
    let first = STULabelLayer()
    let second = STULabelLayer()
    let delegate = SharedPrerenderDisplayDelegate()
    second.labelLayerDelegate = delegate
    weak var owner: STULabelPrerenderer?
    var work: (() -> Void)?
    autoreleasepool {
      let renderer = STULabelPrerenderer(traitCollection: .current)
      owner = renderer
      renderer.setSize(size, contentInsets: .zero)
      renderer.attributedText = NSAttributedString(string: "Shared")
      renderer.render(scheduler: { context, run in work = { run(context) } })
      for layer in [first, second] {
        layer.displaysAsynchronously = true
        layer.configure(with: renderer)
      }
    }
    first.text = "Replaced"
    #expect(owner != nil)
    if !untilDelivery {
      second.text = "Also replaced"
      #expect(owner == nil)
    }
    let run = try #require(work)
    run()
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
    #expect(owner == nil)
    #expect(delegate.displayCount == (untilDelivery ? 1 : 0))
    #expect(first.text == "Replaced")
    #expect(second.text == (untilDelivery ? "Shared" : "Also replaced"))
  }

  @Test(arguments: [false, true])
  func displayNotifiesTheCurrentDelegate(prerendered: Bool) {
    let layer = STULabelLayer()
    layer.bounds.size = size
    layer.text = "Text"
    let initial = SharedPrerenderDisplayDelegate()
    let replacement = SharedPrerenderDisplayDelegate()
    initial.replacement = replacement
    layer.labelLayerDelegate = initial
    if prerendered {
      let source = STULabelPrerenderer(traitCollection: .current)
      source.setSize(size, contentInsets: .zero)
      source.attributedText = NSAttributedString(string: "Prerendered")
      source.render()
      layer.configure(with: source)
    } else {
      layer.display()
    }
    #expect(layer.labelLayerDelegate === replacement)
    #expect(initial.displayCount == 0)
    #expect(replacement.displayCount == 1)
  }

  @Test
  func replacingMeasuredEmptyTextInvalidatesLayoutWithoutNeedingAShapedString() {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    prerenderer.setSize(size, contentInsets: .zero)
    #expect(prerenderer.layoutInfo.lineCount == 0)
    #expect(!prerenderer.hasShapedText)

    prerenderer.attributedText = NSAttributedString(string: "New content")
    #expect(!prerenderer.hasLayoutInfo)
    #expect(!prerenderer.hasTextFrame)
    #expect(!prerenderer.tryGet(sizeThatFits: nil, layoutInfo: nil))
    #expect(prerenderer.layoutInfo.lineCount == 1)
    #expect(prerenderer.textFrame.originalAttributedString.string == "New content")
  }

  @Test
  func emptyShapedTextReflectsTheCurrentInput() {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    #expect(prerenderer.shapedText.length == 0)
    prerenderer.attributedText = NSAttributedString(string: "Text")
    #expect(prerenderer.shapedText.length == 4)
    prerenderer.attributedText = nil
    #expect(prerenderer.shapedText.length == 0)
  }

  @Test(arguments: [false, true])
  func emptyAsyncRenderFinishesWithoutAWorker(premeasure: Bool) {
    let layer = STULabelLayer()
    let delegate = SharedPrerenderDisplayDelegate()
    layer.labelLayerDelegate = delegate
    layer.displaysAsynchronously = true
    weak var released: STULabelPrerenderer?
    autoreleasepool {
      let prerenderer = STULabelPrerenderer(traitCollection: .current)
      released = prerenderer
      prerenderer.setSize(size, contentInsets: .zero)
      if premeasure { _ = prerenderer.sizeThatFits }
      prerenderer.render(scheduler: { _, _ in Issue.record("Empty content scheduled a worker") })
      #expect(prerenderer.isFrozen)
      layer.configure(with: prerenderer)
    }
    #expect(delegate.displayCount == 1)
    #expect(released == nil)
    #expect(layer.layoutInfo.lineCount == 0)
  }

  @Test
  func shrinkToFitUsesTheRequestedConstraintsForEveryLayout() {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    let fresh = STULabelPrerenderer(traitCollection: .current)
    for renderer in [prerenderer, fresh] {
      renderer.setMaxWidth(size.width, maxHeight: size.height, contentInsets: .zero)
      renderer.maximumNumberOfLines = 0
    }
    prerenderer.attributedText = NSAttributedString(string: "i")
    let firstSize = prerenderer.sizeThatFits
    let replacement = NSAttributedString(string: "A much wider first line\nSecond line")
    prerenderer.attributedText = replacement
    fresh.attributedText = replacement
    #expect(prerenderer.sizeThatFits.width > firstSize.width)
    #expect(prerenderer.sizeThatFits == fresh.sizeThatFits)
    #expect(prerenderer.layoutInfo.lineCount == fresh.layoutInfo.lineCount)
  }

  @Test
  func movingReusableLayoutAlsoMovesLinksAndRefitsTheLayer() throws {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    prerenderer.userInterfaceLayoutDirection = .leftToRight
    prerenderer.setSize(size, contentInsets: .zero)
    prerenderer.attributedText = NSAttributedString(string: "Link", attributes: [.link: "link"])
    let frame = prerenderer.textFrame
    try #require(prerenderer.links.count == 1)
    let originalLink = prerenderer.links[0]
    let originalBounds = originalLink.bounds
    let insets = UIEdgeInsets(top: 5, left: 12, bottom: 0, right: 0)
    prerenderer.setMaxWidth(size.width, maxHeight: size.height, contentInsets: insets)
    #expect(prerenderer.textFrame === frame)
    #expect(prerenderer.links[0].bounds == originalBounds.offsetBy(dx: 12, dy: 5))
    prerenderer.setSize(size, contentInsets: .zero)
    #expect(prerenderer.links[0] === originalLink)
    prerenderer.setMaxWidth(size.width, maxHeight: size.height, contentInsets: insets)
    let layer = STULabelLayer()
    prerenderer.render()
    layer.configure(with: prerenderer)
    #expect(layer.bounds.size == prerenderer.sizeThatFits)
    #expect(layer.links[0].bounds == prerenderer.links[0].bounds)
  }

  @Test(arguments: [false, true])
  func configuringTwoLayersKeepsDrawingOptionsIndependent(renderFirst: Bool) {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    prerenderer.setSize(size, contentInsets: .zero)
    prerenderer.attributedText = NSAttributedString(string: "Shared text")
    prerenderer.overrideTextColor = .red
    prerenderer.drawingBlock = { parameters in
      #expect(parameters.options?.isFrozen == true)
      parameters.draw()
    }
    if renderFirst { prerenderer.render() }
    let first = STULabelLayer()
    first.configure(with: prerenderer)
    first.overrideTextColor = .blue
    let second = STULabelLayer()
    second.configure(with: prerenderer)
    #expect(prerenderer.overrideTextColor == .red)
    #expect(first.overrideTextColor == .blue)
    #expect(second.overrideTextColor == .red)
    if !renderFirst {
      prerenderer.overrideTextColor = .green
      #expect(second.overrideTextColor == .red)
    }
  }

  @Test
  func layersShareWorkerShapingBeforeImageDelivery() {
    let source = STULabelPrerenderer(traitCollection: .current)
    source.setSize(size, contentInsets: .zero)
    source.attributedText = NSAttributedString(string: "Published text")
    source.render(scheduler: { context, run in run(context) })
    let first = STULabelLayer()
    let second = STULabelLayer()
    for layer in [first, second] {
      layer.displaysAsynchronously = true
      layer.configure(with: source)
    }
    #expect(!source.hasShapedText)
    #expect(first.shapedText === second.shapedText)
    #expect(first.shapedText.attributedString.string == "Published text")
  }

  @Test
  func fittingPreservesUnclippedSizeForOversizedInsets() {
    let renderer = STULabelPrerenderer(traitCollection: .current)
    let insets = UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
    renderer.setMaxWidth(10, maxHeight: 1, contentInsets: insets)
    #expect(renderer.sizeThatFits == CGSize(width: 40, height: 24))
    var result = CGSize.zero
    #expect(renderer.tryGet(sizeThatFits: &result, layoutInfo: nil))
    #expect(result == renderer.sizeThatFits)
  }

  @Test
  func measurementReusesPublishedLayoutOnlyForCompatibleSizes() {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    prerenderer.setSize(size, contentInsets: .zero)
    prerenderer.maximumNumberOfLines = 0
    prerenderer.attributedText = NSAttributedString(
      string: "One two three four five", attributes: [.font: UIFont.systemFont(ofSize: 16)])
    let frame = prerenderer.textFrame
    let fitted = prerenderer.sizeThatFits
    prerenderer.render(scheduler: { context, function in function(context) })
    let layer = STULabelLayer()
    layer.displaysAsynchronously = true
    layer.configure(with: prerenderer)
    // Layout is published but the main queue has not delivered the image yet.
    #expect(layer.sizeThatFits(size) == fitted)
    #expect(layer.textFrame.textFrame === frame)
    let narrow = layer.sizeThatFits(CGSize(width: 70, height: 200))
    #expect(narrow.height > fitted.height)
  }

  @Test(arguments: [false, true])
  func changingLinkColorBeforeDeliveryRejectsOnlyImagesWithLinks(linked: Bool) async {
    let prerenderer = STULabelPrerenderer(traitCollection: .current)
    prerenderer.setSize(size, contentInsets: .zero)
    prerenderer.attributedText = NSAttributedString(string: "Text", attributes: linked ? [.link: "link"] : [:])
    prerenderer.render(scheduler: { context, function in function(context) })
    let layer = STULabelLayer()
    let delegate = SharedPrerenderDisplayDelegate()
    layer.labelLayerDelegate = delegate
    layer.displaysAsynchronously = true
    layer.configure(with: prerenderer)
    layer.overrideLinkColor = .blue
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
    withExtendedLifetime(layer) {
      #expect(delegate.displayCount == (linked ? 0 : 1))
    }
  }

  @Test
  func completedSharedPrerenderDoesNotKeepPreviousWaitersWhenLayerIsReused() async throws {
    let firstLayer = STULabelLayer()
    let reusedLayer = STULabelLayer()
    let delegate = SharedPrerenderDisplayDelegate()
    firstLayer.labelLayerDelegate = delegate
    reusedLayer.labelLayerDelegate = delegate
    firstLayer.displaysAsynchronously = true
    reusedLayer.displaysAsynchronously = true

    func prerenderer(_ text: String) -> STULabelPrerenderer {
      let result = STULabelPrerenderer(traitCollection: UITraitCollection.current)
      result.setSize(CGSize(width: 240, height: 80), contentInsets: .zero)
      result.attributedText = NSAttributedString(string: text)
      // Finish rendering now while leaving delivery queued on the main thread.
      result.render(scheduler: { context, function in function(context) })
      return result
    }

    let first = prerenderer("Shared initial render")
    firstLayer.configure(with: first)
    reusedLayer.configure(with: first)
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
    try #require(delegate.displayCount == 2)

    weak var second: STULabelPrerenderer?
    autoreleasepool {
      let next = prerenderer("Second render")
      second = next
      reusedLayer.configure(with: next)
      // Remove the only waiter before its queued delivery.
      reusedLayer.text = "Replacement"
    }
    #expect(second == nil)
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }

    #expect(delegate.displayCount == 2)
    #expect(firstLayer.text == "Shared initial render")
    #expect(reusedLayer.text == "Replacement")
  }
}
