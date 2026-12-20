# Migrating to the Swift package

This is a breaking update from the framework and CocoaPods distribution. Rebuild client targets and dependencies together. The library does not promise binary compatibility.

## Move the app target

1. Confirm that your app supports iOS 26 or Mac Catalyst 26 and a Swift 6.2 tools-compatible Xcode. The package uses Swift 6 language mode. Check the [verification matrix](#verification-matrix) for what has actually run.
2. Remove the old framework or pod from the target, including any manual embed phase, code that imports the old overlay separately and duplicate resource copies. Add the [Swift package](README.md#swift-package-manager) once.
3. For Swift, add the **STULabelSwift** product and use `import STULabelSwift`. It re-exports the core types. For Objective-C, or Swift without the overlay, add **STULabel** and import the core module.
4. Preserve the generated resource bundle when repackaging. It contains accessibility translations and the [Unicode notice](Source/STULabel/Resources/Unicode-License.txt). Include the [BSD terms](LICENSE.txt) in your distribution.

The package intentionally uses [unsafe compiler flags](Package.swift) to compile performance-sensitive files without ARC and the remaining implementation with ARC. [SwiftPM describes restrictions on products using unsafe flags](https://docs.swift.org/package-manager/PackageDescription/PackageDescription.html). Verify resolution, linking and resources with your dependency policy and Xcode version. Keep the ARC split intact.

## Migrate link interactions

Search delegates for `label:link:canBeLongPressedAtPoint:` and `label:link:wasLongPressedAtPoint:`. Both were optional. Old implementations can still compile and silently stop receiving callbacks. Move the eligibility decision and menu construction to `label:contextMenuConfigurationForLink:atLocation:`. Return `nil` to decline the menu. Keep tap handling separate.

This delegate opens URL links on tap and offers the same action in a menu.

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

Keep a strong reference to the delegate and assign it to `label.delegate`. Test taps, long presses and dismissal with selection enabled and disabled. A context menu can temporarily select the link. Dismissal preserves a pre-existing selection. Check linked truncation tokens and copy behavior in your own text.

## Replace screen globals

Remove any call to `stu_initializeMainScreenProperties`. Choose traits from the view or window that will show the text. Pass the same environment to a prerenderer.

| Removed helper | Replacement |
|:--|:--|
| `stu_screenPortraitSize`, `stu_mainScreenPortraitSize` | Measure with the container’s bounds. For physical display bounds, get the screen from the intended window scene. |
| `stu_mainScreenScale` | `label.traitCollection.displayScale` or `stu_displayScaleForTraitCollection` |
| `stu_mainScreenDisplayGamut` | `label.traitCollection.displayGamut` or `stu_displayGamutForTraitCollection` |

## Review layout and ownership

- [Wrap any STUTextFrame subclass](README.md#migrating-stutextframe-subclasses). The class is final in both Objective-C and Swift.
- Reuse shaped strings and frames sequentially. Prepare independent objects for [concurrent work](README.md#async-rendering). Pass the consuming label’s traits to `STULabelPrerenderer(traitCollection:)`.
- Attributed text may acquire a missing font or foreground color. Supply those attributes when preparing shaped text directly. Resolve explicit fonts for the current traits when [Dynamic Type](README.md#dynamic-type) is already enabled.
- Check right-to-left selections, clipping, paragraph truncation, transformed fonts and baseline spacing against your app’s rendering tests.
- Keep Swift 6 diagnostics visible for typed attributed-string access involving `STUBackgroundAttribute`, `STUParagraphStyle`, `STUTruncationScope` and `STUTextAttachment`. The overlay preserves reference identity. Avoid assuming that values are safe to share across actors.

## Verification matrix

| Toolchain and runtime | Evidence |
|:--|:--|
| Xcode 27.3, iOS 27.3 simulator and macOS 27.3 Catalyst | A local path consumer and a local Git tag both built. The example above compiled. Linked tests of the tagged package verified label display, the localized drag description, the French translation and the complete Unicode license on both platforms. |
| Xcode 27.2, iOS 27.2 | The [CI workflow](.github/workflows/ci.yml) pins this combination. Re-run on the intended release revision. |
| iOS 26 and Mac Catalyst 26 | Deployment minimums. Verify on the oldest supported runtimes before shipping. |

Verify the exact published package URL and version with each toolchain you support. A local fixture cannot confirm availability of a published tag.
