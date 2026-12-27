# Testing and benchmarking STULabel

Reproduce a rendering difference, run the package tests, and compare one operation at a time in Release builds.

## Overview

Open the package in Xcode and select the **STULabel-Package** scheme.
The [CI workflow](https://github.com/jhall-bp/STULabel/blob/master/.github/workflows/ci.yml)
and [package recipes](https://github.com/jhall-bp/STULabel/blob/master/justfile)
use Xcode 27.2 and an iPhone 18 Pro simulator running iOS 27.2.

### Run the regression suite

Choose **Product → Test**. The suite includes Swift, Objective-C ARC and
Objective-C no-ARC targets. The repository's `just test` recipe runs all
three. `just test-fast` skips the full Unicode grapheme corpus and the
Core Text typesetter thread-safety test. Benchmarks require an explicit opt-in.

When stepping through library code, import the
[LLDB data formatters](https://github.com/jhall-bp/STULabel/blob/master/Source/STULabel/stu_label_lldb_formatters.py)
in the debugger to inspect STULabel types.

### Investigate a snapshot difference

The iOS reference images were recorded on iOS 27.0 and verified on iOS 27.2.
Cases with different native rendering use separate `.macCatalyst.png` images
reviewed on macOS 27.3. Core Text rasterization can change pixels along glyph
edges across OS versions. Reproduce a difference on the corresponding platform
before updating a reference or changing its tolerance.

The package pins SnapshotTesting to 1.18.9. Version 1.19.x can read past
grayscale or RGB image buffers while generating failure images. Run
`SnapshotComparisonTests` before upgrading to exercise that failure path,
including perceptual comparison. Look in the test log for failure image paths.

### Measure a single workload

Select the **STULabel-Release** scheme and its
[Release test plan](https://github.com/jhall-bp/STULabel/blob/master/STULabel-Release.xctestplan).
The scheme uses Release for testing. The plan disables coverage and sets
`STU_LAYOUT_BENCHMARKS=1`. Run each selected method alone in a fresh test
process. Avoid overlapping test runs or background rendering.

| Question | Swift Testing method |
| --- | --- |
| How long does layout take after shaping? | `TextFrameLayoutBenchmarks/preshapedMultilingualLayout()` |
| How much work does cancellation avoid? | `RenderTaskBenchmarks/renderingAndCancellation()` |
| What does handing off a completed result cost? | `RenderTaskBenchmarks/matchedPrerenderHandoff()` |
| How do ownership, font adjustment and truncation compare? | `ReviewBenchmarks/textOperations()` |
| What about hit testing, links and selection? | `ReviewBenchmarks/textInteraction()` |
| How do the workloads in the December review compare? | `ReviewBenchmarks/libraryChanges()` |

The equivalent recipe for the first row is
`just benchmark 'TextFrameLayoutBenchmarks/preshapedMultilingualLayout()'`
from the package root. Substitute a method from the table for other runs.

The layout benchmark shapes each string once with Helvetica Neue at 18 points.
It warms up with 500 layouts per workload, then records nine samples of 4,000
layouts each, rotating workload order. Each iteration creates and releases a
``STUTextFrame`` at 120 × 10,000 points and display scale 2. It includes
allocation, layout, line-count access and autorelease-pool cleanup. Shaping and
drawing are outside the timed region. Check the line-count checksum in the log.

### Interpret a change

Run the baseline and candidate with the same benchmark source, inputs, compiler
settings, device, OS and cache conditions. Alternate their order and compare
multiple launches. Verify the rendered output and work completed before
interpreting a timing difference. Report variation, failures, skips and missing
results alongside the measurements. Timing observations are workload-specific.

Use <doc:UsingTheDemo> to check the behavior in a list. A faster operation alone
doesn't establish an improvement in frame delivery or energy use.

## Topics

### December 2026 review

- <doc:RegressionFollowUp>
- <doc:LibraryReviewMeasurements>
- <doc:TechnicalReview>

### Earlier measurements

- <doc:RenderTaskMeasurements>
- <doc:GraphemeMeasurements>
