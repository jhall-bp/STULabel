# STULabel performance review

26 December 2026 · [Release samples and input digests](2026-12-26-performance.json) · [Benchmark fixtures](../Tests/STULabelTests/ReviewTextBenchmarks.swift)

**24 of 140 targeted workloads reached 10× by median wall time.** 23 reached 10× in every matched pair. In total, 47 were at least twice as fast by median. The updated build was faster in all 16 pairs on 116 workloads.

Each workload measures one operation at one input size on the arm64 iPhone 18 Pro simulator. Including 48 controls, 173 of 188 cases had a lower median and 123 were faster in all 16 pairs. These measurements do not predict scroll performance or app launch time on a physical device.

| Operation | Original | Updated | Speedup | Faster pairs |
| --- | ---: | ---: | ---: | ---: |
| Construct and release a prerenderer | 405 ns | 175 ns | 2.31× | 16/16 |
| Construct, size and assign styled text | 511 ns | 268 ns | 1.90× | 16/16 |
| Render text needing defaults | 33.8 µs | 31.7 µs | 1.07× | 16/16 |
| Assign the same immutable text to a layer | 113 ns | 76.2 ns | 1.48× | 16/16 |
| Alternate two fully styled strings | 219 ns | 175 ns | 1.25× | 16/16 |
| Alternate strings with 96 links and missing defaults | 170.1 µs | 169.9 µs | 1.00× | 9/16 |
| Enable Dynamic Type with two fixed fonts across 96 links | 36.4 µs | 3.03 µs | 12.01× | 16/16 |
| Enable Dynamic Type with two preferred fonts across 96 links | 155.8 µs | 89.8 µs | 1.73× | 16/16 |
| Selection bounds in a 1,024-character Latin run | 4.66 µs | 336 ns | 13.87× | 16/16 |
| Hit test in the same Latin run | 8.22 µs | 591 ns | 13.91× | 16/16 |
| Selection bounds in mixed Latin and Hebrew text | 1.55 µs | 828 ns | 1.88× | 16/16 |
| Selection bounds at the end of 2,048 alternating runs | 17.5 µs | 14.4 µs | 1.22× | 16/16 |
| One-line preview of 46,081 pre-shaped UTF-16 units | 141.0 µs | 6.98 µs | 20.21× | 16/16 |
| Clip 16,384 pre-shaped paragraphs to one line | 133.8 µs | 1.05 µs | 127.63× | 16/16 |
| Lay out a scope keeping 16,383 of 16,384 lines, plus following text | 182.1 ms | 15.6 ms | 11.71× | 16/16 |
| Find the last token in a one-line preview of 16,384 paragraphs | 13.8 µs | 43.8 ns | 316.08× | 16/16 |
| Map a token to its original range across 16,384 paragraphs | 14.0 µs | 50.8 ns | 275.38× | 16/16 |
| Nearest rectangle near the end of 16,384 lines | 25.0 µs | 152 ns | 164.00× | 16/16 |
| Nearest of 4,096 links at changing positions, 10-point radius | 176 ns | 160 ns | 1.10× | 16/16 |
| Nearest of 4,096 links at changing positions, unlimited distance | 12.6 µs | 157 ns | 80.34× | 16/16 |
| Rebuild accessibility elements for a one-line preview of 4,096 paragraphs | 27.8 µs | 2.48 µs | 11.22× | 16/16 |
| Constrain a hit to the middle half of a 4,096-character line | 4.33 µs | 764 ns | 5.66× | 16/16 |

## What changed

### ARC and label setup

[STULabelPrerenderer](../Source/STULabel/STULabelPrerenderer.mm) now uses ordinary NSObject allocation, initialization and ARC destruction. The public Objective-C and Swift APIs are unchanged. The production `STULabelNoARC` target and its manual object construction and destruction are gone. The separate non-ARC [test](../Tests/STULabelTestsObjCNoARC/NSFoundationSupportTests-no-ARC.mm) still checks retain counts for the Foundation helpers.

The Objective-C object and its [C++ render task](../Source/STULabel/Internal/LabelRenderTask.mm) now use two allocations. This lets a scheduled task finish cancellation after the owner and its subclass storage are gone. Layers waiting on a shared task keep one strong reference to the owner until the last layer leaves. The existing task reference flags decide when to free the task.

The largest setup saving came from requesting the preferred body font only when shaping finds missing font attributes. The early trials below isolated this cost. Each row compares its own matched original and trial builds using the same two setup operations. These 20 diagnostic launches are separate from the final comparison.

| ARC trial | Construction | Configuration | Pairs |
| --- | ---: | ---: | ---: |
| ARC with a C++ owning ivar and eager default font lookup | 240 ns → 256 ns (0.93×) | 311 ns → 322 ns (0.97×) | 4 |
| ARC with explicit task release in dealloc and eager default font lookup | 241 ns → 246 ns (0.98×) | 312 ns → 313 ns (1.00×) | 2 |
| ARC with explicit task release in dealloc and deferred default font lookup | 240 ns → 117 ns (2.05×) | 310 ns → 187 ns (1.66×) | 4 |

