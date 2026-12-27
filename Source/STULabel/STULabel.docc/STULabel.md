# ``STULabel``

Display attributed text in UIKit and prepare layout and images ahead of scrolling.

## Overview

Use ``STULabel/STULabel`` in a view hierarchy or ``STULabelLayer`` when you manage layers
directly. Swift apps can import `STULabelSwift` to use the core API and the Swift overlay together.

For a scrolling list, start with <doc:PrefetchingLabelContent>. If the cell width or the
time available to prepare a cell varies, see <doc:ChoosingWhatToPrefetch>.

## Topics

### Prefetching

- <doc:PrefetchingLabelContent>
- <doc:ChoosingWhatToPrefetch>
- <doc:TuningPrefetching>
- ``STULabelPrerenderer``

### Presenting text

- ``STULabel/STULabel``
- ``STULabelDelegate``
- ``STULabelLayer``
- ``STULabelLayerDelegate``

### Shaping and drawing text

- ``STUShapedString``
- ``STUTextFrame``
- ``STUTextFrameOptions``

### Working with the project

- <doc:TestingAndBenchmarking>
