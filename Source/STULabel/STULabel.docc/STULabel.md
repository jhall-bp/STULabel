# ``STULabel``

Display attributed text in UIKit and prepare layout and images ahead of scrolling.

## Overview

Use ``STULabel/STULabel`` in a view hierarchy or ``STULabelLayer`` when you manage layers
directly. Swift apps can import `STULabelSwift` to use the core API and the Swift overlay together.
See <doc:GettingStarted> to add the package and create a label.

For a scrolling list, start with <doc:PrefetchingLabelContent>. If the cell width or the
time available to prepare a cell varies, see <doc:ChoosingWhatToPrefetch>.

## Topics

### Prefetching

- <doc:PrefetchingLabelContent>
- <doc:ChoosingWhatToPrefetch>
- <doc:TuningPrefetching>
- ``STULabelPrerenderer``

### Getting started

- <doc:GettingStarted>
- <doc:MigratingToSwiftPackage>
- <doc:UsingTheDemo>

### Layout and typography

- <doc:StylingText>
- <doc:LayingOutLabels>
- <doc:UnderstandingTextMetrics>
- <doc:TruncatingText>

### Presenting text

- <doc:InteractingWithLinks>
- ``STULabel/STULabel``
- ``STULabelDelegate``
- ``STULabelLayer``
- ``STULabelLayerDelegate``

### Shaping and drawing text

- <doc:DrawingText>
- ``STUShapedString``
- ``STUTextFrame``
- ``STUTextFrameOptions``

### Working with the project

- <doc:TestingAndBenchmarking>
- <doc:ProjectInformation>
