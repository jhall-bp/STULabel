# Initial library performance measurements

Examine the December 2026 comparison before the subsequent regression fixes.

## Overview

13 December 2026 · [Triaged review](doc:TechnicalReview) · [Raw measurements](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Benchmarks/2026-12-13-library-review.json)

**Historical results.** “Final” in this report refers to the end of the initial review. See the [regression follow-up](doc:RegressionFollowUp) for the current implementation and direct comparisons with both earlier versions.

**Keep the layout reuse, bounded accessibility scan and truncation fix.** The public run-font getter improved first use, but increased warm emoji, Indic, CJK and mixed fallback times in all six isolated comparisons. I withdrew it and kept the existing three-entry bounds cache. The original getter's reliance on undocumented offsets remains a platform risk.

The [raw data](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Benchmarks/2026-12-13-library-review.json) covers 136 Release process launches including exploratory runs. The primary comparison below uses 12 matched pairs. Subsequent experiments added 18 more pairs for the common workloads.

| Targeted operation | Original, 12 pairs | Final, 12 pairs | Δ, 12 pairs | Original, 30 pairs | Final, 30 pairs | Δ, 30 pairs | Slower pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Configure and measure a compatible published layout | 35.320 µs | 0.313 µs | −99.1% | 35.528 µs | 0.312 µs | −99.1% | 0/30 |
| Configure and measure at a narrower width | 44.798 µs | 44.865 µs | +0.1% | 44.966 µs | 44.993 µs | +0.1% | 22/30 |
| Rebuild a long accessibility element | 742.369 µs | 31.553 µs | −95.7% | 746.287 µs | 31.549 µs | −95.8% | 0/30 |
| Truncate with alternating inherited fonts | 8.869 µs | 7.789 µs | −12.2% | 9.242 µs | 8.034 µs | −13.1% | 1/30 |
| Mixed fallback layout and image bounds | 22.980 µs | 24.061 µs | +4.7% | 23.058 µs | 24.017 µs | +4.2% | 25/30 |

