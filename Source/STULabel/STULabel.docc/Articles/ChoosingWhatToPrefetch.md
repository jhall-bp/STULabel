# Choosing how much text to prepare

Choose between shaping, measuring, and rendering based on what you know before a cell appears.

## Overview

An async label can draw after you configure it. Prefetching lets work begin
earlier. The useful stopping point depends on which inputs you already know.

| What you know | What to prepare | How to use it |
| --- | --- | --- |
| Text and fonts, with width still unknown | A ``STUShapedString`` | Assign `label.shapedText` when the cell gets its width. |
| Width and text settings, with height still needed | A layout on a ``STULabelPrerenderer`` | Read its measured size. Start drawing when you need the cell. |
| Layout constraints, appearance and a likely display request | An image | Call `renderAsync(on:)` once and give the label that prerenderer. |

### Shape text without choosing a width

Shaping converts the attributed string into a form that can be laid out at
different widths. Supply fonts and foreground colors explicitly when constructing
a shaped string yourself. The label normally supplies its preferred body font
and `UIColor.label` for missing attributes when you assign `attributedText`.
Direct shaping uses Core Text defaults instead.

Keep each shaped string, text frame and drawing context exclusive to one operation
at a time. You can reuse a shaped string across successive layouts. Concurrent
layouts need separate shaped strings. See [Core Text](https://developer.apple.com/documentation/coretext).

### Measure without allocating an image

A table can ask for a height without ever requesting the cell. Create a fresh
prerenderer and read `sizeThatFits` to lay out the text. Keep the measured
height or the prepared layout if the cell is likely to use it.

This Swift 6.2 example prepares two lines off the main actor. Capture the expected
traits and outer label width on the main actor first. The `sending` result transfers
the prepared object back to the caller for exclusive use.

```swift
import STULabelSwift
import UIKit

@concurrent
func measureHeadline(_ text: String, width: CGFloat, traits: UITraitCollection)
  async throws -> sending STULabelPrerenderer
{
  try Task.checkCancellation()
  let renderer = STULabelPrerenderer(traitCollection: traits)
  let insets = UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
  renderer.setWidth(width, maxHeight: .greatestFiniteMagnitude, contentInsets: insets)
  renderer.maximumNumberOfLines = 2
  renderer.attributedText = NSAttributedString(string: text)
  _ = renderer.sizeThatFits
  try Task.checkCancellation()
  return renderer
}
```

Start the task in response to prefetching. Store the result only if the item and
layout are still current. Cancel the task when the item is no longer wanted.
The checks above allow the synchronous measurement to finish if it has already
begun. Avoid touching the renderer on another thread during measurement.

The returned `sizeThatFits.height` already includes the label's insets. Add only
the vertical space outside the label to calculate the row height.

If UIKit needs the result before measurement finishes, avoid waiting on the
main thread. Choose a fallback based on what UIKit needs.

- **A cell.** Configure the label from the current model, even for a self-sizing
  cell. Cancel the pending measurement and ignore any late result for that request.
- **An exact height.** Measure from the model with a separate prerenderer.
  Keep that layout for the cell if its content and constraints still match.

### Hand off a layout or an image

> Important: A label or layer with `displaysAsynchronously` enabled requires a
> **frozen** prerenderer. Passing a layout-only object to it violates a precondition.

Reading `sizeThatFits` or `textFrame` leaves the renderer mutable. A render call
freezes it immediately, even if the worker hasn't started. After that, never
modify it or call a render method a second time. Choose the label's display policy
before configuring it, including on reuse.

```swift
@MainActor
func display(_ renderer: STULabelPrerenderer, in label: STULabel, asynchronously: Bool) {
  label.displaysAsynchronously = asynchronously
  if asynchronously && !renderer.isFrozen {
    renderer.renderAsync(on: .global(qos: .userInteractive))
  }
  label.configure(with: renderer)
}
```

This starts drawing a measured layout only when an async label needs it. A
synchronous label can take the measured layout directly. An image prefetch
already in progress goes through the same function without a second render.
Avoid a second assignment to `attributedText` after configuration.

### Read a size while rendering is in progress

`isFrozen` tells you whether you can change the object. It says nothing about
completion. To ask for a size without starting layout or waiting, use
`tryGet(sizeThatFits:layoutInfo:)`.

```swift
func availableSize(of renderer: STULabelPrerenderer) -> CGSize? {
  var size = CGSize.zero
  guard renderer.tryGet(sizeThatFits: &size, layoutInfo: nil) else { return nil }
  return size
}
```

The size can be available before the image. If the method returns `false`, use
the ordinary sizing path. On a frozen renderer, the direct getters require the
corresponding `hasLayoutInfo`, `hasTextFrame`, or `hasShapedText` flag. Leave
the renderer's own frame and shaped string alone while it draws.

## See Also

- ``STULabelPrerenderer/tryGetSizeThatFits:layoutInfo:``
- ``STULabelPrerenderer/isFrozen``
- ``STULabel/STULabel/displaysAsynchronously``
