# Technical review of the text pipeline

Read the findings, decisions and unresolved questions from the December 2026 library review.

## Overview

12 December 2026 · verified 13 December 2026 · `uitextinput` · reviewed from `9266b234e5580e6a1e5b55fd51f08b9388ee59ce`

**Keep the custom Core Text engine. Give each stage clear ownership of its results.** The largest avoidable costs I found were in the transitions between shaping, measuring, rendering and interacting with text. A label could measure text a worker had already laid out, reuse a size fitted to different text, or hold a whole frame for a link that didn't exist.

Scope covers the STULabel library, its Swift overlay, library tests and benchmark fixtures. The demo is excluded. Public API signatures are unchanged. Source links refer to the archived review checkout. The observations describe the starting revision unless stated otherwise.

## Decisions in priority order

| Priority | Decision | State |
| --- | --- | --- |
| P1 | Fix stale layouts, unfinished empty requests, shared drawing state, mismatched truncation tokens and stale link touches. | Implemented and tested on the simulator |
| P1 | Find a replacement for the private run offsets that meets the warm layout budget. | Tested and withdrew the public getter due to repeatable regressions |
| P1 | Reconcile the thread-safety promise with Apple's layout-object guidance. | Open, no crash established |
| P2 | Reuse published measurements, preserve layer settings, bound accessibility work and release unused frames. | Implemented and tested on the simulator |
| P2 | Measure long-input policy, cancellation granularity, glyph-range work, caret consistency and drag handoff. | Investigation needed |
| P3 | Align the constraint update sequence with UIKit. | Implemented and tested on the simulator |

P1 covers wrong output, a broken lifecycle or a platform contract that needs resolution before release. P2 covers repeated work and narrower behavior gaps. P3 covers maintenance changes with no observed user-visible failure.

**Verification.** The [regression follow-up](doc:RegressionFollowUp) and [additional raw samples](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Benchmarks/2026-12-13-regression-follow-up.json) cover the current source. The initial [Release measurements and test results](doc:LibraryReviewMeasurements) map workloads to the finding numbers below. They include [raw samples from 136 launches](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Benchmarks/2026-12-13-library-review.json), costs of correcting stale results and comparisons isolating the getter, line checks and cache. All timings are from the iOS simulator. They cannot establish hardware latency or thread safety.

## Research and design

I reviewed the following implementations for their handling of specific Core Text problems. The links pin the versions inspected. No third-party code or dependencies were introduced.

