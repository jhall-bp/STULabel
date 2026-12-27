# Understanding line height and pixel alignment

Choose a line layout mode and account for font substitution, spacing and rounding when matching UIKit text.

## Overview

The same string can wrap or occupy a different height in a ``STULabel/STULabel``,
a `UILabel` and a `UITextView`. Start with the same font, paragraph style,
width and insets, then compare the baselines.

### Choose a layout mode

| Setting | How line metrics are calculated |
| --- | --- |
| `.default` | Considers fonts before and after substitution. Distributes extra height above and below the line. |
| `.textKit` | Uses the original fonts for the line metrics. Follows Text Kit's baseline placement and spacing rules. |

For a closer match to a text view, try `label.textLayoutMode = .textKit`.
The default mode allows space for fallback glyphs that exceed the metrics
of the requested font. This matters when a line mixes writing systems.
See ``STUTextLayoutMode`` for the formulas and the treatment of the last line.

### Account for leading and paragraph spacing

Font leading is the gap a font recommends between lines. `UILabel` generally
ignores it. `UITextView` and STULabel use positive leading. System fonts can
have zero leading while preferred fonts can have positive leading, or negative
leading at some caption sizes. STULabel ignores negative leading. Preferred
font metrics can also vary with the application locale.

Check line spacing with full paragraphs of Arabic or Thai. Removing leading
can put adjacent lines too close together. A single-line `UILabel` can also
include paragraph line spacing at the bottom while a multiline label omits
that space after the final line. STULabel and `UITextView` omit the final line's
paragraph spacing in both cases.

Use ``STUParagraphStyle`` to set a minimum baseline distance or control the
first baseline offset when the design calls for specific spacing.

### Compare baselines at the target display scale

Text layout starts in points. In a typical unrotated bitmap context with an
upper-left origin, Core Graphics rounds the vertical position of non-emoji
glyphs to a pixel boundary. Rotation and subpixel positioning can change this
behavior. In particular, the context's subpixel positioning and quantization
settings can both affect the result. Core Graphics does not expose every
detail of that configuration.

- `UILabel` shifts the text rectangle so the final baseline lands on the nearest
  pixel. Its first baseline can therefore move when the last line changes.
- `UITextView` leaves baseline rounding to Core Graphics.
- STULabel adjusts the text matrix for each line to place its baseline on the
  next pixel boundary. This keeps emoji aligned with the other glyphs on the line.

Reported fitting heights and baseline anchors in UIKit can occasionally differ
from the drawn text by one pixel. Compare at the target view's display scale
before changing constraints or snapshot tolerances.

## See Also

- <doc:LayingOutLabels>
- ``STULabelLayoutInfo``
