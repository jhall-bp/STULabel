# Styling attributed text and supporting Dynamic Type

Set fonts and colors for the target view, preserve STULabel attributes, and adapt text to changes in the user's environment.

## Overview

Assign an `NSAttributedString` to ``STULabel/STULabel/attributedText`` to display
styled text. For ranges with no font, the label supplies the preferred body font
for its traits. For missing foreground colors it supplies `UIColor.label`.
Explicit attributes take precedence. If you build a ``STUShapedString`` directly,
supply these attributes yourself so that Core Text lays out the same text.

### Scale text in the right environment

Enabling `adjustsFontForContentSizeCategory` immediately adjusts the label's
existing scalable fonts. If you assign an explicit font after enabling adjustment,
the label uses the font as supplied until the content size category or legibility
weight changes. This applies to plain, attributed, shaped and prerendered text.

```swift
import STULabelSwift
import UIKit

@MainActor
func setHeadlineStyle(on label: STULabel) {
  label.adjustsFontForContentSizeCategory = true
  label.font = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: label.traitCollection)
}
```

Resolve custom fonts with `UIFontMetrics` and the same trait collection. An
inherited or overridden content size category can differ between a controller
and its labels. Rebuild prepared content when the relevant traits change.

### Round-trip Swift attributed strings

Use the Swift overlay's `stu` attribute scope in both directions.

```swift
func roundTrip(_ text: NSAttributedString) throws -> NSAttributedString {
  let value = try AttributedString(text, including: \.stu)
  return try NSAttributedString(value, including: \.stu)
}
```

This scope carries STULabel backgrounds, paragraph styles, truncation scopes,
attachments and hyphenation locales along with UIKit and accessibility
attributes. It preserves the identity of attachments and truncation scopes.
Sharing a reference across actors still requires appropriate isolation.

STULabel regenerates attachment run delegates when shaping. If you pass the result
to a different Core Text consumer, call
`stu_attributedStringByAddingCTRunDelegatesForSTUTextAttachments()` as needed.

### Highlight and decorate text

Use ``STUTextHighlightStyle`` to change the color or decoration of a range without
laying out the text again. Use ``STUBackgroundAttribute`` for backgrounds with
custom insets or rounded corners, and ``STUTextAttachment`` for inline content.

Underline thickness accounts for both the original font and substituted fonts.
Gaps around descenders can differ from those in `UILabel` and `UITextView`.

The renderer doesn't support `NSUnderlineStyle.byWord`, the `.obliqueness`,
`.expansion` and `.textEffect` attributes, or Text Kit features such as
`NSTextBlock`, `NSTextList` and `NSTextTable`. For a slanted or expanded
appearance, consider a different font or a custom font matrix.

## See Also

- <doc:UnderstandingTextMetrics>
- <doc:TruncatingText>
- <doc:InteractingWithLinks>
