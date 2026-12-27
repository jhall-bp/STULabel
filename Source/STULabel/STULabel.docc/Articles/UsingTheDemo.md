# Exploring text and scrolling in the demo

Compare label implementations on the same content and try each prefetch policy in a scrolling table.

## Overview

Open `Demo/STULabel.xcodeproj` from the [repository](https://github.com/jhall-bp/STULabel/tree/master/Demo)
in Xcode and run the **Demo** scheme. Use a Release configuration for timings.

### Compare prefetch policies

Open **UITableView scrolling** and its settings. Set **Label view** to
**STULabel**. Choose a **Test case** such as **Social media (Hindi)**,
**Social media (Chinese)** or **Emojicalypse**. Start with one case and keep
**Auto Layout** and **Async display** fixed.

| What to compare | Prefetch layout | Prefetch rendering |
| --- | --- | --- |
| Configure the label on demand | Off | Off |
| Prepare layout and defer drawing | On | Off |
| Prepare layout and draw an image | On | On |

Turning on **Prefetch rendering** enables **Prefetch layout**. Turning off
layout also turns off rendering. **Async display** controls how the label
displays text when a cell needs it. It doesn't start prefetching.

1. Set **Auto scroll** to a fixed speed in points per second. Check that the
   three configurations display the same text, insets and line breaks.
2. Compare layout on and off with rendering off. Then leave layout on and
   compare rendering on and off. Repeat each pair in reverse order.
3. Set **Auto scroll** to zero. Flick up and down with quick changes of direction
   so some prefetched rows never appear. Look for missing or late text, stalls
   and unnecessary work. See <doc:TuningPrefetching> for measurements to collect.
4. Repeat with a different script or row sizing mode. To isolate asynchronous
   display, vary just that switch in a separate comparison.

With **Prefetch layout** on and **Prefetch rendering** off, the demo waits on
the main thread if a cell needs a layout that's still in progress. This can
happen in `tableView(_:cellForRowAt:)` even with **Auto Layout** on. With
manual sizing, `tableView(_:heightForRowAt:)` can also wait for the layout.
For ways to handle an unfinished request in your app, see <doc:ChoosingWhatToPrefetch>.

The switches change scheduling and work performed. Comparing two ownership
implementations requires separate builds with identical settings and inputs.

### Inspect layout and interaction

- **UDHR Viewer** displays the Universal Declaration of Human Rights in
  languages spanning 39 scripts. Adjust fonts, spacing, decorations, links and
  truncation and compare with `UITextView`.
- **Tap to read more** shows linked truncation tokens in text with different
  writing directions. See <doc:TruncatingText>.
- **Text selection** lets you try native selection and copying.
  See <doc:InteractingWithLinks>.

### Measure a single operation

Use **Label performance** for layout and rendering comparisons across
`STULabel`, `UILabel` and `UITextView`. Use **TextFrame performance** to
compare ``STUTextFrame``, `NSStringDrawing` and Text Kit. These measurements
isolate smaller units of work than a scrolling table. For repeatable library
comparisons, see <doc:TestingAndBenchmarking>.
