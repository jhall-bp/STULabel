# Library performance after regression fixes

Review the December 2026 follow-up using the original benchmark sequence and additional controls.

## Overview

13 December 2026 · [Triaged review](doc:TechnicalReview) · [Initial results](doc:LibraryReviewMeasurements) · [Raw measurements](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Benchmarks/2026-12-13-regression-follow-up.json)

**Pending link color and narrower measurements now beat the original in both benchmark sequences.** Mixed-script layout and bounds recovered most of the previous slowdown under the original workload order. The new median is 0.5% above the original, with individual pairs spanning −2.5% to +3.0%. The expanded sequence was faster. Neither comparison proves equivalence.

**The fixes for stale layout and geometry remain.** Replacing a measured empty string, refitting a paragraph and shifting immutable links still cost more than returning an obsolete result. Plain inset changes also remain slower. The public run-font getter, larger caches and an experimental fitted-size shortcut are absent from the current source.

The 82 new Release launches include two targeted comparisons with the expanded harness, a repeat using the original test tree, rendering, cancellation, resident handoff and longer multilingual layout. All numbers below are simulator measurements. The [original review](doc:LibraryReviewMeasurements) contains the earlier 136 launches.

## What stayed and what changed

| Finding | Decision | Reason |
| --- | --- | --- |
| 1. Measured empty text | Keep invalidation and the synchronous empty result. | The original returned zero lines for the replacement. Rendering a one-line replacement requires real layout. |
| 2. Refit and reposition | Keep the geometry correction. Compare the frame's [previous and current origins](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L186-L198) before shifting links. | The old paragraph fit was 27 pt instead of 237 pt. The old link stayed still through a 12 pt move. Published link objects must keep their original geometry. |
| 2. Reuse an already fitted size | Dropped the shortcut tested in the first candidate. | In the plain inset control it took 51.0 ns versus 50.8 ns for the reviewed version. It needed guards for partial fitting, clipping and rounded insets. |
| 3 and 8. Pending link color and narrower measurements | Keep the invalidation and copy-on-write fixes. [Reuse the worker's shaped string](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L130-L139) on a [matching layer](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1211-L1224). | A completed layout already contains shaping with the resolved font and color. Reusing it avoids an attribute scan during configuration. An incompatible width still needs a new frame, but the string only needs shaping once. |
| 5. Mixed-script bounds | Keep the three-entry cache and the original guarded getter. Create [scratch storage](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/Font.mm#L519-L592) only for a glyph miss. Use [Core Text's color glyph trait](https://developer.apple.com/documentation/coretext/ctfontsymbolictraits/traitcolorglyphs) to skip [PostScript name checks](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/Font.hpp#L264-L300) on ordinary fonts. | The name identifies Apple's special emoji scaling. Color fonts still get the exact name check. The dictionary-only getter and larger caches from the initial review remain withdrawn. The existing getter still has a portability risk. |
| 11. Accessibility | [Translate ranges only for partial or truncated frames](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L991-L1024). Keep the correct failure result for an unsupported action. | A complete untruncated frame has identical UTF-16 ranges. Its handler can activate a current link without keeping the frame alive. Truncation and partial frames still use the original mapping. |

## Results against the original sequence

These are the most directly comparable measurements for the reported regressions. The exact original 31-workload harness ran six times per version. Values are **nanoseconds per operation**. Percentages compare the optimized build to each control. The two final rows are first-use measurements.

- **Pending link color** was slower in all six blocks before this follow-up. It now takes 306.9 ns compared with 422.3 ns originally and 432.8 ns after review. The matching and narrower measurements also beat the original in all six blocks. These timings cover configuration and measurement after worker publication, excluding worker execution and image delivery.
- **Mixed fallback layout and bounds** took 23.698 µs originally and 24.595 µs after review (+3.8%, slower in all six blocks). The optimized median was 23.814 µs (−3.2% against reviewed, faster in five blocks). The prior report measured +4.2% over 30 pairs. I kept the new runs separate from that earlier evidence.
- **Empty scheduling** was 25.3 ns slower than the original in this series, with a smaller 7.6 ns increase in the expanded series. The new path delivers one callback, the original zero. **Replacing measured empty text** took another 3.328 µs. **Paragraph refitting** cost another 4.218 µs. **Moving a link and restoring it** cost another 116.5 ns. These three operations correct stale results and remain slower in every block.
- **Plain insets** returned the same width difference but took 4.3 ns longer. The revised code also updates the fitted layer. **Shared color overrides** cost another 4.8 ns while preserving the source color. **Layout guides** took another 12.9 ns. The correction to constraint ordering remains. Unsupported link activation beat the original in this series but showed no clear improvement in the expanded sequence.

| Workload | Original | Reviewed | Optimized | vs original | vs reviewed | CPU vs original | Slower vs original | Slower vs reviewed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 · Schedule and configure empty text | 457.0 | 460.0 | 482.3 | +5.5% | +4.8% | +5.5% | 6/6 | 6/6 |
| 1 · Measure empty, replace, read layout | 74.5 | 3,374.4 | 3,402.2 | +4465.0% | +0.8% | +4463.4% | 6/6 | 5/6 |
| 1 · Replace nonempty text | 7,536.2 | 7,347.9 | 7,414.7 | -1.6% | +0.9% | -1.6% | 2/6 | 4/6 |
| 2 · Fit short text, then a paragraph | 35,514.2 | 39,783.1 | 39,732.3 | +11.9% | -0.1% | +11.9% | 6/6 | 2/6 |
| 2 · Refit plain text at two insets | 46.0 | 49.4 | 50.3 | +9.4% | +1.8% | +8.9% | 6/6 | 4/6 |
| 2 · Move link, read bounds, move back and read again | 125.4 | 239.8 | 241.9 | +92.9% | +0.9% | +92.5% | 6/6 | 3/6 |
| 3 · Configure and override shared color | 338.7 | 334.1 | 343.5 | +1.4% | +2.8% | +1.8% | 4/6 | 4/6 |
| 3 · Change pending link color | 422.3 | 432.8 | 306.9 | -27.3% | -29.1% | -27.5% | 0/6 | 0/6 |
| 4 · Stable truncation token | 3,100.8 | 3,010.9 | 3,036.2 | -2.1% | +0.8% | -2.0% | 1/6 | 4/6 |
| 4 · Oscillating font inheritance | 9,020.7 | 7,851.1 | 7,903.9 | -12.4% | +0.7% | -12.4% | 0/6 | 4/6 |
| 5 · Mixed fallback layout and image bounds | 23,697.9 | 24,595.1 | 23,813.6 | +0.5% | -3.2% | +0.7% | 3/6 | 1/6 |
| 5 · Draw with override, reused frame | 90,641.0 | 89,194.9 | 89,804.6 | -0.9% | +0.7% | -0.8% | 1/6 | 3/6 |
| 5 · Latin layout | 40,385.5 | 40,326.0 | 40,507.8 | +0.3% | +0.5% | 0.0% | 3/6 | 4/6 |
| 5 · Arabic layout | 81,141.8 | 80,510.8 | 80,772.3 | -0.5% | +0.3% | -0.3% | 2/6 | 5/6 |
| 5 · Mixed CJK layout | 90,347.9 | 89,787.6 | 90,033.5 | -0.3% | +0.3% | -0.6% | 3/6 | 2/6 |
| 5 · Emoji layout | 18,453.8 | 18,368.5 | 17,867.2 | -3.2% | -2.7% | -3.0% | 1/6 | 1/6 |
| 5 · Indic layout | 26,238.5 | 25,944.6 | 25,549.8 | -2.6% | -1.5% | -2.7% | 0/6 | 1/6 |
| 6 · Link touch without overlay | 464.6 | 462.1 | 464.7 | 0.0% | +0.6% | 0.0% | 2/6 | 3/6 |
| 6 · Move link with overlay | 4,061.3 | 3,823.6 | 3,845.1 | -5.3% | +0.6% | -5.3% | 0/6 | 4/6 |
| 8 · Configure and measure matching size | 36,575.4 | 312.1 | 185.4 | -99.5% | -40.6% | -99.5% | 0/6 | 0/6 |
| 8 · Configure and measure narrower size | 45,275.3 | 44,855.6 | 16,641.3 | -63.2% | -62.9% | -63.2% | 0/6 | 0/6 |
| 9 · Import two release preferences | 366.0 | 336.9 | 357.2 | -2.4% | +6.0% | -2.1% | 2/6 | 5/6 |
| 10 · Rebuild short accessibility element | 3,737.2 | 1,764.4 | 1,794.1 | -52.0% | +1.7% | -52.1% | 0/6 | 4/6 |
| 10 · Rebuild long accessibility element | 768,202.5 | 31,412.1 | 31,775.4 | -95.9% | +1.2% | -95.9% | 0/6 | 4/6 |
| 11 · Build element and release plain frame | 2,234.2 | 2,206.9 | 2,207.6 | -1.2% | 0.0% | -1.2% | 1/6 | 3/6 |
| 11 · Activate unsupported link | 170.5 | 154.3 | 152.3 | -10.7% | -1.3% | -10.6% | 0/6 | 1/6 |
| 12 · Shape 64 UTF-16 units | 37,938.9 | 37,137.8 | 37,670.9 | -0.7% | +1.4% | -0.7% | 2/6 | 5/6 |
| 12 · Shape 4,095 units | 2,303,101.6 | 2,255,205.8 | 2,265,716.2 | -1.6% | +0.5% | -1.5% | 0/6 | 2/6 |
| 12 · Shape 4,096 units | 2,280,078.1 | 2,251,408.9 | 2,263,778.6 | -0.7% | +0.5% | -0.7% | 2/6 | 3/6 |
| 12 · Shape 4,097 units | 2,306,674.4 | 2,254,807.2 | 2,278,130.2 | -1.2% | +1.0% | -1.2% | 1/6 | 4/6 |
| 17 · Update insets and layout guides | 497.7 | 513.6 | 510.6 | +2.6% | -0.6% | +2.7% | 5/6 | 2/6 |
| 12 · First shape in process | 6,277,958.0 | 6,360,646.0 | 6,167,583.5 | -1.8% | -3.0% | — | 3/6 | 2/6 |
| 5 · First layout and bounds in process | 2,194,646.0 | 2,021,729.0 | 1,906,625.0 | -13.1% | -5.7% | — | 2/6 | 3/6 |

## Expanded controls

In the 36-workload series, the optimized build was faster in all six blocks than both controls for the pending color change, both measurements, mixed layout and bounds, and the eight- and twelve-font cases. Mixed layout **without** bounds took 20.178 µs for the reviewed version and 20.175 µs for the optimized version. With bounds, the medians were 24.492 and 23.331 µs. The combined workload improved by 4.7% relative to the reviewed build. These separate measurements do not directly time the bounds function.

The reviewed source itself was faster than the original in this series for mixed layout and bounds. It had been slower in the initial report. The 12.5% total difference in this table therefore overstates what can be attributed to the new bounds work alone. The eight- and twelve-font controls improved by 10.7% and 11.8% against the reviewed version.

Several small differences went the other way. Unsupported activation was essentially even with the original but 3.9% slower than the reviewed build. Rebuilding the short accessibility element remained 50.3% faster than the original but was 3.9% slower than reviewed. Emoji layout rose 2.7% against the original and 0.2% against reviewed. The longer layout check below provides a separate observation.

| Workload | Original | Reviewed | Optimized | vs original | vs reviewed | CPU vs original | Slower vs original | Slower vs reviewed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 · Schedule and configure empty text | 479.3 | 471.2 | 486.9 | +1.6% | +3.3% | +1.3% | 5/6 | 3/6 |
| 1 · Measure empty, replace, read layout | 76.2 | 3,497.1 | 3,491.1 | +4483.1% | -0.2% | +4474.1% | 6/6 | 3/6 |
| 1 · Replace nonempty text | 7,624.9 | 7,563.2 | 7,614.9 | -0.1% | +0.7% | -0.1% | 4/6 | 4/6 |
| 2 · Fit short text, then a paragraph | 36,137.2 | 41,016.6 | 41,244.8 | +14.1% | +0.6% | +14.4% | 6/6 | 4/6 |
| 2 · Refit plain text at two insets | 46.0 | 51.1 | 50.1 | +9.0% | -2.0% | +9.1% | 6/6 | 0/6 |
| 2 · Move link, read bounds, move back and read again | 126.4 | 242.3 | 240.7 | +90.4% | -0.7% | +90.4% | 6/6 | 4/6 |
| 3 · Configure and override shared color | 333.0 | 346.9 | 348.7 | +4.7% | +0.5% | +4.6% | 6/6 | 4/6 |
| 3 · Change pending link color | 430.2 | 448.2 | 311.4 | -27.6% | -30.5% | -27.7% | 0/6 | 0/6 |
| 4 · Stable truncation token | 3,180.1 | 3,197.6 | 3,192.3 | +0.4% | -0.2% | +0.8% | 4/6 | 3/6 |
| 4 · Oscillating font inheritance | 13,860.5 | 9,284.5 | 9,227.3 | -33.4% | -0.6% | -32.9% | 0/6 | 2/6 |
| 5 · Mixed fallback layout and image bounds | 26,668.1 | 24,491.8 | 23,331.0 | -12.5% | -4.7% | -12.0% | 0/6 | 0/6 |
| 5 · Draw with override, reused frame | 91,987.3 | 92,173.6 | 92,641.0 | +0.7% | +0.5% | +0.5% | 5/6 | 4/6 |
| 5 · Latin layout | 42,107.3 | 41,316.3 | 41,593.5 | -1.2% | +0.7% | -1.1% | 1/6 | 5/6 |
| 5 · Arabic layout | 83,456.4 | 82,810.2 | 82,412.7 | -1.3% | -0.5% | -1.0% | 0/6 | 3/6 |
| 5 · Mixed CJK layout | 95,501.0 | 94,669.2 | 94,666.3 | -0.9% | 0.0% | -0.9% | 2/6 | 4/6 |
| 5 · Emoji layout | 18,353.6 | 18,826.9 | 18,856.6 | +2.7% | +0.2% | +2.8% | 5/6 | 2/6 |
| 5 · Indic layout | 26,976.3 | 25,525.0 | 24,374.2 | -9.6% | -4.5% | -9.7% | 0/6 | 0/6 |
| 6 · Link touch without overlay | 469.0 | 465.3 | 458.3 | -2.3% | -1.5% | -2.1% | 0/6 | 0/6 |
| 6 · Move link with overlay | 4,168.6 | 3,919.2 | 3,835.3 | -8.0% | -2.1% | -7.7% | 0/6 | 1/6 |
| 8 · Configure and measure matching size | 36,991.1 | 322.9 | 190.8 | -99.5% | -40.9% | -99.5% | 0/6 | 0/6 |
| 8 · Configure and measure narrower size | 46,198.5 | 49,232.0 | 18,314.6 | -60.4% | -62.8% | -60.4% | 0/6 | 0/6 |
| 9 · Import two release preferences | 339.6 | 337.1 | 340.4 | +0.2% | +1.0% | +0.1% | 3/6 | 3/6 |
| 10 · Rebuild short accessibility element | 3,749.6 | 1,792.3 | 1,861.9 | -50.3% | +3.9% | -50.6% | 0/6 | 6/6 |
| 10 · Rebuild long accessibility element | 767,772.9 | 32,165.4 | 32,078.8 | -95.8% | -0.3% | -95.8% | 0/6 | 3/6 |
| 11 · Build element and release plain frame | 2,255.2 | 2,222.8 | 2,266.2 | +0.5% | +2.0% | +0.7% | 4/6 | 5/6 |
| 11 · Activate unsupported link | 159.5 | 153.5 | 159.4 | 0.0% | +3.9% | 0.0% | 2/6 | 6/6 |
| 12 · Shape 64 UTF-16 units | 40,141.5 | 36,930.7 | 37,630.3 | -6.3% | +1.9% | -5.7% | 2/6 | 3/6 |
| 12 · Shape 4,095 units | 2,362,598.9 | 2,355,281.2 | 2,361,002.6 | -0.1% | +0.2% | +0.2% | 4/6 | 3/6 |
| 12 · Shape 4,096 units | 2,329,958.3 | 2,344,132.8 | 2,344,653.6 | +0.6% | 0.0% | +0.6% | 3/6 | 4/6 |
| 12 · Shape 4,097 units | 2,380,783.9 | 2,385,416.7 | 2,365,437.5 | -0.6% | -0.8% | -0.7% | 2/6 | 3/6 |
| 17 · Update insets and layout guides | 505.6 | 511.0 | 517.2 | +2.3% | +1.2% | +2.8% | 5/6 | 4/6 |
| 12 · First shape in process | 6,707,771.0 | 6,972,375.0 | 6,760,333.5 | +0.8% | -3.0% | — | 3/6 | 3/6 |
| 5 · First layout and bounds in process | 1,976,291.5 | 2,038,333.5 | 1,926,333.0 | -2.5% | -5.5% | — | 2/6 | 1/6 |
| 5 · Mixed fallback layout without bounds | 22,006.1 | 20,177.6 | 20,175.3 | -8.3% | 0.0% | -8.0% | 0/6 | 3/6 |
| 5 · Bounds, Latin | 3,991.2 | 3,944.5 | 3,936.6 | -1.4% | -0.2% | -1.4% | 2/6 | 2/6 |
| 5 · Bounds, Latin and emoji | 10,796.0 | 8,676.9 | 8,492.8 | -21.3% | -2.1% | -21.2% | 0/6 | 1/6 |
| 5 · Bounds, eight fonts | 21,864.8 | 20,572.1 | 18,374.2 | -16.0% | -10.7% | -16.6% | 0/6 | 0/6 |
| 5 · Bounds, twelve fonts | 19,937.2 | 19,807.2 | 17,462.8 | -12.4% | -11.8% | -12.0% | 0/6 | 0/6 |

## Rendering and handoff

Six pairs each for rendering and resident handoff, two pairs for multilingual layout. Start order alternated. Values are microseconds. The four confirmation pairs used the original test tree. The benchmark methods were identical across both trees. Small differences remain uncertain.

| Workload | Original (µs) | Optimized (µs) | Wall Δ | CPU Δ | Paired wall Δ range | Slower pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Arabic | 82.910 | 83.219 | +0.4% | — | -0.3% to +1.1% | 1/2 |
| CJK | 94.361 | 95.002 | +0.7% | — | 0.0% to +1.4% | 1/2 |
| Emoji | 18.733 | 18.962 | +1.2% | — | +0.7% to +1.7% | 2/2 |
| Indic | 26.950 | 27.145 | +0.7% | — | +0.2% to +1.2% | 2/2 |
| Latin | 41.681 | 40.333 | -3.2% | — | -6.3% to +0.1% | 1/2 |
| async-layout-and-render/links | 70.994 | 71.309 | +0.4% | +0.5% | -5.2% to +3.6% | 4/6 |
| cancelled-layout | 479.687 | 492.084 | +2.6% | — | -1.7% to +3.8% | 5/6 |
| display/links/release | 71.574 | 71.517 | -0.1% | 0.0% | -5.1% to +2.5% | 3/6 |
| display/plain/release | 71.321 | 71.590 | +0.4% | +0.2% | -4.7% to +2.1% | 4/6 |
| display/plain/retain | 71.562 | 71.443 | -0.2% | 0.0% | -3.8% to +1.8% | 3/6 |
| handoff/matching-traits/links/release | 0.711 | 0.724 | +1.8% | +1.9% | -1.8% to +5.4% | 4/6 |
| relayout/mismatched-traits/links | 19.518 | 19.453 | -0.3% | -0.3% | -1.3% to +2.5% | 2/6 |

The asynchronous rendering median increased 0.4%. Cancellation took 12.397 µs longer (+2.6%, five of six pairs slower). Resident handoff took 13 ns longer (+1.8%, four of six pairs slower). Each changed direction across pairs. The [initial comparison](doc:LibraryReviewMeasurements#Extended-checks) had cancellation at −0.2% and handoff at +2.4%. These remain worth checking on hardware. All extended workload checksums matched, including one finder call per cancellation.

## How to interpret and repeat the runs

- **Original** is production source at `9266b234e5580e6a1e5b55fd51f08b9388ee59ce`. **Reviewed** is the exact library in the initial report's “Final” column. **Optimized** is the current library. The raw file records source and test digests, pinned dependencies, launch order, checksums, wall times and CPU samples.
- **Runner** used the arm64 iPhone 18 Pro simulator on iOS 27.2, Xcode 27.2 and Apple M4 Pro. One Release benchmark method ran at a time in a fresh process without coverage. Xcode MCP ran Debug. Opening the baseline workspace timed out in MCP, so the authorized CLI fallback ran the Release comparisons. No demo target ran.
- **Timing** follows the [initial methodology](doc:LibraryReviewMeasurements#How-to-read-the-measurements). Each targeted workload gets a warm-up and nine timed batches. Take the median per process and then the median across processes. The first-use rows have one observation per launch. “Slower” counts within-block comparisons. Lower time is faster. A dash means no CPU sample. The two targeted tables show nanoseconds per operation. Each series uses six blocks, once in each possible order of three builds.
- **Sequence** uses the same test tree for every variant within a series. Run [ReviewBenchmarks](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewBenchmarks.swift) in Release with `STU_LAYOUT_BENCHMARKS=1`. The expanded fixture includes [a layout-only measurement and four additional bounds controls](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewLayoutBenchmarks.swift). To repeat the first sequence, omit the `05/fallback-layout-only` and four `05/bounds-*` fixtures before the harness rotates workload order. The actual repeat used the original 31-workload test tree, verified by SHA-256.
- **Attribution** is by operation. The benchmark compares full revisions. The first candidate included lazy glyph storage, shaping reuse, identity range mapping, the prior-origin check and the fitted-size shortcut. The optimized build removed the shortcut and added the color-font filter. Each phase also ran the original and reviewed source. The recorded start and end thermal states were nominal. No observation was dropped. The timings cannot establish independent costs for every line or prove physical-device performance.

## Correctness

The final simulator suites passed 413 Debug and 411 Release cases with zero failures. Each skipped four opt-in benchmarks that ran separately in Release. [Prerenderer tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift#L131-L177) check worker-produced shaping across two layers before delivery, unclipped inset measurements and size-specific layout reuse. [Accessibility tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/AccessibilityLinkTests.swift#L17-L61) check the lifetime of plain and linked frames, activation after release and an unsupported link. [Glyph bounds tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTestsObjC/Internal/GlyphBoundsCacheTests.mm) compare cached geometry with Core Text for emoji, transformed fonts and cache misses.

The new linked-frame test initially displayed the label outside its autorelease pool and failed in Debug. Its final version includes display in the drained pool so temporary display references expire before checking the weak reference. This is the only difference between the expanded timing test tree and the final correctness test tree. No benchmark method changed. The simulator does not establish VoiceOver behavior, peak memory or latency on an iPhone.
