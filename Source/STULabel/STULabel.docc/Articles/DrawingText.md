# Reusing text layout and drawing asynchronously

Reuse a shaped string across sizes, draw a frame more than once, and decide when to move work off the main thread.

## Overview

For a label in a view hierarchy, let ``STULabel/STULabel`` manage drawing.
If text is expensive to draw and the image can arrive later, set
``STULabel/STULabel/displaysAsynchronously`` to `true`. The default is `false`.

This setting doesn't remove the need to measure a self-sizing cell. UIKit can
ask for the cell's height before the label draws. If you know the available
width ahead of time, <doc:ChoosingWhatToPrefetch> shows how to move measurement
off the main thread too.

### Keep animations in sync

When the rest of a view changes immediately, a late image can flicker or miss part
of an animation. The label can propose synchronous drawing even when asynchronous
display is enabled, for example during a view animation.

To draw synchronously during a particular transition, implement
``STULabelDelegate/label:shouldDisplayAsynchronouslyWithProposedValue:`` and
return `false` while the transition is active. Return the proposed value
otherwise. This preserves the label's own timing decisions.

### Reuse work in a custom view

Shape a styled string once with ``STUShapedString``. If only the width changes,
create a new ``STUTextFrame`` from the same shaped string. If only a highlight
changes, draw the same frame with different drawing options.

The Swift overlay's `STUTextFrameWithOrigin` stores the frame together with
its destination origin and display scale. This example takes text with
explicit fonts and colors and uses the view's layout direction as the fallback
for paragraphs whose direction is ambiguous.

```swift
import STULabelSwift
import UIKit

@MainActor
func makeCaption(_ text: NSAttributedString, in view: UIView) -> STUTextFrameWithOrigin {
  let shaped = STUShapedString(
    text, defaultBaseWritingDirection: STUWritingDirection(view.effectiveUserInterfaceLayoutDirection)
  )
  return STUTextFrameWithOrigin(
    shaped, rect: view.bounds, displayScale: view.traitCollection.displayScale
  )
}
```

Store the result and call `caption.draw()` from the view's `draw(_:)` while
UIKit's graphics context is current. Rebuild the frame when its bounds or
display scale change. Reshape when text, fonts or writing direction change.
For a label that needs to choose its own bounds, assign the shaped string to
``STULabel/STULabel/shapedText`` instead.

### Keep concurrent operations independent

A shaped string retains a Core Text typesetter. Drawing, measuring and hit
testing a frame can access the same lines and runs. Give overlapping operations
their own shaped strings, frames and graphics contexts. See Apple's
[Core Text threading guidance](https://developer.apple.com/documentation/coretext).

Hand a running prerenderer to the label through `configure(with:)`. Avoid
starting independent drawing or layout on its objects while it renders.
A custom `drawingBlock` can run on a worker. Capture the drawing inputs
without retaining the view or accessing its properties from that block.

Very large labels switch to tiled rendering automatically. Neighboring tiles
can draw in parallel. The library doesn't yet isolate a line that spans
multiple tiles.

## See Also

- <doc:PrefetchingLabelContent>
- ``STUTextHighlightStyle``
- ``STULabel/STULabel/drawingBlock``
