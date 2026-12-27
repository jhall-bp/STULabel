# Fitting and truncating text

Control the last visible line, preserve important content, and let readers expand a label.

## Overview

Set `maximumNumberOfLines` and the space available to the label. The label's
`sizeThatFits(_:)` respects both truncation and scaling settings. To measure
the full text, remove the line limit, provide enough height and keep
`minimumTextScaleFactor` at 1. Line breaks can differ from `UILabel` and
`UITextView`, especially for complex scripts.

### Place a control inside a truncation token

A truncation token is an attributed string. For example, use a double ellipsis
for Chinese text or attach a link to an expansion control. This delegate treats
the link as an application action.

```swift
import STULabelSwift
import UIKit

@MainActor
final class ExcerptDelegate: NSObject, STULabelDelegate {
  func configure(_ label: STULabel, text: String) {
    label.delegate = self
    label.maximumNumberOfLines = 3
    label.truncationToken = NSAttributedString(
      string: "… More", attributes: [.link: "expand"]
    )
    label.text = text
  }

  func label(_ label: STULabel, link: STUTextLink, wasTappedAt point: CGPoint) {
    guard link.linkAttribute as? String == "expand" else { return }
    label.maximumNumberOfLines = 0
  }
}
```

Keep the delegate alive in the controller. Allow the label's height to grow
when the line limit changes. For a reusable cell, reset the line limit on
every configuration and keep persistent expansion state in the model. Localize
the token along with your text. The [demo](https://github.com/jhall-bp/STULabel/blob/master/Demo/Demo/Features/TapToReadMoreVC.swift)
shows expansion and collapse in mixed writing directions.

For a link confined to the token, `rangeInTruncatedString` identifies the
linked part of the displayed token. Use `rangeInOriginalString` to find the
text the token replaced. That range can span several paragraphs and excludes
any line break that remains visible after the token.

### Keep neighboring content visible

Use ``STUTruncationScope`` to apply separate rules to different paragraphs in a
single label. The demo's social media rows give the author's name its own
one-line scope so a long name can truncate while the timestamp and the body
remain visible. Use `truncationRangeAdjuster` to reject breaks within a word
or after whitespace.

### Choose how a line ends

- For multiparagraph truncation, STULabel uses tail truncation when head or
  middle truncation in the first paragraph could hide where text was removed.
  If a paragraph fits but the next one has no visible line, STULabel keeps a token.
- Use `lastLineTruncationMode = .clip` for end clipping. Paragraph-level
  `NSLineBreakMode.byClipping` is unsupported. Other non-wrapping paragraph
  modes can also behave differently across UIKit and STULabel.
- For a small amount of overflow, consider a `minimumTextScaleFactor` below 1.
  Scaling lets layout use more width and scales the result while drawing.
  The original attributed string and fonts remain reusable. STULabel doesn't
  apply negative kerning to tighten text before truncation.

STULabel lays out horizontal text and doesn't support exclusion paths. For
simple shapes, set `numberOfInitialLines`, `initialLinesHeadIndent` and
`initialLinesTailIndent` on ``STUParagraphStyle`` to indent the first few
lines of a paragraph.

## See Also

- ``STULabel/STULabel/truncationToken``
- ``STULastLineTruncationMode``
- <doc:InteractingWithLinks>
