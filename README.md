
[![CI](https://github.com/jhall-bp/STULabel/actions/workflows/ci.yml/badge.svg)](https://github.com/jhall-bp/STULabel/actions/workflows/ci.yml)
[![Swift 6.3](https://img.shields.io/badge/Swift-6.3-orange.svg?style=flat)](https://swift.org)
![Platform](https://img.shields.io/badge/platform-iOS%2026%2B-blue.svg?style=flat)
[![License](https://img.shields.io/badge/license-2--clause%20BSD-blue.svg?style=flat)](LICENSE.txt)
[![Twitter](https://img.shields.io/badge/twitter-@s_tolksdorf-blue.svg)](http://twitter.com/s_tolksdorf)


STULabel is an open source iOS library for Swift that provides a label view (`STULabel`), a label layer (`STULabelLayer`) and an API for [background layout and rendering](#async-rendering) (`STUShapedString`, `STUTextFrame`). The library is implemented in Objective-C++ on top of the lower-level parts of the Core Text API. `STULabelSwift` is the preferred Swift overlay and re-exports the core `STULabel` module.

##### Table of Contents
- [Features](#stulabel-features)
- [Status](#status)
- [License](#license)
- [Integration](#integration)
- [Running the tests](#running-the-tests)
- [Support](#support)
- [Some features in detail](#some-features-in-detail)
- [Limitations and differences compared to UILabel and UITextView](#limitations-and-differences-compared-to-uilabel-and-uitextview)

## STULabel features

- Reusable shaped strings and text frames
- Optional asynchronous layout and rendering
- Support for prerendering (useful e.g. in a collection view prefetch handler)
- Automatic switching to efficient tiled rendering for very large labels
- Text highlighting with color or decorations that doesn't require a text relayout
- Automatic text scaling to fit the available space
- Interactive hyperlinks with full  `UIDragInteraction` support
- Very flexible text truncation, including support for truncation tokens with embedded links and for multiple vertically stacked truncation scopes
- Auto Layout support
- Dynamic Type support
- UIAccessibility support
- Comprehensive support for right-to-left text
- Configurable vertical alignment and content insets
- Fine control over text layout, including support for fixed baseline distances and first baseline offsets
- Customizable automatic hyphenation
- Text attachments (inline images)
- Underlines with accurate descender gaps
- Flexible background decorations, e.g. with rounded corners
- Rich text layout information that is easy to query

The source code contains a demo app that you can build with the included Xcode project. The demo app contains:
- A viewer for the Universal Declaration of Human Rights that lets you view the document in languages with 39 different scripts (writing systems). You can experiment with fonts, spacings, text decorations, links, truncations, etc. and compare the text rendered by `STULabel`  with the text rendered by `UITextView`. 
- A `UITableView` scrolling stress test that lets you compare the performance of `STULabel`, `UILabel` and  `UITextView` and observe the effect of enabling or disabling Auto Layout, async rendering or prefetch layout/rendering.
- A micro benchmark that lets you measure and compare the layout and render performance of `STULabel`, `UILabel` and  `UITextView` for various test cases.
- A micro benchmark that lets you measure and compare the layout and render performance of `STUTextFrame`, `NSStringDrawing` and Text Kit for various  test cases.
- A view that implements a "tap to read more" feature with `STULabel`.

## Status

STULabel is pre-release ("beta") software. It has bugs, it needs more tests and it needs more documentation, yet it might already be good enough for your purposes. If you want to use it for anything serious, please subscribe to the bug tracker and update frequently.

The API and behaviour should be mostly stable now before the 1.0 release.  (*Binary* interface (ABI) stability is an explicit non-goal of this open source library.)

## License

Except where noted otherwise, everything in this repository is distributed under the terms of the 2-clause BSD license in [LICENSE.txt](LICENSE.txt).

The generated table and conformance fixtures use [Unicode Character Database 17.0.0](https://www.unicode.org/Public/17.0.0/ucd/ReadMe.txt) data, © 2025 Unicode®, Inc. The [Unicode License v3 notice](Source/STULabel/Resources/Unicode-License.txt) is also included in the STULabel resource bundle.

## Integration

Upgrading an existing app? The [migration guide](MIGRATION.md) covers the package products, removed long-press callbacks, screen helpers, final text frames and supported deployment targets.

### Swift Package Manager

The package targets iOS 26 and Mac Catalyst 26 or later. It uses Swift tools 6.2 and Swift 6 language mode. In Xcode, choose **File → Add Package Dependencies…**, enter `https://github.com/jhall-bp/STULabel.git`, and add the `STULabelSwift` product to your application target.

```swift
import STULabelSwift

let label = STULabel()
label.text = "Hello, SwiftPM"
```

`STULabelSwift` re-exports `STULabel`, so the core types and the Swift overlay are available from that single import. SwiftPM automatically embeds the localized accessibility drag descriptor. Apps supply link menus through the [label delegate](#selection-and-link-menus).

### Swift attributed strings

Use the `stu` attribute scope when converting between Foundation's attributed-string types:

```swift
let text = try AttributedString(nsText, including: \.stu)
let restored = try NSAttributedString(text, including: \.stu)
label.attributedText = restored
```

The scope preserves STULabel backgrounds, paragraph styles, truncation scopes, attachments, and
hyphenation locales together with UIKit and accessibility attributes. Attachment and truncation-scope
identity is preserved. STULabel regenerates attachment run delegates during shaping; other Core Text
consumers can call `stu_attributedStringByAddingCTRunDelegatesForSTUTextAttachments()`.

### Core module and Clang submodules

For Objective-C compatibility or advanced use, add the `STULabel` product instead and import the core module directly:

```objective-c
@import STULabel;
@import STULabel.Mutex;
```

The existing `Unsafe`, `DynamicTypeFontScaling`, `ImageUtils`, `MainScreenProperties`, `Mutex`, `ObjCRuntimeWrappers`, and `SwiftExtensions` submodules remain available.

### Migrating STUTextFrame subclasses

`STUTextFrame` is now final in Swift and Objective-C. If you subclassed it, move your stored properties into a wrapper that holds a frame. The previous initializer could discard subclass state when it allocated the finished layout. Existing code that creates frames directly needs no changes.

### Package dependency constraint

The core uses `unsafeFlags` for ARC, Objective-C++ and C++ compilation. Add the product directly to your Xcode app target. SwiftPM [restricts products that use unsafe flags](https://docs.swift.org/package-manager/PackageDescription/PackageDescription.html) when another package depends on them. The [example package](Integration/PackageConsumer/Package.swift) uses a local path dependency. A successful local build does not establish support for remote versioned package dependencies.

### LLDB formatters

The STULabel source contains an [LLDB Python script](Source/STULabel/stu_label_lldb_formatters.py) that defines data formatters for various types defined by the library. If you find yourself stepping through STULabel code in Xcode, importing this script will improve your debugging experience.
  
## Running the tests

Open the package in Xcode 27.2, select the `STULabel-Package` scheme and the **iPhone 18 Pro (iOS 27.2)** simulator, then run the tests. CI runs `just test` on the same simulator for all three test targets (Swift, Objective-C ARC, and Objective-C no-ARC). `just test-fast` and the [Release benchmarks](Source/STULabel/STULabel.docc/Articles/TestingAndBenchmarking.md) use it too.

The iOS image references were recorded on iOS 27.0 and verified on iOS 27.2. Cases with different native rendering use separate `.macCatalyst.png` references reviewed on macOS 27.3. Core Text font rasterization can change glyph-edge pixels across OS versions. Reproduce any differences on the corresponding platform before changing reference images or tolerances.

SnapshotTesting is temporarily pinned to 1.18.9 because 1.19.x can read beyond grayscale or RGB image buffers while producing a failure image. Run `SnapshotComparisonTests` before upgrading the dependency. It exercises that failure-reporting path, including perceptual comparison. This version reports snapshot failure images through paths in the test log.

## Support

If you've found a bug, please create a GitHub issue. If possible, please provide sample code that reproduces the issue.

If you have a question regarding the use of STULabel, e.g. how to accomplish a certain text layout, please ask the question on Stack Overflow and tag it with 'STULabel'.

## Some features in detail

### Performance

`STUShapedString` lets you shape text once and lay it out at different widths. An `STUTextFrame` stores the result of a layout so you can draw it again, for example with a different highlight. Automatic text scaling increases the available layout width and scales the result when drawing. This lets the layout reuse the attributed string and its fonts.

The [Release benchmarks](Source/STULabel/STULabel.docc/Articles/TestingAndBenchmarking.md) measure specific workloads. To compare `STULabel`, `UILabel` and `UITextView` on your own device, use the label benchmark in the Demo app.

### Dynamic Type

Enabling `adjustsFontForContentSizeCategory` immediately adjusts the label’s existing scalable fonts. If you assign an explicit font after enabling adjustment, the label uses it as supplied until the content size category or legibility weight changes. This applies to plain, attributed, shaped and prerendered text. Resolve the font for the target label when preparing the content.

```swift
label.adjustsFontForContentSizeCategory = true
label.font = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: label.traitCollection)
```

For custom fonts, use `UIFontMetrics` with the same traits. Omit the font attribute to let the label supply its default body font.

### Async rendering

Text layout and rendering can constitute a large part of the total time that the main thread spends on layout and rendering, particularly if the text is written in languages using complex scripts, like e.g. Hindi or Arabic. The asynchronous layout and rendering support in `STULabel` makes it easy to move at least part of this work to a background thread. (Image decoding and drawing can be another main-thread performance bottleneck on iOS, but that is usually much simpler to move to a background thread than text layout and rendering).

The `UITableView` example in the Demo app lets you enable or disable async and prefetch rendering for the `STULabel` views and thus allows you to observe the effect that these features can have on scrolling performance. (If you're using a fast device, you may have to increase the auto scroll speed to make the difference obvious.)

You can enable asynchronous rendering for `STULabel` views simply by setting the `displaysAsynchronously` property to true. 

Doing the full text layout asynchronously is a bit more complicated, since you'll have to do it e.g. in a collection view prefetch handler and you need to know all the relevant layout parameters in advance in order to configure the [`STULabelPrerenderer`](Source/STULabel/STULabelPrerenderer.h) object.

If the layout width is still unknown, you can shape the attributed strings in advance and assign the resulting `STUShapedString` instances to the labels’ `shapedText` property.

You can reuse a shaped string for successive layouts and a frame for successive draws. For work that overlaps, give each worker its own shaped string, frame and drawing context. A shaped string retains a Core Text typesetter, and drawing, measuring and hit testing a frame can access the same lines and runs. [Core Text recommends keeping these objects within one operation, queue or thread](https://developer.apple.com/documentation/coretext/).

When handing off a prerenderer, use the label’s `configure(with:)` API. Avoid starting separate layout or drawing work on its objects while rendering is in progress. Very large labels can draw neighboring tiles in parallel internally. The library does not yet isolate a line that spans those tiles.

Asynchronous rendering can cause visible flicker or interfere with animations. `STULabel` switches to synchronous rendering in some cases, such as when layout starts inside a `UIView` animation block. You can also disable asynchronous rendering temporarily through the label delegate.

### Flexible text truncation

- STULabel lets you specify the attributed string that should be used as the truncation token. This way you can e.g. use "……" for ellipsizing Chinese text. Or you can implement a 'tap to read more' feature by setting the string `"… more"` with a link attribute as the truncation token and then setting `maximumNumberOfLines` to 0 when the link is tapped.

- STULabel lets you customize the possible truncation points in the text. If you e.g. want to prevent truncations in the middle of certain words or after whitespace, you can do so by setting a `truncationRangeAdjuster` function that doesn't accept such positions.

- STULabel lets you specify multiple truncation scopes within the same attributed string. This lets you display paragraphs with different truncation rules in a single label.

  For example, you can display the full text of a Twitter message in a single `STULabel` by designating the first line of text with the user name as a separate truncation scope, so that the user name gets truncated if necessary, but the timestamp and the following paragraphs are left intact. The `UITableView` in the Demo app does exactly this for the "Social media" test cases.

## Limitations and differences compared to UILabel and UITextView

### No Interface Builder support

Configure `STULabel` in code. The library does not provide Interface Builder inspectors for its text and layout properties.

### Auto Layout support

- A multiline label’s intrinsic height depends on its width. `STULabel` measures the text at the current width and caches a wide measurement for the intrinsic width. It invalidates the intrinsic size when a width change can affect the layout. If constraints already determine the width, you can set `hasIntrinsicContentWidth` to `false`.

- Give a multiline `STULabel` its intended width before calling `UIView.systemLayoutSizeFitting(_:)`. A fitting pass can otherwise use an intrinsic height measured at a different width.

  For a self-sizing `UITableViewCell` or `UICollectionViewCell`, lay out the cell at the target width before asking for the fitting size.

  ```swift
  override func systemLayoutSizeFitting(
    _ targetSize: CGSize,
    withHorizontalFittingPriority hp: UILayoutPriority,
    verticalFittingPriority vp: UILayoutPriority
  ) -> CGSize {
    layoutIfNeeded()
    return super.systemLayoutSizeFitting(
      targetSize, withHorizontalFittingPriority: hp, verticalFittingPriority: vp)
  }
  ```

  This assumes the cell already has the target width. Otherwise, [adjust its bounds before layout](Demo/Demo/AutoHeightTableViewCell.swift).

- To expose the baselines of a `STULabel` subview, override `firstBaselineAnchor` and `lastBaselineAnchor` and return the label’s corresponding anchors. UIKit’s private baseline handling limits what `viewForFirstBaselineLayout` and `viewForLastBaselineLayout` can provide for a custom label.
  
- System spacing constraints created with APIs such as `constraint(equalToSystemSpacingBelow:multiplier:)` do not work properly with `STULabel` views because they rely on private UIKit behavior.
  
  As a replacement for the vertical system spacing constraints, STULabel provides `NSLayoutYAxisAnchor` extension methods that allow you to create constraints relative to the exact line heights of the involved `STULabel` views, see [`NSLayoutAnchor+STULabelSpacing.overlay.swift`](Source/STULabelSwift/NSLayoutAnchor+STULabelSpacing.overlay.swift) or [`NSLayoutAnchor+STULabelSpacing.h`](Source/STULabel/NSLayoutAnchor+STULabelSpacing.h).
  
### Line height

- `UILabel` ignores the font `leading` ('line gap') property when computing the line height and spacing, while `UITextView` and `STULabel` do not. This will lead to differences in the default line height and layout bounds if a font has a positive `leading`. 

  Unless compensated by e.g. an appropriate `lineSpacing` paragraph style property, ignoring a positive leading will generally lead to inadequate line spacing, especially when typesetting e.g. Arabic or Thai text. Note that while the default label font and the fonts returned by `UIFont.systemFont` have a zero leading, the fonts returned by `UIFont.preferredFont` usually have a positive leading. (Some preferred fonts also have a *negative* leading, like e.g. the 'caption2' style fonts for size categories ≤ 'large', but STULabel currently ignores negative leadings.)

- `UILabel` and `UITextView` calculate the line height only based on the typographic metrics of the original fonts, while `STULabel` in the default text layout mode will also take into account the metrics of fallback fonts that were substituted for the original fonts during typesetting. 

  Unless compensated through the paragraph style, ignoring the metrics of the substituted fonts will generally lead to inadequate line heights when typesetting e.g. Asian language texts using the system font. If you prefer the Text Kit behaviour anyway, you can set the `STULabel.textLayoutMode` to `.textKit`.
  
  (The current Text Kit behaviour is probably the reason why the ascent and descent metrics of the fonts returned by `UIFont.preferredFont` depend on the application locale and are e.g. larger in the Thai locale even when only displaying English text.)

- The `STULabel.textLayoutMode` also affects the exact line height and baseline placement in other ways, as described in the documentation for `STUTextLayoutMode`. If you prefer the Text Kit behaviour, set the `textLayoutMode` to `.textKit`.

- If a `UILabel` only has a single line, the paragraph style's line spacing is added to the bottom of the content. If the label has more than a single line, it doesn't add any line spacing after the last line. `STULabel` and `UITextView` don't imitate this inconsistency and never add any paragraph style line spacing after the last line.

### Display scale rounding

When Core Graphics draws non-emoji glyphs into a bitmap context, it will round up the vertical glyph position (assuming an upper-left origin) such that the baseline Y-coordinate falls on a pixel boundary, except if the text is rotated or the context has been configured to allow vertical subpixel positioning by explicitly setting both `setShouldSubpixelPositionFonts(true)` and `setShouldSubpixelQuantizeFonts(false)`. (The precise font rendering behaviour of Core Graphics and Core Text is completely undocumented and there are no public API functions for reading the current configuration of a `CGContext`.)

`UILabel`, `UITextView` and `STULabel` all first calculate the text layout ignoring any display scale rounding.

When `UILabel` draws text, it adjusts the origin of the drawn text rectangle such that the Y-coordinate of the last baseline is rounded to the nearest pixel boundary. Thus, the exact position of the first baseline depends on the position of the last baseline.

`UITextView` and `STULabel` don't adjust the vertical text position like `UILabel` does.

`UITextView` leaves the baseline display scale rounding to Core Graphics.

`STULabel` anticipates the display scale rounding by Core Graphics. When it draws a line of text it adjusts the text matrix of the Core Graphics context such that the baseline falls on the next pixel boundary. This approach has the advantage that the rendered emoji and non-emoji glyphs always have the correct relative vertical alignment.

Probably due to these display scale rounding issues, the intrinsic content height or `sizeThatFits` of a `UILabel` or `UITextView` can in certain situations be  1 pixel too short. Similarly, the vertical position of an `UILabel` or `UITextView` baseline anchor can be off by 1 pixel. `STULabel` doesn't have these issues.

### Alignment and layout bounds

- `UILabel` always displays the content vertically centered within its bounds, while `UITextView` always uses top alignment. `STULabel` lets you choose between top, bottom and 3 types of vertical center alignments (centered around the midpoint of the layout bounds, the x-height bounds or the cap-height bounds).

- `UITextView`  and `STULabel` both have customizable content insets, i.e. padding around the text. The `UITextView.textContainerInset` is non-zero by default, while  the `STULabel.contentInsets` are zero by default. 

  `STULabel` also supports setting the insets based on the UI layout direction (via the `STULabel.directionalContentInsets`) and exposes a `UILayoutGuide` that is pinned to bounds of the label without the insets (`STULabel.contentLayoutGuide`).

  `UILabel` does not have built-in support for content insets. It is possible to subclass `UILabel` and override `UILabel.textRect(forBounds:limitedToNumberOfLines:)` in order to implement such insets, but this can break e.g. parts of the Auto Layout support, particularly for attributed strings.

- Content insets can be important for ensuring that diacritics or other text features that exceed the typographic layout bounds do not get clipped during the rendering. Since `UILabel` doesn't have insets, it uses a different approach: When it displays text, it calculates outsets for the text that depend on the text content and the used fonts. These outsets are usually conservative and appear to be based on whether the text contains code points from certain Unicode ranges. If the layout bounds plus the calculated outsets do not fit the label view bounds and the view's `clipsToBounds` property is false (the default), the text is displayed in a sublayer whose frame exceeds the labels bounds. If it wasn't for this feature, e.g. Arabic or Thai text using the system font would regularly get clipped when being displayed in a `UILabel` view.

  `STULabel` uses the text’s image bounds and a glyph bounds cache to decide when to display the text in a sublayer. This lets diacritics and decorations extend beyond the label bounds unless `clipsContentToBounds` is set to `true`.

### Line breaking and truncation

- The line breaks that `STULabel` chooses for a given layout width and font size may slightly differ from those chosen by `UILabel` and `UITextView`, particularly for complex scripts.

- The `STULabel.sizeThatFits(_ maxSize:)` method will calculate the size that fits the specified size, even if it means truncating or scaling the text, as specified by the  truncation and scaling settings. If you want a size that doesn't involve truncation, pass a sufficiently large maximum size. This behaviour differs from the behaviour of `UILabel` and `UITextView`.

-  `STULabel`, `UILabel` and `UITextView` all handle a `NSParagraphStyle.lineBreakMode`  that is not equal to `byWordWrapping` differently. The `STULabel` behaviour is hopefully consistent and intuitive.

- In contrast to `UILabel` and `UITextView`,  `STULabel` doesn't allow "head" or "middle" truncation of the first paragraph in a multiple-paragraph truncation, because that could mislead the reader as to which part of the text was truncated. It will automatically switch to "tail" truncation instead. Similarly,  `STULabel` will *not* omit the truncation token after a paragraph if the paragraph itself fully fits but not a single line of the following text.

- `STULabel` does not support `NSLineBreakMode.byClipping` at the paragraph level,  but you can specify `.clip` as the `STULabel.lastLineTruncationMode` to allow clipping at the end of a label.

- `STULabel` does not support "text tightening", i.e. negative kerning, as an alternative to truncation, like `UILabel` does through the `allowsDefaultTighteningForTruncation` and `NSParagraphStyle.allowsDefaultTighteningForTruncation` properties.
  
  If you want to avoid truncation, consider allowing the text to scale by specifying a `minimumTextScaleFactor` less than 1.
  
### Text attributes and decorations

- When you set `attributedText`, the label fills in missing fonts with the preferred Body font
  for its trait collection and missing foreground colors with `UIColor.label`.
  If you construct an `STUShapedString` yourself and assign it to `shapedText`, Core Text uses
  its own defaults. Specify the font and color before shaping to match the label.

- `STULabel` will generally draw text decorations slightly different from `UILabel` and `UITextView`. For example, the
underline thickness is calculated based both on the original font and the substituted font (which leads to a more consistent thickness) and the descender gaps are more accurate. 

- `STULabel` does not support  `NSUnderlineStyle.byWord`. 

- `STULabel` does not support  the `.obliqueness`, `.expansion` and `.textEffect` string attributes. Instead of using these attributes, you could use a different font (possibly one with a nonstandard font matrix).

- `STULabel` does not support `NSTextBlock`, `NSTextList`,  `NSTextTable` and other Text Kit attributes.

### Links

- `STULabel` has no built-in support for automatically detecting URLs, telephone numbers, etc. like `UITextView` does through the `dataDetectorTypes` property. 
  
   Instead of letting the label detect the links, you could implement a helper function that uses `NSDataDetector` to find the relevant text ranges and construct an attributed string containing the appropriate links. Doing it this way makes it obvious in your code when this potentially expensive operation runs and simplifies moving the work into a background thread.
   
-  `STULabel` has no built-in support for 3D touch or "Peek and Pop" link preview.

- The way links embedded in the text are announced by VoiceOver and the way links are navigable via VoiceOver differ between `STULabel`,  `UILabel`  and `UITextView` and depend on the iOS version. Some of the relevant `UIAccessibility` API is private, which complicates the support in `STULabel`.

### Selection and link menus

- Set `label.isSelectable = true` in Swift to enable native, read-only text selection.
  Selection and Copy use the displayed text, including any unlinked text in a truncation token.
  Start a selection outside a link. A linked truncation control such as “more” stays interactive
  and is excluded from selection.

- Implement `STULabelDelegate.label(_:contextMenuConfigurationForLink:at:)` to return a
  `UIContextMenuConfiguration` for a link. This works even when selection gestures are disabled.
  If there’s no existing selection, the label temporarily selects the link’s selectable text.
  Dismissing the menu clears only that temporary selection.
  With `releasesTextFrameAfterRendering` enabled, a pending layout can make the old frame
  unavailable. The delegate still receives the visible link, and the label skips the text
  preview and temporary selection until the next draw.

### Other limitations

- `STULabel` and `STUTextFrame` don't support specifying an exclusion path, in contrast to  `UITextView` and `NSTextContainer`.

  In some situations, horizontal paragraph indentations may be a sufficient alternative to a general exclusion path. `STUParagraphStyle` lets you specify the number of lines in a paragraph to which the `initialLinesHeadIndent` and a `initialLinesTailIndent` apply (similar to what you can do with Android's [`LeadingMarginSpan2`](https://developer.android.com/reference/android/text/style/LeadingMarginSpan.LeadingMarginSpan2)), which make the indentations a little more flexible than in `UILabel` and `UITextView`.

- STULabel does not support vertical text.

(This list is not complete.)
