# Migrating to the Swift package

Replace a framework or CocoaPods installation, update your delegates, and review rendering and layout assumptions.

## Overview

This is a breaking change. Rebuild your app and its dependencies together.
STULabel doesn't promise binary compatibility.

### Move the app target

1. Check your deployment targets and toolchain against <doc:GettingStarted>.
2. Remove the old framework or pod, manual embed phases, separate imports of
   the old overlay, and duplicate resource copies.
3. Add the package once. Use the `STULabelSwift` product and `import STULabelSwift`
   for Swift. For Objective-C or Swift without the overlay, use `STULabel`.
4. If you repackage the library, preserve the resource bundle with its accessibility
   translations and Unicode notice. Include the BSD terms in your distribution.
   See <doc:ProjectInformation>.

The production core uses ARC, including the prerenderer. The no-ARC test target
exercises interoperability. Remove any old per-file instructions that built the
prerenderer without ARC. The package still uses unsafe compiler flags. Verify
dependency resolution, linking and resource loading with your supported toolchains.

### Migrate link interactions

Search for `label:link:canBeLongPressedAtPoint:` and
`label:link:wasLongPressedAtPoint:`. Both were optional delegate methods, so
an old implementation can compile and silently stop receiving callbacks.

Move eligibility and menu creation to
``STULabelDelegate/label:contextMenuConfigurationForLink:atLocation:``. Return
`nil` to decline the menu and keep tap handling separate. The complete Swift
delegate in <doc:InteractingWithLinks> shows both paths. Check taps, long presses
and dismissal with selection enabled and disabled. Test existing selections,
linked truncation tokens and copied text.

### Replace screen globals

Remove any call to `stu_initializeMainScreenProperties`. Use the environment of
the view or window displaying the text. Supply the same traits to the prerenderer.

| Removed helper | Replacement |
| --- | --- |
| `stu_screenPortraitSize`, `stu_mainScreenPortraitSize` | Use the container's bounds for layout. For display bounds, obtain the screen from the intended window scene. |
| `stu_mainScreenScale` | `label.traitCollection.displayScale` or `stu_displayScaleForTraitCollection` |
| `stu_mainScreenDisplayGamut` | `label.traitCollection.displayGamut` or `stu_displayGamutForTraitCollection` |

### Review layout and ownership

- ``STUTextFrame`` is final in both Swift and Objective-C. Move subclass state
  into a wrapper that holds a frame. The previous initializer could discard
  subclass state when allocating the finished layout. Code that creates frames
  directly needs no changes.
- Reuse shaped strings and frames sequentially and give concurrent workers
  independent objects. See <doc:ChoosingWhatToPrefetch>.
- Check missing font and foreground color attributes. Supply both before
  direct shaping. If Dynamic Type is already enabled, resolve explicit fonts
  for the current traits. See <doc:StylingText>.
- Check right-to-left selections, clipping, paragraph truncation, transformed
  fonts and baseline spacing against your rendering tests.
- Keep Swift 6 isolation diagnostics visible when working with
  ``STUBackgroundAttribute``, ``STUParagraphStyle``, ``STUTruncationScope`` and
  ``STUTextAttachment``. The overlay preserves reference identity.

### Verify a distribution

| Toolchain and runtime | Evidence and remaining work |
| --- | --- |
| Xcode 27.3, iOS 27.3 simulator and macOS 27.3 Catalyst | During the original migration, a local path consumer and a local Git tag both built. The link delegate compiled. Linked tests of the tagged package verified label display, localized drag descriptions, French translation and the full Unicode license on both platforms. |
| Xcode 27.2 and iOS 27.2 | The [CI workflow](https://github.com/jhall-bp/STULabel/blob/master/.github/workflows/ci.yml) pins this combination. Recheck the release revision. |
| iOS 26 and Mac Catalyst 26 | Deployment minimums. Verify on the oldest supported runtimes before shipping. |

Check the exact published URL and version. The original local consumer checks
can't establish the availability of a remote tag.
