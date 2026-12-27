# Handling links, menus and text selection

Make ranges of attributed text interactive and choose which displayed text readers can copy.

## Overview

Add a `.link` attribute to the ranges you want readers to interact with.
STULabel groups adjacent ranges with equal link values. Each ``STUTextLink``
provides its value, geometry and ranges in the original and truncated strings.
The label's ``STULabel/STULabel/links`` contains the links in the displayed text.

For automatic detection of URLs or phone numbers, use `NSDataDetector` when
building the attributed string. Choose when to run that work, including moving
expensive detection off the main thread. STULabel has no `dataDetectorTypes` setting.

### Respond to taps and long presses

Implement ``STULabelDelegate`` to handle a tap separately from a context menu.
This delegate opens URL links and offers the same action in a menu. Return
`nil` for a link that shouldn't show a menu.

```swift
import STULabelSwift
import UIKit

@MainActor
final class LinkDelegate: NSObject, STULabelDelegate {
  func label(_ label: STULabel, link: STUTextLink, wasTappedAt point: CGPoint) {
    guard let url = link.linkAttribute as? URL else { return }
    UIApplication.shared.open(url)
  }

  func label(
    _ label: STULabel, contextMenuConfigurationForLink link: STUTextLink, at location: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard let url = link.linkAttribute as? URL else { return nil }
    return UIContextMenuConfiguration(actionProvider: { _ in
      UIMenu(children: [
        UIAction(title: "Open") { _ in UIApplication.shared.open(url) }
      ])
    })
  }
}
```

Keep the delegate in a strong property and assign it to `label.delegate`.
The label holds its delegate weakly. App-specific link values, like the
expansion control in <doc:TruncatingText>, can use the same tap method.

Use `activeLinkOverlayStyle` to customize feedback and `dragInteractionEnabled`
to control dragging. You can provide a drag item through the delegate.
Context menus are available even when selection is disabled. The library doesn't
implement legacy 3D Touch link previews.

### Enable read-only selection

Set `label.isSelectable = true` to enable native selection. Begin the selection
outside a link. Selection and Copy work with the displayed text, including
unlinked text in the truncation token. A linked expansion control stays
interactive and is excluded from selection.

With no existing selection, showing a link menu can temporarily select the
selectable part of the link. Dismissing the menu clears only the temporary
selection. A selection the reader made earlier remains intact.

If `releasesTextFrameAfterRendering` is enabled and a new layout is pending,
the old frame can be unavailable. The delegate still receives the visible link.
The label skips the preview and temporary selection until the next draw.

### Check accessibility

Verify VoiceOver announcements and navigation for links and truncated text
on the OS versions you support. They can differ from `UILabel` and `UITextView`.
Use `accessibilityElementRepresentsUntruncatedText` to choose which text to
expose and `accessibilityElementSeparatesLinkElements` to control link separation.

## See Also

- ``STULabelDelegate/label:link:wasTappedAtPoint:``
- ``STULabelDelegate/label:contextMenuConfigurationForLink:atLocation:``
- ``STULabelLinkObserver``
- ``STUTextFrameAccessibilityElement``
