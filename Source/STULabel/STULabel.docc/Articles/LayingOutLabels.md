# Laying out multiline labels

Give a label the correct width before measuring it, then align its content with nearby views.

## Overview

A multiline label's intrinsic height depends on its width. ``STULabel/STULabel``
measures at the current width and invalidates its intrinsic size when a width
change can affect layout. It caches a separate, wide measurement for the
intrinsic width.

### Measure a self-sizing cell

If constraints already determine the label's width, set
``STULabel/STULabel/hasIntrinsicContentWidth`` to `false`. This avoids work to
supply an intrinsic width the layout won't use.

Make sure a table or collection cell has its intended width before asking for
its fitting size. If the width is already correct, calling `layoutIfNeeded()`
before the superclass fitting method is enough. If a table is fitting the cell
at a new required width, lay out the cell at that width first. This cell pins
a multiline label to all four edges of its content view. The vertical
constraints let the label's height determine the cell's fitting height.

```swift
import STULabelSwift
import UIKit

final class HeadlineCell: UITableViewCell {
  let headline = STULabel()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    headline.hasIntrinsicContentWidth = false
    headline.maximumNumberOfLines = 0
    headline.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(headline)
    NSLayoutConstraint.activate([
      headline.topAnchor.constraint(equalTo: contentView.topAnchor),
      headline.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      headline.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      headline.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
    ])
  }

  required init?(coder: NSCoder) { nil }

  override func systemLayoutSizeFitting(
    _ targetSize: CGSize,
    withHorizontalFittingPriority horizontal: UILayoutPriority,
    verticalFittingPriority vertical: UILayoutPriority
  ) -> CGSize {
    let previous = bounds
    if horizontal == .required && targetSize.width != bounds.width {
      bounds.size.width = targetSize.width
    }
    layoutIfNeeded()
    if bounds != previous { bounds = previous }
    return super.systemLayoutSizeFitting(
      targetSize,
      withHorizontalFittingPriority: horizontal,
      verticalFittingPriority: vertical
    )
  }
}
```

Compare the [demo's self-sizing cell](https://github.com/jhall-bp/STULabel/blob/master/Demo/Demo/AutoHeightTableViewCell.swift).
If you compute row heights yourself, <doc:ChoosingWhatToPrefetch> shows how to
measure a specific width without creating an image for every height request.

### Align baselines across labels

Use the label's ``STULabel/STULabel/firstBaselineAnchor`` and
``STULabel/STULabel/lastBaselineAnchor``. A container view can override these
properties and return its label's anchors. UIKit's `viewForFirstBaselineLayout`
and `viewForLastBaselineLayout` alone provide limited support for custom labels.

UIKit's system-spacing constraints rely on private label behavior. Use STULabel's
`NSLayoutYAxisAnchor` extensions for spacing that tracks the two labels' actual
line heights. The constraints update when the content changes. To adjust an
offset, change `stu_labelSpacingConstraintOffset` instead of setting the
constraint's constant directly.

See the [Swift overloads](https://github.com/jhall-bp/STULabel/blob/master/Source/STULabelSwift/NSLayoutAnchor%2BSTULabelSpacing.overlay.swift)
and [Objective-C declarations](https://github.com/jhall-bp/STULabel/blob/master/Source/STULabel/NSLayoutAnchor%2BSTULabelSpacing.h).

### Choose alignment and padding

Use ``STULabelVerticalAlignment`` for top or bottom alignment, or center using the
layout bounds, x-height or cap height. For comparison, `UILabel` centers its text
vertically and `UITextView` starts at the top.

Label content insets default to zero. A text view has a nonzero default
`textContainerInset`. A standard `UILabel` has no built-in text insets, and
overriding its text rectangle can interfere with the intrinsic size of attributed text.

Set `directionalContentInsets` for leading and trailing padding that follows
the layout direction. Use ``STULabel/STULabel/contentLayoutGuide`` to constrain
another view relative to the inset content. When preparing a label in advance,
give its prerenderer the full outer width and pass the insets separately.

### Allow room for marks outside the line

Diacritics, glyphs and decorations can extend beyond typographic bounds. A
`UILabel` can use conservative outsets and an oversized sublayer to avoid
clipping. STULabel calculates image bounds with a glyph bounds cache and uses a
sublayer when needed. Leave `clipsContentToBounds` disabled to allow overhang.
Give the label enough insets if an ancestor clips its children. Check Arabic,
Thai and combining marks at the smallest sizes you support.

## See Also

- <doc:UnderstandingTextMetrics>
- <doc:TruncatingText>
- <doc:TuningPrefetching>
