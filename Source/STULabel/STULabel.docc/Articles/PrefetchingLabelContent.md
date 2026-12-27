# Prefetching text for table and collection views

Prepare a label before its cell appears, use the result during cell configuration, and cancel work when scrolling changes direction.

## Overview

UIKit suggests rows or items that it expects to show soon. A cell can arrive before
its image is ready, or without any prefetch request. Handle all three paths in the
same place, when you configure the cell.

| What happened | What to do in the cell provider |
| --- | --- |
| The image is ready | Pass the prerenderer to the label. |
| Rendering has started | Pass the same prerenderer to an async label. The label can receive the result when it finishes. |
| UIKit skipped or cancelled prefetching | Configure the label directly from the current model. |

### Prepare a matching label

This example uses one section of uniformly sized, two-line headlines. Each cell
has one ``STULabel/STULabel``. The cell's layout determines the label's bounds.
Use one instance of the following helper per list.

The helper samples a displayed label because the table and its cells can have
different traits, margins and widths. If there's no representative label yet,
it skips the speculative work. The first cells still display normally.

```swift
import STULabelSwift
import UIKit

@MainActor
final class HeadlinePrefetcher: NSObject {
  var headlines: [NSAttributedString] = [] {
    didSet { invalidate() }
  }
  weak var visibleLabel: STULabel?

  private let queue = DispatchQueue(label: "Headlines.prefetch", qos: .userInitiated)
  private let insets = UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
  private var pending: [IndexPath: STULabelPrerenderer] = [:]

  func invalidate() {
    pending.removeAll()
    visibleLabel = nil
  }

  private func prepare(_ paths: [IndexPath]) {
    guard let label = visibleLabel, label.window != nil, !label.bounds.isEmpty else { return }
    for path in paths where pending[path] == nil {
      let renderer = STULabelPrerenderer(traitCollection: label.traitCollection)
      renderer.setSize(label.bounds.size, contentInsets: insets, options: [])
      renderer.userInterfaceLayoutDirection = label.effectiveUserInterfaceLayoutDirection
      renderer.maximumNumberOfLines = 2
      renderer.attributedText = headlines[path.item]
      renderer.renderAsync(on: queue)
      pending[path] = renderer
    }
  }

  private func cancel(_ paths: [IndexPath]) {
    for path in paths {
      pending.removeValue(forKey: path)
    }
  }

  func configure(_ label: STULabel, at path: IndexPath) {
    label.displaysAsynchronously = true
    if let renderer = pending.removeValue(forKey: path) {
      label.configure(with: renderer)
    } else {
      label.contentInsets = insets
      label.maximumNumberOfLines = 2
      label.attributedText = headlines[path.item]
    }
  }
}
```

The dictionary holds a strong reference until the cell takes the request or UIKit
cancels it. Releasing the last owner of an unused ``STULabelPrerenderer`` asks the
worker to stop. A layer waiting for the result keeps the prerenderer alive. Cancellation
is cooperative and can arrive after the image has already been drawn.

### Connect the UIKit callbacks

Keep the following extensions in the same file as the helper. Forward the index
paths in UIKit's priority order. A single queue lets the closest requests start
first within a batch. See <doc:TuningPrefetching> before applying this policy to
expensive cells.

```swift
extension HeadlinePrefetcher: UITableViewDataSourcePrefetching {
  func tableView(_ tableView: UITableView, prefetchRowsAt indexPaths: [IndexPath]) {
    prepare(indexPaths)
  }

  func tableView(_ tableView: UITableView, cancelPrefetchingForRowsAt indexPaths: [IndexPath]) {
    cancel(indexPaths)
  }
}

extension HeadlinePrefetcher: UICollectionViewDataSourcePrefetching {
  func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
    prepare(indexPaths)
  }

  func collectionView(
    _ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]
  ) {
    cancel(indexPaths)
  }
}
```

Declare `private let prefetcher = HeadlinePrefetcher()` in your controller. Populate `headlines`
from the same snapshot that supplies your row or item count. Leave
`isPrefetchingEnabled` enabled. Both UIKit views hold their prefetch data source weakly.

| When | Table view | Collection view |
| --- | --- | --- |
| Set up the view | `tableView.prefetchDataSource = prefetcher` | `collectionView.prefetchDataSource = prefetcher` |
| Configure every new or reused cell | Call `prefetcher.configure(cell.headline, at: indexPath)` in `cellForRowAt`. | Call the same method in `cellForItemAt` or the cell registration handler. |
| A cell is about to appear | Set `prefetcher.visibleLabel = cell.headline` in `willDisplay`. | Set the same property in `willDisplay`. |

### Keep requests valid across changes

An index path identifies a position in one snapshot. Replace `headlines` before
reloading or reordering this example's data. For a diffable data source, resolve
paths against the current snapshot and use stable identifiers plus a content
revision, or discard pending work before applying a new snapshot.

Call `invalidate()` when the label size, layout direction, typography, or appearance
changes. Supply a new representative label after layout. Configure visible cells
with the new content as well. For mixed cell designs, use the appropriate layout
and traits for each design. If you can't predict them, <doc:ChoosingWhatToPrefetch>
describes how to prepare less work.

## See Also

- ``STULabel/STULabel/configureWithPrerenderer:``
- ``STULabelPrerenderer/renderAsyncOnQueue:``
- [UITableViewDataSourcePrefetching](https://developer.apple.com/documentation/uikit/uitableviewdatasourceprefetching)
- [UICollectionViewDataSourcePrefetching](https://developer.apple.com/documentation/uikit/uicollectionviewdatasourceprefetching)