When [applying defaults](../Source/STULabel/Internal/LabelParameters.mm), the label keeps a fully styled immutable string and handles a single style directly. For mixed styles, it fills missing fonts and colors independently, starting at the first gap for each key. This preserves explicit attributes, links and emphasis. [Dynamic Type adjustment](../Source/STULabel/NSAttributedString+STUDynamicTypeFontScaling.m) creates an editable copy on the first change and reuses up to eight font adjustments by identity within one call. Fixed fonts can reuse their existing objects. Changed preferred fonts still require edits.

### Text ranges and layout

* [Glyph ranges](../Source/STULabel/Internal/GlyphStringRanges.hpp) use binary searches for whole-glyph boundaries on longer monotone runs, preserving repeated indices and RTL order. Partial selections on ordinary lines retain the widths of earlier runs and skip measuring unrelated later runs. Short runs, partial ligatures and runs with [Core Text’s nonmonotonic flag](https://developer.apple.com/documentation/coretext/ctrunstatus/nonmonotonic) retain the detailed walk. [Hit testing](../Source/STULabel/Internal/TextFrame-PointToIndex.mm) checks a candidate from positions against typographic widths. It keeps the original accumulation order at boundaries and ligature carets.
* [Shaping](../Source/STULabel/Internal/ShapedString.mm) records the first line terminator while finding paragraph boundaries. The paragraph record stayed at 128 bytes on the tested arm64 build. One-line previews can reuse the recorded offset. Initial shaping remains a separate cost.
* [Layout](../Source/STULabel/Internal/TextFrameLayouter.mm) finds paragraph slices by binary search. An unscaled clipped frame without truncation scopes can prepare at most one paragraph per allowed line. The height check now tests the current paragraph before looking through a scope, eliminating a repeated scan on long documents.
* [Token styling](../Source/STULabel/Internal/TextFrameLayouter-LineTruncation.mm) follows effective attribute ranges while ignoring trailing whitespace. [Truncated string creation](../Source/STULabel/Internal/TextFrame-TruncatedAttributedString.mm) copies the retained pieces around a final token when the omitted text spans at least 12,288 UTF-16 units. Ordinary strings keep the copy-and-edit path.
* [Index conversion](../Source/STULabel/Internal/TextFrame-IndexConversion.mm), last token lookup, token release, displayed paragraph traversal and accessibility use the line table to skip hidden continuations. Single-line frames also skip line searches in index conversion, hit testing and text selection. The layouter keeps paragraph records for the entire excision, even if clipping stops at a token. Token conversion treats the retained paragraph terminator as visible text. VoiceOver can still request the full original string.

### Interaction

* [Link geometry](../Source/STULabel/Internal/TextLineSpan.mm) uses full-line bounds for single runs, skips an unnecessary sort when spans are ordered, and counts visible tag groups while merging. A frame without links returns the shared empty array.
* [Nearest link](../Source/STULabel/STUTextLink.mm) uses a single height search, narrows a wide radius with a nearby candidate and visits ties in document order. [Nearest rectangle](../Source/STULabel/STUTextRectArray.mm) searches by height only when both sets of line edges are ordered and there are at least 16 lines. Overlapping lines with reversed edges keep the full scan.
* [Caret lookups](../Source/STULabel/Internal/TextInputCarets.hpp) bound the visual stops of a selection on long lines with monotone storage order. Mixed-direction selections, equal distances and directional boundaries retain their original handling.

## Limits and tradeoffs

Of the 24 workloads at or above 10×, 10 use 16,384 paragraphs and 6 use unlimited-distance link searches. Each input size counts separately. All 24 also reached 10× in current-thread CPU time.

* **Previews start with shaped text.** Shaping the 46,081-unit input took 3.55 ms in both builds. A one-line truncated preview of 16,384 paragraphs still keeps the public paragraph records and improved by 1.06×. Clipping without a scope can omit those records.
* **Search distance matters.** With changing positions among 4,096 links, a ten-point search radius gave 1.10×. Removing the distance limit gave 80.34×.
* **Text updates vary by style.** Setting the same immutable object measures an identity check. Separate tests alternate between distinct strings. Assigning 96 linked fragments with missing defaults took 170.1 µs originally and 169.9 µs after the change. The Dynamic Type workloads with 96 links alternate between two fonts. More distinct fonts can reduce reuse.
* **Setup and drawing have different costs.** Construction includes destruction of the prerenderer. Rendering also pays for a deferred default-font lookup when needed. Displaying a label with links went from 107.7 µs to 107.3 µs. Asynchronous layout and rendering went from 105.9 µs to 106.1 µs.

Across all 188 workloads, 101 had at least 10% lower median wall time. The 15 higher medians were all within 2% of the original. Each also had at least one faster pair. The five largest increases by percentage are listed below.

* `11/accessibility/unsupported-link-activation` took 219 ns → 222 ns (+1.7%, pairs -1.1% to +3.0%).
* `assign/font-only` took 89.3 µs → 90.5 µs (+1.4%, pairs -0.9% to +5.0%).
* `06/touch/overlay-move` took 5.85 µs → 5.91 µs (+1.1%, pairs -1.6% to +3.0%).
* `10/accessibility/short` took 2.68 µs → 2.70 µs (+0.8%, pairs -0.6% to +3.0%).
* `shape/separator` took 3.54 ms → 3.56 ms (+0.5%, pairs -1.1% to +2.8%).

## Correctness checks

* The [lifecycle tests](../Tests/STULabelTests/SharedPrerendererLifecycleTests.swift) cover subclass storage, abandonment before execution, multiple waiting layers, detachment, cancellation and delivery. [Font tests](../Tests/STULabelTests/DynamicTypeFontScalingTests.swift) exercise fallback attributes and in-place and copying adjustments.
* [Scale trials](../Source/STULabel/Internal/TextFrameLayouter-Scaling.mm) measure the whole string before applying final constraints and discard incomplete trial layouts when cancelled. Regressions cover [the minimum scale](../Tests/STULabelTests/ShapedStringTests.swift) and [cancellation on the first line of a new trial](../Tests/STULabelTests/TextFrameLayoutInfoTests.swift).
* [Truncation tests](../Tests/STULabelTests/TextFrameTruncationTests.swift) check the original range of a scoped token, positions inside hidden paragraphs and the retained CRLF after the token. Further cases cover [rendering parity](../Tests/STULabelTests/TextRenderingParityTests.swift), [links and accessibility](../Tests/STULabelTests/AccessibilityLinkTests.swift) and [selection](../Tests/STULabelTests/UITextInputTests.swift). Counting visible groups while merging spans preserves a link whose first style has no ink.
* Separate checks on temporary test copies exercised 576 frames and 89,088 lookups at the two ends of truncation tokens. All 67,990 original positions in five more scoped documents mapped to the expected positions. The layer and prerenderer preserved explicit styling and filled missing defaults in 1,024 cases. Ninety font-adjustment checks against the attributes present before editing also passed.
* On matched temporary builds, the original and updated code produced the same signatures for 1,320 geometry inputs, covering 43,638 range or bounds queries, 54,145 hit tests and 2,494 rendered buffers. Additional comparisons covered 2,036 link rectangles, 101,800 link queries, 57,600 selection queries and 3,336 positions near glyph boundaries. These probes were absent from the benchmark builds used for the tables.

### Full suite results

These counts include parameterized cases. Both Debug destinations ran the suite twice. Each pass had the same results.

| Configuration | Suite passes | Passed | Failed | Skipped | No result |
| --- | ---: | ---: | ---: | ---: | ---: |
| iOS simulator Release | 1 | 535 | 0 | 0 | 3 |
| iOS simulator Debug | 2 | 1,062 | 0 | 12 | 2 |
| Mac Catalyst Debug | 2 | 1,042 | 0 | 30 | 2 |

* Each Debug pass skipped six opt-in benchmarks. Each Catalyst pass also skipped seven window tests and two pasteboard tests that ran on the simulator.
* Xcode reported no result for the empty `SnapshotTestCase` base class once per pass, and for the Debug-only `GlyphBoundsCacheTests/testFallbackToFloatBounds` and `stu_AllocationTests/testAllocatorBasePreconditionAssert` in Release. Both tests passed in Debug on both platforms.
* The Catalyst console logged system Core Data connection errors during the run. Both passes completed normally. The [standalone package consumer](../Integration/PackageConsumer/Package.swift) also built for the simulator and Mac Catalyst, recompiling all four corrected implementation files without the production `STULabelNoARC` target.

## How to reproduce the comparison

1. Use production `Source`, `Package.swift` and `Package.resolved` from `5eb4dce909527a3cafe7c76d3d5112600a7453e0` for A and this change for B. Give both copies the same updated `Tests`, their linked Demo fixtures, the [Release plan](../STULabel-Release.xctestplan) and the shared Release scheme. Check the path and content digests in the [sample file](2026-12-26-performance.json).
2. In Xcode, select the `STULabel-Release` scheme and plan. Run **only one** method from the tables below in a fresh test process at a time. The plan enables `STU_LAYOUT_BENCHMARKS=1`. The measurements used Xcode 27.3.0 through Xcode MCP, arm64 iPhone 18 Pro simulator, iOS 27.3 (24C64). The build logs show Clang `-Os` and Swift `-O -whole-module-optimization` with coverage disabled.
3. Run `ABBABAABBAABABBA` for each of the six methods, then repeat with `BAABABBAABBABAAB`. Pair adjacent launches. This gives 16 comparisons per method and 192 processes in total. The table shows the median of the 16 per-process medians for each build. The speedup divides the original time by the updated time. A faster pair means a strictly lower median wall time in B.
4. Check the results, checksums and sample counts. Wall time and, where recorded, current-thread CPU time are per operation. The CPU time excludes work on other threads. Each run that recorded thermal state began and ended nominal. First-use measurements and timings from whole-suite test runs are excluded from the comparison.

Both series used byte-identical production inputs per build. Both builds and both series used the same 227 test inputs. The ARC diagnostics are earlier experiments using their own fixtures.

[Review benchmarks](../Tests/STULabelTests/ReviewBenchmarks.swift) warm one batch per workload and record nine batches with rotating order. Each operation includes autorelease-pool cleanup. The text benchmarks time first access to the truncated string on a fresh prebuilt frame separately from constructing and reading a frame. The styled-line benchmarks alternate two fonts for every character and query the second, middle and final characters. The interaction benchmarks build their inputs outside timing. The moving-link tests cycle through 256 points, some just outside the text.

[Multilingual layout](../Tests/STULabelTests/TextFrameLayoutBenchmarks.swift) warms 500 layouts and records nine batches of 4,000. [Rendering](../Tests/STULabelTests/RenderTaskBenchmarks.swift) warms 100 operations and records nine batches of 500. Cancellation records 15 latencies after two warm-ups on 500 words. Every timed cancellation made one hyphenation call. The handoff test warms 500,000 operations before nine batches of 100,000.

## All 188 workloads

Negative changes mean lower time. Ratios use unrounded medians. Small differences can reflect ordinary variation. The raw samples retain launch order, warm-ups and iteration counts where reported, wall time, CPU time where available, and agreed checksums or cancellation call counts.

<details>
<summary>Text preparation, glyphs and truncation (104)</summary>

`ReviewBenchmarks/textOperations()`

| Workload | Original | Updated | Speedup | Wall change | CPU change | Faster pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `prerender/construct` | 405 ns | 175 ns | 2.31× | -56.7% | -56.8% | 16/16 |
| `prerender/configure` | 511 ns | 268 ns | 1.90× | -47.5% | -47.5% | 16/16 |
| `prerender/abandon` | 721 ns | 475 ns | 1.52× | -34.2% | -34.2% | 16/16 |
| `prerender/layout-explicit` | 3.22 µs | 2.79 µs | 1.15× | -13.3% | -13.4% | 16/16 |
| `prerender/render-explicit` | 24.1 µs | 23.6 µs | 1.02× | -2.1% | -2.0% | 15/16 |
| `prerender/layout-default` | 9.67 µs | 7.64 µs | 1.27× | -21.0% | -21.0% | 16/16 |
| `prerender/render-default` | 33.8 µs | 31.7 µs | 1.07× | -6.1% | -6.1% | 16/16 |
| `adjust/single` | 264 ns | 227 ns | 1.17× | -14.3% | -14.4% | 16/16 |
| `label-adjust/single` | 785 ns | 701 ns | 1.12× | -10.7% | -10.8% | 16/16 |
| `adjust/fixed` | 10.6 µs | 2.23 µs | 4.75× | -78.9% | -79.0% | 16/16 |
| `label-adjust/fixed` | 36.4 µs | 3.03 µs | 12.01× | -91.7% | -91.7% | 16/16 |
| `adjust/preferred` | 35.6 µs | 25.7 µs | 1.38× | -27.8% | -28.1% | 16/16 |
| `label-adjust/preferred` | 155.8 µs | 89.8 µs | 1.73× | -42.3% | -42.4% | 16/16 |
| `assign/unchanged` | 113 ns | 76.2 ns | 1.48× | -32.5% | -32.4% | 16/16 |
| `assign/plain` | 2.31 µs | 906 ns | 2.55× | -60.7% | -60.8% | 16/16 |
| `assign/complete` | 219 ns | 175 ns | 1.25× | -20.0% | -19.8% | 16/16 |
| `assign/links` | 170.1 µs | 169.9 µs | 1.00× | -0.1% | -0.1% | 9/16 |
| `assign/font-only` | 89.3 µs | 90.5 µs | 0.99× | +1.4% | +1.3% | 5/16 |
| `rect/short` | 378 ns | 253 ns | 1.49× | -33.0% | -32.9% | 16/16 |
| `highlight/short` | 492 ns | 381 ns | 1.29× | -22.5% | -22.5% | 16/16 |
| `hit/short` | 502 ns | 266 ns | 1.89× | -47.0% | -47.0% | 16/16 |
| `rect/long` | 4.66 µs | 336 ns | 13.87× | -92.8% | -92.8% | 16/16 |
| `highlight/long` | 4.78 µs | 484 ns | 9.89× | -89.9% | -89.9% | 16/16 |
| `hit/long` | 8.22 µs | 591 ns | 13.91× | -92.8% | -92.8% | 16/16 |
| `rect/rtl` | 4.70 µs | 335 ns | 14.05× | -92.9% | -92.9% | 16/16 |
| `highlight/rtl` | 4.83 µs | 477 ns | 10.12× | -90.1% | -90.1% | 16/16 |
| `hit/rtl` | 8.47 µs | 862 ns | 9.84× | -89.8% | -89.8% | 16/16 |
| `rect/emoji` | 639 ns | 476 ns | 1.34× | -25.5% | -25.6% | 16/16 |
| `highlight/emoji` | 866 ns | 701 ns | 1.23× | -19.0% | -19.0% | 16/16 |
| `hit/emoji` | 744 ns | 551 ns | 1.35× | -25.9% | -25.7% | 16/16 |
| `rect/mixed` | 1.55 µs | 828 ns | 1.88× | -46.7% | -46.7% | 16/16 |
| `highlight/mixed` | 1.66 µs | 929 ns | 1.79× | -44.1% | -44.2% | 16/16 |
| `hit/mixed` | 2.61 µs | 1.84 µs | 1.42× | -29.5% | -29.4% | 16/16 |
| `runs/rect/left/8` | 259 ns | 222 ns | 1.16× | -14.1% | -14.0% | 16/16 |
| `runs/hit/left/8` | 290 ns | 245 ns | 1.18× | -15.6% | -15.6% | 16/16 |
| `runs/rect/middle/8` | 260 ns | 233 ns | 1.11× | -10.2% | -10.0% | 16/16 |
| `runs/hit/middle/8` | 323 ns | 283 ns | 1.14× | -12.3% | -12.1% | 16/16 |
| `runs/rect/right/8` | 258 ns | 241 ns | 1.07× | -6.7% | -6.7% | 15/16 |
| `runs/hit/right/8` | 331 ns | 299 ns | 1.11× | -9.8% | -10.0% | 16/16 |
| `runs/rect/left/512` | 4.54 µs | 1.52 µs | 2.98× | -66.5% | -66.5% | 16/16 |
| `runs/hit/left/512` | 4.51 µs | 1.38 µs | 3.27× | -69.4% | -69.4% | 16/16 |
| `runs/rect/middle/512` | 4.51 µs | 2.83 µs | 1.60× | -37.4% | -37.4% | 16/16 |
| `runs/hit/middle/512` | 7.04 µs | 5.48 µs | 1.29× | -22.2% | -22.5% | 16/16 |
| `runs/rect/right/512` | 4.54 µs | 4.17 µs | 1.09× | -8.1% | -8.1% | 16/16 |
| `runs/hit/right/512` | 9.59 µs | 8.81 µs | 1.09× | -8.1% | -8.1% | 15/16 |
| `runs/rect/left/2048` | 17.7 µs | 5.79 µs | 3.05× | -67.2% | -67.3% | 16/16 |
| `runs/hit/left/2048` | 17.5 µs | 5.60 µs | 3.12× | -68.0% | -68.1% | 16/16 |
| `runs/rect/middle/2048` | 17.5 µs | 10.4 µs | 1.69× | -40.7% | -40.7% | 16/16 |
| `runs/hit/middle/2048` | 27.5 µs | 20.3 µs | 1.35× | -26.2% | -26.1% | 16/16 |
| `runs/rect/right/2048` | 17.5 µs | 14.4 µs | 1.22× | -17.7% | -17.9% | 16/16 |
| `runs/hit/right/2048` | 37.2 µs | 34.3 µs | 1.08× | -7.8% | -7.8% | 16/16 |
| `shape/short` | 5.04 µs | 5.02 µs | 1.00× | -0.2% | -0.2% | 9/16 |
| `preview/short` | 3.51 µs | 3.40 µs | 1.03× | -3.0% | -3.1% | 16/16 |
| `shape/latin` | 3.36 ms | 3.35 ms | 1.00× | -0.3% | -0.2% | 9/16 |
| `preview/latin` | 81.6 µs | 10.1 µs | 8.04× | -87.6% | -87.5% | 16/16 |
| `shape/utf16` | 3.55 ms | 3.55 ms | 1.00× | +0.1% | +0.3% | 7/16 |
| `preview/utf16` | 141.0 µs | 6.98 µs | 20.21× | -95.1% | -95.0% | 16/16 |
| `shape/separator` | 3.54 ms | 3.56 ms | 1.00× | +0.5% | +0.4% | 5/16 |
| `preview/separator` | 147.5 µs | 13.4 µs | 11.04× | -90.9% | -90.9% | 16/16 |
| `layout-and-read/short` | 7.84 µs | 7.70 µs | 1.02× | -1.7% | -1.7% | 13/16 |
| `first-read/short` | 797 ns | 796 ns | 1.00× | -0.1% | -0.0% | 9/16 |
| `layout-and-read/rich` | 193.2 µs | 159.6 µs | 1.21× | -17.4% | -17.4% | 16/16 |
| `first-read/rich` | 12.1 µs | 2.25 µs | 5.37× | -81.4% | -81.3% | 16/16 |
| `layout-and-read/paragraphs` | 87.1 µs | 23.2 µs | 3.75× | -73.3% | -73.3% | 16/16 |
| `first-read/paragraphs` | 4.14 µs | 2.72 µs | 1.52× | -34.3% | -34.4% | 15/16 |
| `slice/8` | 1.05 µs | 1.04 µs | 1.00× | -0.2% | -0.2% | 6/16 |
| `clip/8` | 1.03 µs | 1.02 µs | 1.02× | -1.8% | -1.8% | 14/16 |
| `rects/8` | 453 ns | 302 ns | 1.50× | -33.3% | -33.3% | 16/16 |
| `closest/8` | 53.9 ns | 53.5 ns | 1.01× | -0.7% | -0.7% | 11/16 |
| `no-links/8` | 133 ns | 74.3 ns | 1.79× | -44.2% | -44.2% | 16/16 |
| `preview/paragraphs/8` | 2.92 µs | 2.89 µs | 1.01× | -1.0% | -1.1% | 13/16 |
| `map/last-token/8` | 45.0 ns | 42.3 ns | 1.06× | -6.0% | -6.0% | 13/16 |
| `map/to-token/8` | 54.7 ns | 47.5 ns | 1.15× | -13.2% | -13.3% | 16/16 |
| `map/from-token/8` | 52.3 ns | 50.1 ns | 1.04× | -4.2% | -4.2% | 16/16 |
| `map/scope/8` | 44.8 ns | 42.8 ns | 1.05× | -4.3% | -4.3% | 14/16 |
| `links/8` | 529 ns | 493 ns | 1.07× | -6.8% | -6.8% | 16/16 |
| `scale/8` | 22.0 µs | 21.8 µs | 1.01× | -0.9% | -0.9% | 9/16 |
| `scope/8` | 12.3 µs | 11.1 µs | 1.11× | -10.1% | -10.0% | 10/16 |
| `slice/512` | 1.26 µs | 1.05 µs | 1.21× | -17.1% | -17.1% | 16/16 |
| `clip/512` | 8.09 µs | 1.03 µs | 7.86× | -87.3% | -87.3% | 16/16 |
| `rects/512` | 25.6 µs | 14.3 µs | 1.80× | -44.3% | -44.3% | 16/16 |
| `closest/512` | 841 ns | 90.4 ns | 9.31× | -89.3% | -89.3% | 16/16 |
| `no-links/512` | 535 ns | 75.7 ns | 7.06× | -85.8% | -85.9% | 16/16 |
| `preview/paragraphs/512` | 18.0 µs | 17.6 µs | 1.02× | -2.3% | -2.3% | 11/16 |
| `map/last-token/512` | 289 ns | 43.5 ns | 6.64× | -84.9% | -85.0% | 16/16 |
| `map/to-token/512` | 270 ns | 48.1 ns | 5.62× | -82.2% | -82.2% | 16/16 |
| `map/from-token/512` | 273 ns | 50.4 ns | 5.41× | -81.5% | -81.6% | 16/16 |
| `map/scope/512` | 288 ns | 43.9 ns | 6.55× | -84.7% | -84.8% | 16/16 |
| `links/512` | 1.34 µs | 492 ns | 2.71× | -63.2% | -63.2% | 16/16 |
| `scale/512` | 47.2 µs | 41.7 µs | 1.13× | -11.5% | -11.6% | 16/16 |
| `scope/512` | 574.7 µs | 465.9 µs | 1.23× | -18.9% | -19.0% | 16/16 |
| `slice/16384` | 14.8 µs | 1.16 µs | 12.80× | -92.2% | -92.2% | 16/16 |
| `clip/16384` | 133.8 µs | 1.05 µs | 127.6× | -99.2% | -99.2% | 16/16 |
| `rects/16384` | 885.3 µs | 444.6 µs | 1.99× | -49.8% | -49.8% | 16/16 |
| `closest/16384` | 25.0 µs | 152 ns | 164.0× | -99.4% | -99.4% | 16/16 |
| `no-links/16384` | 15.7 µs | 76.1 ns | 205.7× | -99.5% | -99.5% | 16/16 |
| `preview/paragraphs/16384` | 337.2 µs | 316.6 µs | 1.06× | -6.1% | -6.0% | 16/16 |
| `map/last-token/16384` | 13.8 µs | 43.8 ns | 316.1× | -99.7% | -99.7% | 16/16 |
| `map/to-token/16384` | 17.2 µs | 48.0 ns | 359.4× | -99.7% | -99.7% | 16/16 |
| `map/from-token/16384` | 14.0 µs | 50.8 ns | 275.4× | -99.6% | -99.6% | 16/16 |
| `map/scope/16384` | 13.8 µs | 43.7 ns | 316.5× | -99.7% | -99.7% | 16/16 |
| `links/16384` | 31.2 µs | 494 ns | 63.26× | -98.4% | -98.4% | 16/16 |
| `scale/16384` | 560.8 µs | 449.2 µs | 1.25× | -19.9% | -19.8% | 16/16 |
| `scope/16384` | 182.1 ms | 15.6 ms | 11.71× | -91.5% | -91.5% | 16/16 |

</details>

<details>
<summary>Links, accessibility and text selection (36)</summary>

`ReviewBenchmarks/textInteraction()`

| Workload | Original | Updated | Speedup | Wall change | CPU change | Faster pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `links/one/8` | 706 ns | 588 ns | 1.20× | -16.7% | -16.9% | 16/16 |
| `links/each/8` | 1.46 µs | 1.34 µs | 1.09× | -8.2% | -8.3% | 16/16 |
| `closest-link/touch/8` | 89.8 ns | 79.2 ns | 1.13× | -11.7% | -11.8% | 16/16 |
| `closest-link/near/8` | 93.7 ns | 84.8 ns | 1.11× | -9.5% | -9.7% | 16/16 |
| `closest-link/any/8` | 115 ns | 86.9 ns | 1.32× | -24.5% | -24.4% | 16/16 |
| `closest-link/gap/8` | 115 ns | 87.2 ns | 1.32× | -24.2% | -24.1% | 16/16 |
| `moving-link/near/8` | 115 ns | 111 ns | 1.03× | -3.3% | -3.3% | 15/16 |
| `moving-link/any/8` | 160 ns | 113 ns | 1.41× | -29.1% | -29.1% | 16/16 |
| `accessibility/preview/8` | 2.30 µs | 2.23 µs | 1.03× | -2.9% | -2.9% | 16/16 |
| `selection/closest/8` | 684 ns | 627 ns | 1.09× | -8.3% | -8.1% | 16/16 |
| `selection/farthest/8` | 498 ns | 492 ns | 1.01× | -1.3% | -1.4% | 14/16 |
| `selection/caret/8` | 264 ns | 251 ns | 1.05× | -5.1% | -5.1% | 16/16 |
| `links/one/512` | 42.5 µs | 30.7 µs | 1.38× | -27.7% | -27.6% | 16/16 |
| `links/each/512` | 105.5 µs | 93.0 µs | 1.13× | -11.9% | -11.9% | 16/16 |
| `closest-link/touch/512` | 102 ns | 90.1 ns | 1.13× | -11.8% | -11.6% | 16/16 |
| `closest-link/near/512` | 121 ns | 114 ns | 1.07× | -6.2% | -6.7% | 16/16 |
| `closest-link/any/512` | 1.92 µs | 116 ns | 16.52× | -93.9% | -94.0% | 16/16 |
| `closest-link/gap/512` | 1.91 µs | 115 ns | 16.70× | -94.0% | -94.0% | 16/16 |
| `moving-link/near/512` | 136 ns | 134 ns | 1.01× | -0.9% | -0.6% | 13/16 |
| `moving-link/any/512` | 1.66 µs | 136 ns | 12.18× | -91.8% | -91.8% | 16/16 |
| `accessibility/preview/512` | 5.62 µs | 2.43 µs | 2.31× | -56.7% | -56.7% | 16/16 |
| `selection/closest/512` | 1.24 µs | 718 ns | 1.73× | -42.3% | -42.2% | 16/16 |
| `selection/farthest/512` | 646 ns | 547 ns | 1.18× | -15.4% | -15.1% | 16/16 |
| `selection/caret/512` | 311 ns | 288 ns | 1.08× | -7.6% | -7.5% | 16/16 |
| `links/one/4096` | 333.8 µs | 231.2 µs | 1.44× | -30.7% | -30.6% | 16/16 |
| `links/each/4096` | 839.7 µs | 733.6 µs | 1.14× | -12.6% | -12.6% | 16/16 |
| `closest-link/touch/4096` | 119 ns | 105 ns | 1.13× | -11.9% | -11.8% | 16/16 |
| `closest-link/near/4096` | 137 ns | 129 ns | 1.07× | -6.1% | -6.0% | 16/16 |
| `closest-link/any/4096` | 15.0 µs | 134 ns | 111.4× | -99.1% | -99.1% | 16/16 |
| `closest-link/gap/4096` | 15.0 µs | 132 ns | 113.2× | -99.1% | -99.1% | 16/16 |
| `moving-link/near/4096` | 176 ns | 160 ns | 1.10× | -9.1% | -9.0% | 16/16 |
| `moving-link/any/4096` | 12.6 µs | 157 ns | 80.34× | -98.8% | -98.8% | 16/16 |
| `accessibility/preview/4096` | 27.8 µs | 2.48 µs | 11.22× | -91.1% | -91.1% | 16/16 |
| `selection/closest/4096` | 4.33 µs | 764 ns | 5.66× | -82.3% | -82.3% | 16/16 |
| `selection/farthest/4096` | 1.34 µs | 575 ns | 2.33× | -57.0% | -57.0% | 16/16 |
| `selection/caret/4096` | 331 ns | 308 ns | 1.08× | -7.0% | -7.1% | 16/16 |

</details>

<details>
<summary>Library controls (36)</summary>

`ReviewBenchmarks/libraryChanges()`

| Workload | Original | Updated | Speedup | Wall change | CPU change | Faster pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `04/truncate-stable` | 4.73 µs | 4.66 µs | 1.02× | -1.7% | -1.6% | 16/16 |
| `04/truncate-alternating-font` | 13.8 µs | 13.7 µs | 1.00× | -0.3% | -0.3% | 12/16 |
| `05/layout-Latin` | 61.6 µs | 60.3 µs | 1.02× | -2.0% | -1.8% | 14/16 |
| `05/layout-Arabic` | 122.9 µs | 121.9 µs | 1.01× | -0.9% | -0.9% | 16/16 |
| `05/layout-Emoji` | 26.7 µs | 26.7 µs | 1.00× | +0.1% | +0.0% | 8/16 |
| `05/layout-Indic` | 38.9 µs | 38.7 µs | 1.01× | -0.5% | -0.5% | 13/16 |
| `05/layout-CJK` | 136.9 µs | 135.8 µs | 1.01× | -0.8% | -0.8% | 14/16 |
| `05/fallback-layout-only` | 31.0 µs | 30.9 µs | 1.00× | -0.3% | -0.4% | 12/16 |
| `05/fallback-layout-and-bounds` | 35.9 µs | 35.6 µs | 1.01× | -0.9% | -0.9% | 12/16 |
| `05/fallback-draw-override` | 138.0 µs | 137.7 µs | 1.00× | -0.2% | -0.1% | 9/16 |
| `12/shape-64` | 57.9 µs | 57.6 µs | 1.00× | -0.4% | -0.4% | 13/16 |
| `12/shape-4095` | 3.46 ms | 3.47 ms | 1.00× | +0.2% | +0.3% | 7/16 |
| `12/shape-4096` | 3.44 ms | 3.45 ms | 1.00× | +0.1% | -0.0% | 8/16 |
| `12/shape-4097` | 3.45 ms | 3.44 ms | 1.00× | -0.1% | -0.1% | 9/16 |
| `05/bounds-latin` | 5.91 µs | 5.84 µs | 1.01× | -1.2% | -1.1% | 13/16 |
| `05/bounds-emoji` | 15.2 µs | 15.0 µs | 1.01× | -1.0% | -1.0% | 13/16 |
| `05/bounds-many` | 26.5 µs | 26.3 µs | 1.01× | -0.5% | -0.5% | 10/16 |
| `05/bounds-overflow` | 27.1 µs | 26.9 µs | 1.01× | -1.1% | -0.8% | 13/16 |
| `01/measure-empty-then-replace` | 5.06 µs | 5.02 µs | 1.01× | -0.8% | -0.8% | 10/16 |
| `01/replace-nonempty-control` | 11.0 µs | 10.8 µs | 1.01× | -1.2% | -1.2% | 13/16 |
| `01/empty-schedule-and-configure` | 732 ns | 508 ns | 1.44× | -30.6% | -30.6% | 16/16 |
| `02/refit-short-then-paragraph` | 61.1 µs | 60.9 µs | 1.00× | -0.3% | -0.4% | 16/16 |
| `02/move-plain-frame-control` | 75.1 ns | 75.2 ns | 1.00× | +0.1% | +0.3% | 8/16 |
| `02/move-linked-frame-and-read-bounds` | 362 ns | 362 ns | 1.00× | -0.1% | +0.1% | 10/16 |
| `03/configure-and-override-color` | 510 ns | 505 ns | 1.01× | -1.1% | -1.1% | 11/16 |
| `03/configure-and-retint-pending-link` | 448 ns | 449 ns | 1.00× | +0.2% | +0.2% | 10/16 |
| `08/configure-and-measure-published` | 272 ns | 273 ns | 1.00× | +0.1% | +0.2% | 9/16 |
| `08/configure-and-measure-narrower` | 26.1 µs | 25.3 µs | 1.03× | -3.0% | -2.9% | 15/16 |
| `09/configure-two-release-preferences` | 491 ns | 491 ns | 1.00× | +0.0% | -0.0% | 8/16 |
| `06/touch/no-overlay` | 673 ns | 667 ns | 1.01× | -0.9% | -0.8% | 15/16 |
| `06/touch/overlay-move` | 5.85 µs | 5.91 µs | 0.99× | +1.1% | +1.1% | 3/16 |
| `10/accessibility/short` | 2.68 µs | 2.70 µs | 0.99× | +0.8% | +0.8% | 3/16 |
| `10/accessibility/long` | 48.1 µs | 47.9 µs | 1.00× | -0.4% | -0.2% | 10/16 |
| `11/accessibility/plain-frame-retained` | 3.35 µs | 3.30 µs | 1.02× | -1.5% | -1.5% | 16/16 |
| `11/accessibility/unsupported-link-activation` | 219 ns | 222 ns | 0.98× | +1.7% | +1.7% | 4/16 |
| `17/constraints/content-and-baseline-guides` | 789 ns | 749 ns | 1.05× | -5.1% | -5.0% | 16/16 |

</details>

<details>
<summary>Multilingual layout (5)</summary>

`TextFrameLayoutBenchmarks/preshapedMultilingualLayout()`

| Workload | Original | Updated | Speedup | Wall change | CPU change | Faster pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `Latin` | 58.9 µs | 58.7 µs | 1.00× | -0.5% | — | 7/16 |
| `Arabic` | 120.9 µs | 119.8 µs | 1.01× | -0.9% | — | 16/16 |
| `Emoji` | 26.5 µs | 26.4 µs | 1.00× | -0.1% | — | 10/16 |
| `Indic` | 39.0 µs | 38.8 µs | 1.00× | -0.5% | — | 12/16 |
| `CJK` | 134.7 µs | 135.0 µs | 1.00× | +0.3% | — | 7/16 |

</details>

<details>
<summary>Display, relayout and cancellation (6)</summary>

`RenderTaskBenchmarks/renderingAndCancellation()`

| Workload | Original | Updated | Speedup | Wall change | CPU change | Faster pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `display/plain/retain` | 106.6 µs | 106.4 µs | 1.00× | -0.2% | -0.2% | 10/16 |
| `display/plain/release` | 107.1 µs | 106.7 µs | 1.00× | -0.3% | -0.3% | 11/16 |
| `display/links/release` | 107.7 µs | 107.3 µs | 1.00× | -0.3% | -0.4% | 14/16 |
| `relayout/mismatched-traits/links` | 30.0 µs | 29.7 µs | 1.01× | -1.0% | -1.0% | 13/16 |
| `async-layout-and-render/links` | 105.9 µs | 106.1 µs | 1.00× | +0.2% | +0.3% | 3/16 |
| `cancelled-layout` | 760.2 µs | 758.4 µs | 1.00× | -0.2% | — | 11/16 |

</details>

<details>
<summary>Resident prerender handoff (1)</summary>

`RenderTaskBenchmarks/matchedPrerenderHandoff()`

| Workload | Original | Updated | Speedup | Wall change | CPU change | Faster pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `handoff/matching-traits/links/release` | 1.13 µs | 1.13 µs | 1.00× | -0.0% | -0.0% | 8/16 |

</details>
