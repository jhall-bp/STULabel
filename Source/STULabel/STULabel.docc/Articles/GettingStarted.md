# Adding STULabel to your app

Install the package, choose a product, and create your first label in code.

## Overview

``STULabel/STULabel`` is a UIKit view backed by ``STULabelLayer``. The library
uses Objective-C++ and Core Text for text shaping, layout and drawing. Use
the view when you need Auto Layout, selection, links or accessibility.
Choose the layer if you manage a layer hierarchy and its rendering environment yourself.

### Add the package

The package requires Swift tools 6.2, Swift 6 language mode, and iOS 26 or
Mac Catalyst 26 or later. In Xcode, choose **File → Add Package Dependencies…**,
enter `https://github.com/jhall-bp/STULabel.git` and add the appropriate product
to your application target.

| Product | When to choose it |
| --- | --- |
| `STULabelSwift` | Swift apps. One import makes the core types and Swift extensions available. |
| `STULabel` | Objective-C apps and Swift clients that only need the core module. |

Swift Package Manager embeds the resource bundle for accessibility translations and
the Unicode license. If you're replacing a framework or CocoaPods installation,
follow <doc:MigratingToSwiftPackage> to remove the old copies.

### Create a label

Configure the label in code. Interface Builder has no inspectors for its text
or layout properties. This example lets the layout margins determine the width.
The label supplies its own height.

```swift
import STULabelSwift
import UIKit

@MainActor
func addHeadline(to view: UIView, text: String) -> STULabel {
  let label = STULabel()
  label.translatesAutoresizingMaskIntoConstraints = false
  label.maximumNumberOfLines = 0
  label.adjustsFontForContentSizeCategory = true
  label.font = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: view.traitCollection)
  label.text = text
  view.addSubview(label)

  let margins = view.layoutMarginsGuide
  NSLayoutConstraint.activate([
    label.topAnchor.constraint(equalTo: margins.topAnchor),
    label.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
    label.trailingAnchor.constraint(equalTo: margins.trailingAnchor)
  ])
  return label
}
```

A new label displays one line by default. A line limit of zero lets the available
space determine how many lines fit. Use <doc:LayingOutLabels> for self-sizing cells
and <doc:PrefetchingLabelContent> when drawing needs to start before the cell appears.

### Import the core from Objective-C

Use the core module directly and import any explicit submodules you need.

```objective-c
@import STULabel;
@import STULabel.Mutex;
```

The available submodules are `Unsafe`, `DynamicTypeFontScaling`, `ImageUtils`,
`MainScreenProperties`, `Mutex`, `ObjCRuntimeWrappers` and `SwiftExtensions`.

### Check your dependency setup

The [package manifest](https://github.com/jhall-bp/STULabel/blob/master/Package.swift)
uses `unsafeFlags` for the core's ARC and C++ compilation settings. Swift Package Manager
[restricts dependencies that use unsafe flags](https://docs.swift.org/package-manager/PackageDescription/PackageDescription.html).
Prefer a direct dependency of the app target. The
[example package](https://github.com/jhall-bp/STULabel/blob/master/Integration/PackageConsumer/Package.swift)
uses a local path. Check a versioned remote dependency with the actual URL, version
and toolchain you intend to distribute.

## See Also

- <doc:StylingText>
- <doc:UsingTheDemo>
- <doc:ProjectInformation>