| Source | What prompted the review |
| --- | --- |
| YYText [display task](https://github.com/ibireme/YYText/blob/7bd2aa41414736f6451241725778509fe75860b5/YYText/YYLabel.m#L1059-L1140), [row search](https://github.com/ibireme/YYText/blob/7bd2aa41414736f6451241725778509fe75860b5/YYText/Component/YYTextLayout.m#L976-L1000) and [touch cleanup](https://github.com/ibireme/YYText/blob/7bd2aa41414736f6451241725778509fe75860b5/YYText/YYLabel.m#L229-L240) | The view captures display inputs, checks cancellation between stages and ends touch tracking separately from the visual highlight. It locates candidate rows before doing detailed work. |
| DTCoreText [layouter](https://github.com/Cocoanetics/DTCoreText/blob/81a4397356e44e5c26e7dd0d0b393b5efb0ea51c/Sources/DTCoreText/CoreTextLayouter.swift#L43-L105), [visible lines](https://github.com/Cocoanetics/DTCoreText/blob/81a4397356e44e5c26e7dd0d0b393b5efb0ea51c/Sources/DTCoreText/CoreTextLayoutFrame.swift#L834-L862) and [glyph metrics](https://github.com/Cocoanetics/DTCoreText/blob/81a4397356e44e5c26e7dd0d0b393b5efb0ea51c/Sources/DTCoreText/CoreTextGlyphRun.swift#L303-L355) | Text changes discard derived layout. Frame reuse considers geometry and range. Visibility and lazy metrics limit how much work a query needs. STULabel already has a stronger vertical index for its layout model. |
| TTTAttributedLabel [invalidation](https://github.com/TTTAttributedLabel/TTTAttributedLabel/blob/e73ed542ee311873ba501aba087f4126d4cd864d/TTTAttributedLabel/TTTAttributedLabel.m#L391-L418), [truncation](https://github.com/TTTAttributedLabel/TTTAttributedLabel/blob/e73ed542ee311873ba501aba087f4126d4cd864d/TTTAttributedLabel/TTTAttributedLabel.m#L782-L835) and [accessibility](https://github.com/TTTAttributedLabel/TTTAttributedLabel/blob/e73ed542ee311873ba501aba087f4126d4cd864d/TTTAttributedLabel/TTTAttributedLabel.m#L1277-L1322) | Derived text and framesetters are invalidated together. The measured token participates in truncation, and accessibility elements have a separate lifetime. These are useful localized examples from an older UIKit implementation. |
| Apple [Core Text](https://developer.apple.com/documentation/coretext/), [typesetters](https://developer.apple.com/documentation/coretext/cttypesetter), [lines](https://developer.apple.com/documentation/coretext/ctline) and [runs](https://developer.apple.com/documentation/coretext/ctrun) | Use documented glyph and font access, understand what the typesetter already computes, and distinguish the concurrency guarantees for fonts from those for layout objects. Apple's contracts take precedence over peer implementations. |

### What belongs where

| Owner | Inputs and reusable result | When to discard the result |
| --- | --- | --- |
| Shaping | Attributed source, resolved defaults and writing direction produce a shaped string. | Source or a default actually used in shaping changes. |
| Frame layout | A shaped string, constraints, scale and layout options produce metrics, lines and ranges. | The existing frame fails the size validity check or layout inputs change. For an origin-only move, translate the geometry. |
| Rendering | Frozen drawing options, traits, geometry and frame produce an image or tiles. | A paint change makes an image stale. Compatible metrics can still serve measurement. |
| UIKit | A displayed document supplies link identity, caret geometry, accessible elements and interactions. | A new document replaces the old one. A touch ending clears its own state immediately, independently of a fade. |

Keep the [custom line representation](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STUTextFrameLine.h#L155-L175). It can show two pieces of the original line around an attributed token and preserves the source mapping needed by selection, attachments and links. Apple's [standard truncation API](https://developer.apple.com/documentation/coretext/ctlinecreatetruncatedline%28_%3A_%3A_%3A_%3A%29) has different behavior for oversized tokens. Replacing this representation would require explicit parity tests for those semantics.

Keep [direct run buffers with copy fallbacks](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/GlyphSpan.mm#L11-L73). Apple permits missing [position pointers](https://developer.apple.com/documentation/coretext/ctrungetpositionsptr%28_%3A%29) and [index pointers](https://developer.apple.com/documentation/coretext/ctrungetstringindicesptr%28_%3A%29) even for nonempty runs. A zero-length [glyph copy](https://developer.apple.com/documentation/coretext/ctrungetglyphs%28_%3A_%3A_%3A%29) means the remaining run. Retain the empty-span guards, transformed-position handling and existing temporary allocator. Also keep [clip-based line selection](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrame-Drawing.mm#L55-L81) and [indexed touch lookup](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel%2BUITextInput.mm#L485-L516).

## P1 findings

### 1. Empty input could leave stale layout or a permanent waiter

**Trigger.** DTCoreText clears both source-derived caches on a text change. YYText separates producing content from finishing the display task. This suggested checking what happens when no shaping or drawing is necessary.

**Evidence.** [Empty layout](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.mm#L62-L79) publishes metrics without a shaped string. The previous invalidation guard skipped those metrics when new text arrived. Reading `shapedText` on a fresh renderer could also send nil into the [non-null shaping precondition](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STUShapedString.mm#L132). Empty scheduled renders froze without marking completion, so a matching async layer could [register for delivery](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1254-L1269) with no worker to deliver it.

**Changed.** [Invalidate layout independently of shaping](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L68-L86), use the canonical empty shaped string and [finish empty requests synchronously](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L384-L425). Frame availability follows layout availability and the release preference. The extra frame-state flag is gone.

**Verify.** [SharedPrerendererLifecycleTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift) checks empty reads, empty-to-nonempty replacement, `tryGet`, zero scheduled jobs, one display notification and release of the last renderer reference.

### 2. Fitted dimensions and link locations leaked across layouts

**Trigger.** DTCoreText includes frame geometry in its reuse decision. YYText converts points relative to the displayed layout.

**Evidence.** [Fitting](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelParameters.hpp) reduces the render size in place. Measuring a short string and assigning a longer one reused the smaller size as its maximum. On a compatible inset change the existing frame could move while its link rectangles stayed behind.

**Changed.** [Restore requested constraints on invalidation](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.mm#L49-L60). [Fit and place](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelRenderTask.hpp#L183-L189) both fresh and reused frames with the same code. [Shift existing links](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L179-L200) only when their origin changes. Moving back [reuses the immutable original array](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STUTextLink.mm#L476-L495) and its search table.

**Verify.** Compare replacement text against a fresh renderer. For a compatible move require identical frame identity, translated links and a fitted layer size. See [the two sizing tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift#L65-L104) and [the oversized-insets check](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift#L148-L157). I dropped a shortcut for reading the fitted size after it failed to improve the plain inset control.

### 3. A consumer could mutate a shared render, or display an obsolete link color

**Trigger.** YYText snapshots mutable display inputs. STULabel already has [copy-on-write drawing options](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelParameters.hpp) and a [frozen-options assertion](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelRendering.mm#L235-L247).

**Evidence.** Copying parameters shared the options pointer without freezing it. One layer's override could change another consumer's configuration. An override plus a custom drawing block also reached the assertion. A link color change before delivery checked only local layout flags, so it could accept an image drawn with the old color.

**Changed.** [Freeze before rendering](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L68-L72) and [before sharing](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelParameters.hpp#L50-L67), including unrendered synchronous handoffs. [Check published link flags](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1072-L1086) when local metrics are unavailable. Invalidate pending paint when links are present or still unknown. Preserve known plain-text images and reusable layout. Reuse the published shaped string during configuration (finding 8) so this extra invalidation check does not require repeating default attribute processing.

**Verify.** Use two consumers with different colors, a drawing block and a pending main-queue handoff for linked and plain strings. [Regression cases](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift#L106-L197) cover the published-layout window. Also exercise a worker paused before layout publication.

### 4. Published truncation text could disagree with the glyphs

**Trigger.** TTTAttributedLabel builds a token line before truncating. Apple describes a [CTLine](https://developer.apple.com/documentation/coretext/ctline) as the shaped result. STULabel promises [attribute inheritance from the excised range](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STUTextFrameOptions.h#L153-L159).

**Evidence.** A stable second candidate could replace the measured immutable token with a mutable string. Oscillating inherited fonts could publish candidate four with line three's width. A start or middle omission could include the visible suffix when intersecting attributes. Blank leading paragraphs could pass a null line to Core Text and invent a right-hand run for RTL.

**Changed.** [Keep the last measured token and line together](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrameLayouter-LineTruncation.mm#L264-L397). Stop at three measurements, skip the unused candidate, reuse the original width and [clip the attribute scan](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrameLayouter-LineTruncation.mm#L52-L79). [Nullable line helpers](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/GlyphSpan.hpp#L26-L37) now handle an absent line in production. An empty line has no original runs on either side.

**Verify.** [TruncationTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/TextFrameTruncationTests.swift#L90-L138) covers a blank first paragraph in both directions, a differently colored suffix, token immutability and direct width comparison with Core Text under alternating fonts.

### 5. Private run offsets depend on OS internals — replacement withdrawn

**Trigger.** Apple documents [run attributes](https://developer.apple.com/documentation/coretext/ctrungetattributes%28_%3A%29) and [the font key](https://developer.apple.com/documentation/coretext/kctfontattributename). The layout engine can supply a different font after substitution. DTCoreText also consults [run attributes for glyph paths](https://github.com/Cocoanetics/DTCoreText/blob/81a4397356e44e5c26e7dd0d0b393b5efb0ea51c/Sources/DTCoreText/CoreTextGlyphRun.swift#L270-L295).

**Evidence.** The [existing getter](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/GlyphSpan.mm#L161-L307) inspects offsets `0x28`, `0x48` and `0x80` in an opaque run. A one-time check constructs up to five synthetic lines, including an attachment. Those samples cannot guarantee the representation of every subsequent run.

**Decision.** I tried using only `CTRunGetAttributes` and `CFDictionaryGetValue` with `kCTFontAttributeName`. That cut median first layout and bounds time from 1.90 ms to 0.85 ms. In the [isolated comparison](doc:LibraryReviewMeasurements#Font-lookup-experiment), warm emoji layout rose 27.8%, Indic layout 32.6% and mixed fallback layout with bounds 29.2%. All six pairs were slower on those paths. I withdrew the getter change and kept the new pixel parity tests.

**Initial regression.** With the original getter restored, mixed fallback layout and image bounds took 4.2% longer across 30 pairs, with 25 slower. The [bounds investigation](doc:LibraryReviewMeasurements#Mixed-font-bounds-investigation) found no improvement from moving the empty-line checks. Five- and eight-entry caches helped mixed text but penalized inputs exceeding their capacity.

**Follow-up.** I kept three entries and reduced work on both cache hits and misses. The [glyph scan](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/Font.mm#L519-L592) now requests temporary storage only if a glyph needs measuring. Apple's [color glyph trait](https://developer.apple.com/documentation/coretext/ctfontsymbolictraits/traitcolorglyphs) lets the [font face lookup](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/Font.hpp#L264-L300) skip copying a PostScript name for ordinary fonts. Color fonts still use the exact name test for Apple's emoji scaling. The [expanded controls](doc:RegressionFollowUp#Expanded-controls) include frame creation without a bounds query and eight- and twelve-font inputs.

**Result.** Repeating the [original sequence](doc:RegressionFollowUp#Results-against-the-original-sequence) reduced the median gap from +3.8% to +0.5%. Three of six pairs were slower than the original. The expanded sequence was 12.5% faster than the original and 4.7% faster than the reviewed version. The two sequences disagree on the size of the effect. Profile this path on a device before claiming parity.

**Next.** The portability issue remains open. Apple's API can synthesize a dictionary for a substituted run. Profile dictionary creation separately from repeated reads before attempting another replacement. Using the source font can produce the wrong glyphs. Keep [pixel comparisons against Core Text](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/TextRenderingParityTests.swift) for CJK, emoji and Arabic on the plain, override and highlight paths. Check both first use and warm throughput for every new OS.

### 6. Touch identity depended on the highlight layer

**Trigger.** YYText ends tracking even when hiding an optional highlight. UIKit requires [touch cancellation cleanup](https://developer.apple.com/documentation/uikit/uiresponder/touchescancelled%28_%3Awith%3A%29). [CALayer.position](https://developer.apple.com/documentation/quartzcore/calayer/position) uses superlayer coordinates.

**Evidence.** When the overlay style was nil, cleanup returned with a bare active link or an outside-touch flag. A later tap or drag could inherit that state. An origin change moved the path in the inverse direction, and redisplay did not reset its coordinate origin.

**Changed.** [Separate typed link and layer references](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L1286-L1373). End logical state immediately. A fading layer removes only itself. [Move the path forward and transform the touch back](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L2020-L2070). A redisplay rebases both. This costs one additional nullable pointer per label and permits the retiring overlay to finish fading independently.

**Verify.** [LinkOverlayTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/LinkOverlayTests.swift) checks cancellation, slide-out, repeat tap, style changes and a 100-point move. Check rapid touches with nonzero fade durations and delegate-selected styles on a device.

### 7. The concurrency promise needs an ownership audit — open

**Trigger.** Apple's [Core Text overview](https://developer.apple.com/documentation/coretext/) distinguishes reusable font objects from layout objects that should stay within a single operation, queue or thread.

**Evidence.** The [public introduction](https://github.com/jhall-bp/STULabel/blob/9266b234e5580e6a1e5b55fd51f08b9388ee59ce/README.md#L9) promises thread-safe layout and rendering. [ShapedString](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/ShapedString.hpp#L99) retains a typesetter. [Tile installation](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1572-L1602) captures one frame, and [parallel tile drawing](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/STULabelTiledLayer.mm#L331-L341) can touch the same boundary line from two clips. This is a contract question. No runtime failure was reproduced.

**Next.** Distinguish immutable scalar metrics from calls that enter shared typesetters, lines or runs. Trace concurrent frame creation from one shaped string and adjacent tiles with a glyph crossing the boundary. Compare queue-confined layout with precomputed drawing data for those paths. Verify pixel parity, throughput, cancellation and peak memory before selecting a policy. No global lock, per-tile reshaping or new concurrency guarantee was introduced.

## P2 findings

### 8. Auto Layout could repeat a worker's completed layout

**Trigger.** TTTAttributedLabel defers rebuilding until a measurement needs it. The [DTCoreText layouter](https://github.com/Cocoanetics/DTCoreText/blob/81a4397356e44e5c26e7dd0d0b393b5efb0ea51c/Sources/DTCoreText/CoreTextLayouter.swift#L43-L68) checks matching inputs before constructing another frame.

**Evidence.** Between [worker publication](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelRenderTask.mm#L116-L141) and delivery, `sizeThatFits` only checked the two local caches. A miss could shape and lay out the same string again on the main thread. A direct frame request already knew how to use the published result.

**Changed.** [Select compatible metrics before allocating](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L790-L853). Check current, measuring and then published metrics with the same size validity predicate. [One acquire load](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelRenderTask.hpp#L106-L120) observes publication. Measurement borrows scalar metrics without waiting for drawing or copying the task's frame into the layer.

**Follow-up.** The worker had already shaped the string, but configuration only checked whether the caller had requested it before rendering. A layer with matching traits now [reuses published shaping](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelPrerenderer.hpp#L130-L139) during [configuration](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1211-L1224). This saves the default-attribute scan and lets a narrower measurement lay out the same shaped string at another width. The public frozen getter, release policy and fallback for mismatched traits are unchanged.

**Result.** In the repeat of the original sequence, compatible configuration and measurement fell from 36.575 to 0.185 µs. Narrower measurement fell from 45.275 to 16.641 µs. Changing a pending link color fell from 422.3 to 306.9 ns. All three beat the original in every pair of both follow-up sequences.

**Verify.** [The handoff tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SharedPrerendererLifecycleTests.swift#L131-L177) use inline worker completion and deferred delivery. They check that two layers share a shaped string, compare frame identity and request a narrower width. Profile frame creation during repeated matching measurements. The expected additional frame count is zero after publication.

### 9. Reusing a layer confused imported preferences with local overrides

**Trigger.** YYText's display snapshot separates view state from a task's inputs. STULabel's [existing preference test](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/SwiftWrapperTests.swift#L28-L68) checked only the first handoff.

**Evidence.** Copying the parameter base replaced the bits that identify explicit layer choices. A second handoff could overwrite a local release preference or keep an earlier renderer's choice as though the layer set it. Insets lost their directional or physical interpretation.

**Changed.** [Import rendering parameters in one place](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/LabelParameters.hpp#L42-L67) while preserving local choices and the layer's sublayer requirement. [Import inset semantics with the values](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1233-L1240).

**Verify.** The expanded wrapper tests configure a layer repeatedly, then flip direction after switching between directional and physical insets. Check the same preference precedence with an extended-gamut renderer.

### 10. Accessibility counted the whole string for a threshold decision

**Trigger.** DTCoreText stops its visible-line scan once later lines cannot intersect. Apply the same stopping rule to a yes-or-no text query.

**Evidence.** To decide whether to separate paragraphs, the old getter counted every grapheme, by default in the original text even when the label was truncated.

**Changed.** [Use UTF-16 length only as an upper bound](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L970-L985). If it cannot rule out separation, [stop counting at the first cluster above the threshold](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/NSStringRef.mm#L117-L125). At the default threshold this counts at most 281 graphemes. The cost of an individual complex grapheme and building accessibility elements still varies.

**Verify.** [AccessibilityLinkTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/AccessibilityLinkTests.swift) checks a flag, a combining mark, equality at the threshold, one extra cluster and switching between original and truncated text. Compare first accessibility queries on short and long labels.

### 11. Accessibility could retain a released frame and report an unhandled activation

**Trigger.** TTTAttributedLabel caches accessibility elements separately. Apple explains [object capture by blocks](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/Blocks/Articles/bxVariables.html) and requires [activation to report success](https://developer.apple.com/documentation/objectivec/nsobject-swift.class/accessibilityactivate%28%29).

**Evidence.** Even plain text retained an activation block that captured the frame. Accessing accessibility after release could also recreate and cache that frame. An unsupported link value with no delegate reached an unconditional success return.

**Changed.** [Keep the handler only when a subelement uses a link](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STUTextFrameAccessibilityElement.mm#L549-L562), including links represented only in original text. [Borrow a frame under the existing release policy](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L990-L1003). [Return false for an unhandled action](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L1518-L1534). For URLs the synchronous result means an open request was issued. A [whole, untruncated frame](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L991-L1019) has identical original and displayed UTF-16 ranges. Activation uses the supplied range directly. Only partial or truncated frames need to stay alive for translation.

**Verify.** [Weak-reference and activation tests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/AccessibilityLinkTests.swift) cover plain text, an unsupported value and successful delegate activation after releasing a linked frame. Exercise creation both before and after release, with VoiceOver, a rotor and an original link hidden by truncation.

### 12. Long strings opt out of Core Text's effort limit — policy open

**Trigger.** Apple documents [unbounded layout](https://developer.apple.com/documentation/coretext/kcttypesetteroptionallowunboundedlayout) as an opt-in for text that could require unusually expensive processing. It does not specify a universal 4,096-unit cutoff.

**Evidence and change.** [Typesetter construction](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/ShapedString.mm#L444-L462) previously initialized the options dictionary even on the short path. The short path now returns first. The long path still opts in above 4,096 UTF-16 units to preserve the library's historical behavior. The old comment claiming a lack of documentation has been corrected.

**Next.** On supported OS versions compare default and unbounded behavior at 4,095, 4,096 and 4,097 units and with long multilingual paragraphs. Check coverage of the last character, line breaks, processing time and cancellation. Require evidence before changing the cutoff or splitting contextual shaping.

### 13. Cancellation can force per-run drawing — open

**Trigger.** [YYText checks between drawing stages](https://github.com/ibireme/YYText/blob/7bd2aa41414736f6451241725778509fe75860b5/YYText/Component/YYTextLayout.m#L3339-L3379). Apple provides [whole-line drawing](https://developer.apple.com/documentation/coretext/ctlinedraw%28_%3A_%3A%29).

**Evidence.** [The drawing mask](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrameLine-Drawing.mm#L104-L139) requests individual runs whenever cancellation is enabled. Even otherwise plain async lines lose the whole-line path. This also provides finer cancellation points, so the net cost is unknown.

**Next.** Compare the existing path with checks around a whole eligible line. Keep per-run drawing for overrides, partial runs, decorations and attachments. Measure normal throughput and the tail of cancellation latency on an unusually long line. Require pixel parity and acceptable cancellation latency before adopting it.

### 14. Partial styled runs can sort glyphs outside the visible span — open

**Trigger.** DTCoreText's visible-line restriction and STULabel's own [span-based caret builder](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextInputCarets.hpp#L102-L146) suggest asking how much of a truncated line really needs mapping.

**Evidence.** [Styled iteration](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrameLine-GlyphSpanIteration.mm#L438-L456) builds ranges for the full run. For nonmonotonic runs [GlyphStringRanges](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/GlyphStringRanges.hpp#L20-L44) copies and sorts all indices, then the caller visits only a subrange. Hidden glyphs may still define a boundary.

**Next.** Compare full and span-local mapping on start, middle and end truncation with Indic and mixed-direction text. Capture allocated bytes, indices sorted, highlight pixels and selection endpoints. Keep full-run information where the next logical boundary falls outside the visible span.

### 15. Three paths decide how a ligature is split — open

**Trigger.** YYText uses indexed selection geometry. Apple's [run indices](https://developer.apple.com/documentation/coretext/ctrungetstringindicesptr%28_%3A%29) describe glyph origins in the source. They do not imply a one-to-one character mapping.

**Evidence.** [Cold point lookup](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrame-PointToIndex.mm#L135-L180), [cached carets](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextInputCarets.hpp#L130-L157) and [styled drawing](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/Internal/TextFrameLine-GlyphSpanIteration.mm#L445-L490) each implement a bounded split. Point lookup expands overlapping clusters where the others check containment. Cold lookup also queries individual glyph widths. A visible mismatch has not been demonstrated.

**Next.** Compare cold and warmed results for the same point, including RTL ligatures, combining marks across runs, negative advances and more than 16 clusters per glyph. Factor out only the shared split and containment decision. Preserve the inexpensive single-hit path. Use [UITextInputTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/UITextInputTests.swift) and [ShapedStringTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/ShapedStringTests.swift#L125-L150) as starting fixtures.

### 16. A prerendered image can bypass a drag mask — open

**Trigger.** YYText's display task reconciles view-owned attachment layers during handoff. STULabel also has layer state that outlives an individual image.

**Evidence.** [Dragging](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm) requires a content sublayer for its ghost mask. Preserving that preference in finding 9 does not convert an already rendered image. [Image installation](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabelLayer.mm#L1412-L1461) still selects the supplied render mode. The visual effect during reconfiguration has not been reproduced.

**Next.** Reconfigure a dragged linked label using matching traits, with transparent and baked backgrounds. Verify the mask follows the displayed link. If confirmed, route a compatible transparent image to the content sublayer and redraw an incompatible baked background using the existing local rendering path.

## P3 finding

### 17. Constraint updates called the superclass too early

Apple's [UIView.updateConstraints](https://developer.apple.com/documentation/uikit/uiview/updateconstraints%28%29) calls for superclass work last. [STULabel](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Source/STULabel/STULabel.mm#L797-L801) now updates its existing layout guides first. No new constraints or invalidations were introduced. [AutoLayoutTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/AutoLayoutTests.swift) and [IntrinsicContentSizeTests](https://github.com/jhall-bp/STULabel/blob/b8d4a1c06c0f8225cd77cc1bd62ca6e8ee1995bd/Tests/STULabelTests/IntrinsicContentSizeTests.swift) passed in both configurations.

## Verification status

1. **Correctness passed on the simulator.** The final library passed 413 Debug cases and 411 Release cases, including snapshots, Swift regressions, Objective-C++ glyph bounds and Unicode tests. Each configuration skipped four opt-in benchmarks, all run separately in Release. The original source reproduced stale outputs in the targeted comparison.
2. **Timing changed the design.** The [benchmark report](doc:LibraryReviewMeasurements) includes repeated layout, rendering, cancellation, handoff and first-use measurements. The warm fallback penalty ruled out the proposed dictionary-only getter. The narrower-size control and the [extended checks](doc:LibraryReviewMeasurements#Extended-checks) put the compatible measurement result in context.
3. **Further profiling.** Worker publication tests exercise compatible and incompatible requests before delivery. They do not measure the shipping frequency of that window, the number of temporary allocations, peak retained frames or total scrolling latency.
4. **Hardware coverage remains open.** Check VoiceOver, drag masks, cancellation, Dynamic Type, RTL and link movement with nonzero fades on a physical device. The existing typesetter test passed. It does not exercise two tiles sharing a boundary line.
