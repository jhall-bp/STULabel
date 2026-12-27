# Tuning prefetching for a scrolling list

Check whether cells can reuse the prepared image and whether preparing future rows delays visible ones.

## Overview

A high prefetch hit rate can hide two different costs. The label might redraw
an image because its settings changed, or the worker might finish an image that
gets discarded when the user changes direction. Check reuse before adding more
concurrency.

### Match the view that will display the text

| If you see | Check |
| --- | --- |
| Extra line breaks or a second layout | Pass the **outer label width**, including its content insets. Subtract space outside the label, such as cell margins and accessories, only once. Match the line limit, layout mode, scaling and truncation settings. |
| Different text on reused cells | Apply the same constraints, insets and display policy to prefetched and ordinary cells. Clear pending requests when the data or layout changes. |
| The label draws again after handoff | Use the target label's traits, including scale, gamut, appearance and Dynamic Type. An ancestor's traits can differ. Match the effective layout direction and resolve explicit fonts for that environment. |
| Links redraw in a different color | Set `overrideLinkColor` on the prerenderer to the label's tint, or its non-nil `disabledLinkColor` when disabled. Match any text color override too. |
| The background stops adapting | A prerenderer stores a resolved `CGColor`. Assign the dynamic `UIColor` to the label again **after** `configure(with:)`. |

For fixed bounds, call `setSize(_:contentInsets:options:)` with `[]`. If the height
should fit the text, call `setWidth(_:maxHeight:contentInsets:)` with a sufficient
height limit. A fitted size can require layout during handoff if the worker
hasn't measured the text yet.

When using ``STULabelLayer`` directly, keep its `renderingTraitCollection` current.
``STULabel/STULabel`` does this for its own layer. Capture UIKit values on the main
actor. A custom drawing block or dynamic color provider may execute on a worker.
Keep views and other main-actor state out of those callbacks.

### Give visible cells priority

Try one serial, user-initiated dispatch queue per list for short, similarly
sized rows. Pass it directly to `renderAsync(on:)`. Keep explicit requests for
visible content independent of that queue. Avoid creating a queue per row or
enclosing the render call in another dispatch block that retains the renderer.

In matched Release simulator runs with **Prefetch rendering** enabled, the
serial queue reduced CPU time per displayed row across four demo configurations
taken together. These included emoji, Hindi and Chinese, with a second Chinese
run using manual row sizing. The comparison changed only the image prefetch
queue and kept the ARC implementation fixed.

Check abrupt jumps as well as reversals. In a separate comparison with manual
sizing, the serial queue reduced average CPU per row, but the 95th percentile
of main-thread CPU time between display callbacks rose. Include rows that
UIKit didn't prefetch in your measurements. In one serial run, four of those
rows still lacked an image at the next callback. All four had one by the
following callback.

For a burst of long articles, the same queue delayed useful images behind other
work. If a newly visible cell often waits, compare the shared concurrent queue at
the same priority, or stop after layout. Use <doc:ChoosingWhatToPrefetch> to
choose the least expensive useful result.

UIKit schedules its own prefetch and cell preparation. Your dispatch queue controls
the work you submit. A serial queue can still overlap UIKit's main-thread work.
Apple illustrates the distinction in [What's New in Cocoa Touch](https://devstreaming-cdn.apple.com/videos/wwdc/2018/202gr4vfnb8iayqu/202/202_whats_new_in_cocoa_touch.pdf#page=17)
and [Make blazing fast lists and collection views](https://developer.apple.com/videos/play/wwdc2021/10252/?time=496).

### Compare one change at a time

1. Use the demo's table view to compare ordinary display, layout prefetch and
   image prefetch. Keep the same content, sizing mode, display policy, device
   and scroll sequence for each pair of Release runs.
2. Try steady scrolling, fast reversals and jumps. Include long text and the
   scripts your app displays. Check the displayed text, margins and line breaks.
3. Count requests, cancellations, and images ready as cells enter. Track late
   images separately from cells that left before you could check. A request
   cancelled after delivery has already paid the drawing cost.
4. Compare main-thread and process CPU per row, along with slow frame intervals.
   Use a physical device to evaluate hitches and energy use. Simulator CPU and
   display callback intervals alone cannot establish either.

## See Also

- <doc:UsingTheDemo>
- <doc:TestingAndBenchmarking>
- ``STULabelLayer/renderingTraitCollection``
- ``STULabelPrerenderer/overrideLinkColor``