**Open regression.** Mixed fallback layout and image bounds was slower in 11 of 12 pairs. Across all 30 pairs the median increased 4.2% and 25 pairs were slower. [Three follow-up experiments](doc:LibraryReviewMeasurements#Mixed-font-bounds-investigation) ruled out two cache expansions and found no benefit from relocating the empty-line checks. The cause remains unresolved.

**Correctness has measurable costs.** In the primary 12 pairs, empty-to-nonempty replacement went from 0.074 µs for stale zero-line metrics to 3.382 µs for a correct one-line layout. Refitting a paragraph cost another 4.710 µs. Moving a link and restoring it cost another 118 ns. Reusing the original immutable link array on the return movement brought the revised implementation from 330 ns in the earlier series to 239 ns here. That last comparison spans different build series.

**Residual costs.** The plain two-inset control took 7.5 ns longer (+16.8%) in all 12 pairs. Both versions returned the same width difference, but the revised version also fits the layer at each inset. Invalidating a pending linked image added 19 ns (+4.5%, 11/12 pairs slower). Reporting an unsupported activation correctly cost 6.5 ns more (+4.3%, 10/12). These increases are included in the results. Across all 30 pairs, the plain inset control was slower 30 times, pending link invalidation 29 times and unsupported activation 24 times.

## Test results

| Final library build | Swift cases | Objective-C ARC | Objective-C no-ARC | Passed | Failed | Opt-in benchmarks skipped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Debug | 317 | 92 | 1 | 410 | 0 | 4 |
| Release | 317 | 90 | 1 | 408 | 0 | 4 |

These counts include parameterized cases. Xcode reported 318 passing Release test methods before expanding dynamic parameters. Two Objective-C cases are Debug-only. All four skipped methods ran separately in Release with timing enabled. The correctness runs include snapshots, the Unicode corpus, concurrent typesetting, transformed and fallback font pixel comparisons, truncation, accessibility, layout guides, link touches and prerenderer lifetimes.

Xcode MCP ran the Debug suite. Opening the separate baseline workspace through MCP timed out. The Release builds, comparisons and Release tests used the authorized Xcode CLI fallback. The benchmark runner used the same arm64 iPhone 18 Pro simulator on iOS 27.2 (24B8117), Xcode 27.2 (27B52) on an Apple M4 Pro with macOS 27.2.1. The demo was excluded.

## How to read the measurements

- **Original** uses production source from `9266b234e5580e6a1e5b55fd51f08b9388ee59ce`. **Final** uses the edited source. Both isolated packages used identical test files and the same existing dependency pins for the final comparison. SHA-256 digests and pin revisions are in the raw file.
- **Timing** uses Release, Clang `-Os`, Swift `-O -whole-module-optimization`, coverage disabled, one test method per fresh process and serial execution. The targeted [harness](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewBenchmarks.swift) ran one warm-up and nine timed batches per workload. Order rotated by seven positions each round. Timed work includes autorelease pool cleanup. Core Animation flushes and JSON printing are outside timing.
- **Statistics** use each process's median per-operation time, then the median of the process medians. Wall Δ and main-thread CPU Δ compare those two variant medians. Negative means faster. The range gives the smallest and largest percentage changes within individual paired launches. “Slower pairs” counts pairs where the second column of timings is higher. A dash means CPU time was unavailable.
- **Variability** was substantial on some runs. The first six targeted pairs were followed by six more using unchanged builds. Original ran first in half the pairs. All 12 pairs are included. No slow samples were trimmed. The ranges are descriptive, without a statistical equivalence claim. First-use values cover the first shaped string, then the first frame and image bounds in the process. System font caches can survive a process restart.
- **Scope** is one targeted operation per row, often involving more than one class. The font getter, line-check placement and bounds cache experiments isolate implementation choices. Other rows compare the full revisions for a particular behavior. They do not attribute every nanosecond to a single line of code.

## Targeted results

The first column maps to the [finding numbers](doc:TechnicalReview). These are **nanoseconds per operation**. The final two rows contain one first-use sample per process.

| Workload | Original (ns) | Final (ns) | Wall Δ | CPU Δ | Paired wall Δ range | Slower pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 · Schedule and configure empty text | 465.4 | 457.8 | -1.6% | -1.7% | -5.1% to +29.4% | 6/12 |
| 1 · Measure empty, replace, read layout | 74.2 | 3,381.7 | +4454.8% | +4457.7% | +4291.3% to +6798.8% | 12/12 |
| 1 · Replace nonempty text | 7,424.5 | 7,315.5 | -1.5% | -1.4% | -8.2% to +0.2% | 2/12 |
| 2 · Fit short text, then a paragraph | 34,577.6 | 39,287.3 | +13.6% | +13.5% | +12.4% to +63.4% | 12/12 |
| 2 · Refit plain text at two insets | 44.3 | 51.8 | +16.8% | +16.8% | +13.2% to +28.2% | 12/12 |
| 2 · Move link, read bounds, move back and read again | 121.7 | 239.4 | +96.7% | +96.7% | +86.1% to +103.6% | 12/12 |
| 3 · Configure and override shared color | 330.4 | 333.8 | +1.0% | +1.2% | -33.1% to +4.5% | 8/12 |
| 3 · Change pending link color | 418.4 | 437.4 | +4.5% | +4.8% | -7.3% to +8.4% | 11/12 |
| 4 · Stable truncation token | 3,093.9 | 3,009.9 | -2.7% | -2.7% | -19.8% to +18.5% | 4/12 |
| 4 · Oscillating font inheritance | 8,868.6 | 7,788.5 | -12.2% | -12.2% | -18.2% to -4.1% | 0/12 |
| 5 · Mixed fallback layout and image bounds | 22,979.6 | 24,060.5 | +4.7% | +4.7% | -8.8% to +59.3% | 11/12 |
| 5 · Draw with override, reused frame | 88,344.9 | 88,428.7 | +0.1% | +0.1% | -3.0% to +32.2% | 6/12 |
| 5 · Latin layout | 39,864.0 | 39,976.9 | +0.3% | +0.3% | -5.6% to +12.5% | 6/12 |
| 5 · Arabic layout | 79,551.2 | 79,572.4 | 0.0% | 0.0% | -1.5% to +37.2% | 8/12 |
| 5 · Mixed CJK layout | 88,253.4 | 88,779.5 | +0.6% | +0.5% | -14.0% to +30.6% | 8/12 |
| 5 · Emoji layout | 17,977.4 | 17,921.4 | -0.3% | -0.3% | -8.8% to +53.4% | 5/12 |
| 5 · Indic layout | 25,487.6 | 25,451.1 | -0.1% | -0.2% | -3.9% to +41.0% | 6/12 |
| 6 · Link touch without overlay | 462.8 | 457.0 | -1.3% | -1.3% | -7.9% to +30.1% | 8/12 |
| 6 · Move link with overlay | 3,959.3 | 3,764.4 | -4.9% | -4.9% | -14.1% to +0.7% | 1/12 |
| 8 · Configure and measure matching size | 35,320.2 | 312.8 | -99.1% | -99.1% | -99.3% to -99.1% | 0/12 |
| 8 · Configure and measure narrower size | 44,797.7 | 44,864.7 | +0.1% | 0.0% | -1.7% to +16.6% | 7/12 |
| 9 · Import two release preferences | 355.4 | 336.0 | -5.5% | -5.5% | -14.7% to +10.7% | 3/12 |
| 10 · Rebuild short accessibility element | 3,625.6 | 1,752.0 | -51.7% | -51.7% | -64.0% to -45.0% | 0/12 |
| 10 · Rebuild long accessibility element | 742,368.8 | 31,552.9 | -95.7% | -95.7% | -96.4% to -95.6% | 0/12 |
| 11 · Build element and release plain frame | 2,200.6 | 2,185.4 | -0.7% | -0.7% | -3.1% to +21.9% | 6/12 |
| 11 · Activate unsupported link | 149.3 | 155.8 | +4.3% | +4.3% | -0.8% to +48.2% | 10/12 |
| 12 · Shape 64 UTF-16 units | 36,989.3 | 36,792.2 | -0.5% | -0.3% | -7.0% to +61.2% | 5/12 |
| 12 · Shape 4,095 units | 2,226,841.1 | 2,220,049.4 | -0.3% | -0.4% | -13.5% to +35.7% | 6/12 |
| 12 · Shape 4,096 units | 2,232,822.9 | 2,209,557.3 | -1.0% | -0.8% | -2.5% to +52.6% | 5/12 |
| 12 · Shape 4,097 units | 2,224,947.9 | 2,209,906.2 | -0.7% | -0.6% | -25.0% to +40.7% | 5/12 |
| 17 · Update insets and layout guides | 499.6 | 493.8 | -1.1% | -1.1% | -3.5% to +16.0% | 7/12 |
| 12 · First shape in process | 6,031,437.5 | 5,873,833.5 | -2.6% | — | -37.7% to +186.6% | 7/12 |
| 5 · First layout and bounds in process | 1,943,917.0 | 1,827,062.5 | -6.0% | — | -95.0% to +162.6% | 5/12 |

### What changed in the output

| Finding | What the benchmark actually did |
| --- | --- |
| 1 | The old empty request produced zero display callbacks. The new one produced one. Replacing measured empty text previously returned zero lines. The fix performs layout and returns one. The nonempty control lays out linked then plain text on both revisions. |
| 2 | Replacing a short word produced a fitted width of 27 pt originally and 237 pt after correction. The separate plain-inset test returned a 12 pt width difference on both builds. The original skipped refitting the layer itself. The linked test changed the inset, read bounds, restored the inset and read again. The original link moved 0 pt. The corrected link moved 12 pt. |
| 3 | A consumer's blue override changed the original shared red color. The revised source kept red. The pending color test times configuration, mutation and invalidation, excluding delivery and repainting. The [delivery regression](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift) checks rejection of stale linked images. |
| 4 | Both token fixtures read truncated length and measured width. Those checksums match even when the old code published a different token. [Truncation tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/TextFrameTruncationTests.swift) compare the published token with Core Text and check inherited attributes. |
| 5 | Each new mixed frame computes image bounds. Drawing reuses a single frame, clears the bitmap and samples a nonzero pixel. The full pixel comparisons run separately. The five script workloads reuse the shaped string and check line counts. |
| 6 | The label received synthetic begin, move and cancel events. The touch moved 100 pt with the centered text and zero-duration fades. The runtime class size grew from 712 to 720 bytes. Both standalone labels occupied a 768-byte allocation on this simulator. This excludes subobjects and overlapping fades. |
| 8 | Configure a layer after a worker has published metrics but before main-queue delivery. Measure 240 × 200 and 120 × 500 separately. Both builds returned heights of 115 and 229 pt respectively. Only the first constraint can reuse the result. This measures the configure-and-measure window, excluding worker execution and image delivery. |
| 9 | Configure a single layer with two prelaid, unrendered sources. The second release preference now wins. Actual frame destruction is outside this fixture. |
| 10 | Rebuild the accessibility element on a single-line label using 2 or 512 repetitions of a phrase containing a combining mark and a flag. The separation decision stayed false for short text and true for long text. |
| 11 | A weak reference survived every release check on the baseline and none on the revised build. The original reported every unsupported activation as handled. The revision correctly reported none. |
| 12 | Shape mixed-language inputs of the specified UTF-16 lengths. Returned lengths matched. The policy above 4,096 units is unchanged. This benchmark cannot establish a safe universal cutoff. |
| 17 | Toggle the top inset between 4 and 0 with content and baseline guides installed. The constraint checksum averaged 2 pt on both versions. |

The fixtures are split into [layout](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewLayoutBenchmarks.swift), [rendering](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewRenderBenchmarks.swift) and [UIKit](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewUIBenchmarks.swift) operations. Checksums are recorded for every targeted round. A changed outcome is part of the cost of correcting behavior.

## Font lookup experiment

Within each block I ran the original revision, the initial candidate with public font access and the same candidate retaining the original getter. All six permutations ran once. The following comparison excludes the original revision to isolate just the getter. These are **microseconds per operation**.

| Workload | Existing getter (µs) | Public getter (µs) | Wall Δ | CPU Δ | Paired wall Δ range | Slower pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed fallback layout and image bounds | 24.576 | 31.757 | +29.2% | +29.8% | +17.1% to +41.2% | 6/6 |
| Draw with override, reused frame | 88.443 | 90.287 | +2.1% | +2.2% | -12.3% to +2.4% | 4/6 |
| Latin layout | 39.897 | 41.242 | +3.4% | +3.4% | -26.3% to +6.6% | 4/6 |
| Arabic layout | 79.761 | 88.473 | +10.9% | +11.0% | -28.4% to +14.6% | 5/6 |
| Mixed CJK layout | 89.607 | 107.293 | +19.7% | +19.7% | +0.3% to +28.6% | 6/6 |
| Emoji layout | 18.529 | 23.686 | +27.8% | +27.8% | +16.9% to +31.3% | 6/6 |
| Indic layout | 25.906 | 34.364 | +32.6% | +32.1% | +19.6% to +52.6% | 6/6 |
| First layout and bounds in process | 1,900.854 | 849.854 | -55.3% | — | -76.2% to -54.3% | 0/6 |

The public variant replaced the guarded byte reads and synthetic line probes with `CTRunGetAttributes` followed by `CFDictionaryGetValue(attributes, kCTFontAttributeName)`. It returned null for a missing run or dictionary. [Apple documents](https://developer.apple.com/documentation/coretext/ctrungetattributes%28_%3A%29) that Core Text can create a dictionary when attributes differ from the original. The experiment measures the cost of the changed path. It does not count dictionary allocations. Both implementations produced matching widths, sampled pixels, bounds checksums and line counts.

## Mixed-font bounds investigation

**Keep the existing cache.** The primary series detected a cost even though the original font getter was back in place. I ran three further experiments. Each used six blocks with the original source, the final source and one alternative, once in every possible order. The alternative changed only the implementation under investigation. All bounds checksums matched within each workload.

1. **Empty lines** (`bounds`). Moving the empty-line checks out of the shared [line helpers](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/GlyphSpan.hpp) into the truncation caller took 23.608 µs for mixed layout and bounds, compared with 23.534 µs in the final source and 22.394 µs originally. The 0.3% increase against the final source ranged from −0.8% to +1.8%. I kept the shared checks.
2. **Five entries** (`cachetest`). Replacing the [three-entry lookup](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/Font.mm#L685-L709) with a move-to-front loop and two extra entries improved mixed text by 7.6% against the final source. It slowed the eight-font case by 7.0% against the original in all six comparisons.
3. **Eight entries** (`wide`). The larger version sped up the eight-font case, then slowed the twelve-font case by 8.3% against the original in all six comparisons. Against the final source the twelve-font median rose 4.3% with three of six pairs slower. The prototypes also required 64 and 160 additional bytes respectively per active [local cache](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/Font.hpp#L427-L466). Neither change is in the library.

The [bounds fixtures](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ReviewLayoutBenchmarks.swift) reuse shaped input and construct a fresh frame for each measurement. The eight- and twelve-font inputs cycle through 48 two-letter runs. Times below are medians in **microseconds per operation**. Compare across a single row because the test order and builds differ between experiments. The original and final versions both have three entries.

| Cache tested | Workload | Original | Final | Trial | Final vs original | Trial vs original | Trial vs final |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Five entries | Mixed fallback | 23.528 | 24.421 | 22.566 | +3.8% | −4.1% | −7.6% |
| Five entries | Latin | 3.882 | 3.880 | 3.845 | −0.1% | −0.9% | −0.9% |
| Five entries | Latin and emoji | 10.213 | 9.878 | 10.074 | −3.3% | −1.4% | +2.0% |
| Five entries | Eight fonts | 19.015 | 19.986 | 20.350 | +5.1% | +7.0% | +1.8% |
| Eight entries | Mixed fallback | 25.322 | 24.476 | 23.717 | −3.3% | −6.3% | −3.1% |
| Eight entries | Latin | 3.953 | 3.998 | 3.977 | +1.1% | +0.6% | −0.5% |
| Eight entries | Latin and emoji | 10.463 | 8.688 | 8.662 | −17.0% | −17.2% | −0.3% |
| Eight entries | Eight fonts | 21.238 | 20.135 | 17.963 | −5.2% | −15.4% | −10.8% |
| Eight entries | Twelve fonts | 19.171 | 19.911 | 20.761 | +3.9% | +8.3% | +4.3% |

The last series reversed the direction of the mixed fallback result and included a pair with a 91.0% slowdown. Keeping every original/final pair across `focus`, `repeat`, `bounds`, `cachetest` and `wide` gives 23.058 → 24.017 µs for mixed layout and bounds (+4.2% wall, +4.1% CPU). Drawing the same frame repeatedly changed by −0.1%. This comparison spans multiple builds and workload orders. A device profile separating frame construction from the first bounds query would help locate the extra work.

## Extended checks

These are **microseconds per operation** from the [rendering and handoff fixtures](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/RenderTaskBenchmarks.swift) and [longer multilingual benchmark](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/TextFrameLayoutBenchmarks.swift). Each launch ran independently. Layout excludes shaping and drawing. Cancellation measures the time from resuming the blocked worker until it releases the finder.

| Workload | Original (µs) | Final (µs) | Wall Δ | CPU Δ | Paired wall Δ range | Slower pairs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Arabic | 78.608 | 78.930 | +0.4% | — | -0.4% to +2.5% | 2/4 |
| CJK | 87.518 | 87.951 | +0.5% | — | -1.1% to +4.8% | 3/4 |
| Emoji | 17.384 | 17.662 | +1.6% | — | -0.4% to +6.7% | 2/4 |
| Indic | 24.622 | 25.155 | +2.2% | — | -1.0% to +5.2% | 2/4 |
| Latin | 38.882 | 39.209 | +0.8% | — | -4.6% to +4.4% | 3/4 |
| async-layout-and-render/links | 69.508 | 69.780 | +0.4% | +0.4% | -2.3% to +5.3% | 5/8 |
| cancelled-layout | 485.334 | 484.521 | -0.2% | — | -4.4% to +2.2% | 3/8 |
| display/links/release | 70.086 | 70.369 | +0.4% | +0.4% | -2.0% to +6.4% | 4/8 |
| display/plain/release | 69.665 | 69.775 | +0.2% | +0.2% | -3.4% to +4.1% | 4/8 |
| display/plain/retain | 69.547 | 70.186 | +0.9% | +1.0% | -1.9% to +4.9% | 5/8 |
| handoff/matching-traits/links/release | 0.697 | 0.714 | +2.4% | +2.4% | -18.4% to +6.5% | 3/4 |
| relayout/mismatched-traits/links | 19.487 | 19.390 | -0.5% | -0.5% | -5.1% to +2.4% | 3/8 |

All extended checksums matched. Every cancellation sample called the finder once. The first four pairs had a 2.5% higher median for asynchronous layout and rendering. With the four confirmation pairs included, the difference was +0.4% and changed direction across pairs. All five longer layout comparisons changed direction across launches. Those measurements do not establish a consistent improvement or equivalence.

## Reproducing the comparison

1. Prepare two package directories with the same manifest, dependency pins, [test tree](https://github.com/jhall-bp/STULabel/tree/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests) and linked test resources. Use the original revision's `Source` in one and the edited `Source` in the other. Use a separate build folder per variant. Keep the simulator and build settings identical.
2. Select Release and the [benchmark plan](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/STULabel-Release.xctestplan), or set `STU_LAYOUT_BENCHMARKS=1` in the test process. Build once per variant. Run only one of the following methods in each fresh process.
   - `ReviewBenchmarks/libraryChanges()` for 31 core workloads, four additional bounds controls and first-use observations. The primary series used the 31 core workloads, `cachetest` added three controls and `wide` added the fourth. Omit the newer `05/fallback-layout-only` control to reproduce the initial harness.
   - `TextFrameLayoutBenchmarks/preshapedMultilingualLayout()` for 500 warm-ups and nine samples of 4,000 layouts per script
   - `RenderTaskBenchmarks/renderingAndCancellation()` for 100 warm-ups and nine samples of 500 operations, plus 15 cancellation samples after two warm-ups
   - `RenderTaskBenchmarks/matchedPrerenderHandoff()` for 500,000 warm-ups and nine samples of 100,000 handoffs
3. Alternate which version runs first and avoid simultaneous builds or test processes during timing. Preserve all `STU_*_BENCHMARK` JSON lines. In the raw data, combine `focus` and `repeat` for the targeted table. Use `review` for the isolated getter comparison, with `retained` as the reference. Use `render` and `confirm` together for rendering and cancellation, `handoff` for the resident handoff and `full` for extended layout. The earlier `pilot` and exploratory `layout` samples are included for traceability and excluded from the final tables.

Physical-device latency, peak memory, VoiceOver behavior, animation smoothness, and tile-boundary concurrency remain unverified. The simulator results support the specific decisions above. They cannot guarantee performance for every font, text length or device.
