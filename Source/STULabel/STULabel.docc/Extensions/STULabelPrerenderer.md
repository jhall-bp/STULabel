# ``STULabel/STULabelPrerenderer``

## Topics

### Preparing the label

- ``initWithTraitCollection:``
- ``attributedText``
- ``shapedText``
- ``setTextFrameOptions:``

### Specifying the available space

- ``STULabelPrerendererSizeOptions``
- ``setSize:contentInsets:options:``
- ``setSize:directionalContentInsets:options:``
- ``setWidth:maxHeight:contentInsets:``
- ``setWidth:maxHeight:directionalContentInsets:``
- ``setMaxWidth:maxHeight:contentInsets:``
- ``setMaxWidth:maxHeight:directionalContentInsets:``

### Matching the target label

- ``userInterfaceLayoutDirection``
- ``displayScale``
- ``backgroundColor``
- ``overrideTextColor``
- ``overrideLinkColor``

### Measuring text

- ``sizeThatFits``
- ``tryGetSizeThatFits:layoutInfo:``
- ``layoutInfo``
- ``links``
- ``textFrame``
- ``hasLayoutInfo``
- ``hasTextFrame``
- ``hasShapedText``

### Rendering once

- ``renderAsyncOnQueue:``
- ``renderAsync``
- ``render``
- ``renderUsingScheduler:``
- ``isFrozen``

## See Also

- <doc:PrefetchingLabelContent>
- <doc:ChoosingWhatToPrefetch>
- <doc:TuningPrefetching>
- ``STULabel/STULabel/configureWithPrerenderer:``
- ``STULabelLayer/configureWithPrerenderer:``
