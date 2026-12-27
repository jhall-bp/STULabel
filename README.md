# STULabel

[![CI](https://github.com/jhall-bp/STULabel/actions/workflows/ci.yml/badge.svg)](https://github.com/jhall-bp/STULabel/actions/workflows/ci.yml)
[![Swift tools 6.2](https://img.shields.io/badge/Swift%20tools-6.2-orange.svg?style=flat)](https://swift.org)
![Platform](https://img.shields.io/badge/platform-iOS%2026%2B%20%7C%20Mac%20Catalyst%2026%2B-blue.svg?style=flat)
[![License](https://img.shields.io/badge/license-2--clause%20BSD-blue.svg?style=flat)](LICENSE.txt)

STULabel is a UIKit label and layer for attributed text, built on Core Text.
It supports asynchronous layout and drawing, interactive links and selection,
custom truncation, Dynamic Type and right-to-left text.

[Add STULabel to your app](Source/STULabel/STULabel.docc/Articles/GettingStarted.md)
or [migrate an existing integration](Source/STULabel/STULabel.docc/Articles/MigratingToSwiftPackage.md).
Swift apps can import `STULabelSwift` for both the core API and the Swift overlay.

## Documentation

Open the package in Xcode, choose **Product → Build Documentation**, then open
**STULabel** in the documentation viewer. You can also browse the
[DocC catalog](Source/STULabel/STULabel.docc) here.

| Task | Guides |
| --- | --- |
| Prepare scrolling cells | [Table and collection views](Source/STULabel/STULabel.docc/Articles/PrefetchingLabelContent.md) · [How much to prefetch](Source/STULabel/STULabel.docc/Articles/ChoosingWhatToPrefetch.md) · [Tuning and cancellation](Source/STULabel/STULabel.docc/Articles/TuningPrefetching.md) |
| Style and lay out text | [Attributed text and Dynamic Type](Source/STULabel/STULabel.docc/Articles/StylingText.md) · [Self-sizing cells](Source/STULabel/STULabel.docc/Articles/LayingOutLabels.md) · [Line metrics](Source/STULabel/STULabel.docc/Articles/UnderstandingTextMetrics.md) |
| Customize a label | [Truncation](Source/STULabel/STULabel.docc/Articles/TruncatingText.md) · [Links, menus and selection](Source/STULabel/STULabel.docc/Articles/InteractingWithLinks.md) · [Drawing](Source/STULabel/STULabel.docc/Articles/DrawingText.md) |
| Explore and measure | [Demo app](Source/STULabel/STULabel.docc/Articles/UsingTheDemo.md) · [Tests and benchmarks](Source/STULabel/STULabel.docc/Articles/TestingAndBenchmarking.md) · [Historical reports](Source/STULabel/STULabel.docc/History) · [Raw samples](Benchmarks) |

## Project

STULabel is beta software. See [project status and support](Source/STULabel/STULabel.docc/Articles/ProjectInformation.md)
or [report an issue](https://github.com/jhall-bp/STULabel/issues).
The [2-clause BSD license](LICENSE.txt) applies unless otherwise noted.
The resource bundle includes the [Unicode License v3 notice](Source/STULabel/Resources/Unicode-License.txt).
