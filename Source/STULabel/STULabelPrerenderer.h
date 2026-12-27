// Copyright 2017–2018 Stephan Tolksdorf

#import "STULabelDrawingBlock.h"
#import "STULabelLayoutInfo.h"
#import "STUTextRange.h"

/// Schedules a single render task. Invoke `taskFunction(taskContext)` exactly once.
typedef void (^STULabelRenderTaskSchedulerBlock)(void *__nullable taskContext,
                                                 void (*__nonnull taskFunction)(void *__nullable taskContext));

/// The dimensions the prerenderer can shrink after laying out the text.
typedef NS_OPTIONS(uint8_t, STULabelPrerendererSizeOptions) {
  /// Fit the width to the text and horizontal insets.
  STUShrinkLabelWidthToFit = 1,
  /// Fit the height to the text and vertical insets.
  STUShrinkLabelHeightToFit = 2
};

typedef NSDirectionalEdgeInsets STUDirectionalEdgeInsets;

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

/// Prepares text layout and an optional image before a label or layer needs to display them.
///
/// Configure the text, size, insets and appearance for the target label. For image prefetching,
/// call a render method once and keep the prerenderer until the cell needs it. Pass it to
/// `configure(with:)` on the main thread, even if the image is still being drawn.
///
/// To cancel an unused prefetch, release your last strong reference. Cancellation is cooperative.
/// A layer waiting for the result keeps the prerenderer alive until delivery or reuse.
///
/// You can create and use a prerenderer on a background thread. Mutations require exclusive access.
/// While rendering is in progress, avoid separate layout and drawing operations on its shaped
/// string and text frame. Use the label or layer configuration API to hand off the result.
///
/// > Note: For links, set `overrideLinkColor` to the label's `tintColor`. For a disabled label
/// > with a non-null `disabledLinkColor`, use that color instead. A mismatch forces a redraw.
STU_EXPORT
@interface STULabelPrerenderer : NSObject

- (instancetype)init NS_UNAVAILABLE;

/// Initializes a prerenderer for the specified target trait environment.
///
/// The trait collection is preserved and made current while text is shaped and rendered. Pass the
/// target label's current trait collection.
- (instancetype)initWithTraitCollection:(UITraitCollection *)traitCollection;

/// Indicates whether a render method has been called. The image may still be in progress.
///
/// Once frozen, the prerenderer rejects further mutations and render calls.
@property (nonatomic, readonly) bool isFrozen;

/// The attributed string to shape and render.
///
/// When lazily constructing `shapedText`, ranges without a font use the preferred
/// `UIFontTextStyleBody` font resolved for the target trait collection, and ranges without a
/// foreground color use `UIColor.labelColor`. Explicit attributes are preserved. The original
/// attributed string remains available through this property.
@property (nonatomic, nullable) NSAttributedString *attributedText;

@property (nonatomic) STULabelDefaultTextAlignment defaultTextAlignment;

/// The layout direction for resolving directional insets and the default writing direction.
///
/// The initial value comes from the supplied traits. Match the label's effective layout direction.
@property (nonatomic) UIUserInterfaceLayoutDirection userInterfaceLayoutDirection;

/// Indicates whether the shaped string is available through `shapedText`.
@property (nonatomic, readonly) bool hasShapedText;

/// The prerenderer lazily constructs the `STUShapedString` instance from `self.attributedText`
/// with the default base writing direction corresponding to `self.userInterfaceLayoutDirection`.
/// If the attributed text is null, the getter returns an empty shaped string.
///
/// When the prerenderer is frozen, the getter may only be called if `self.hasShapedText`.
@property (nonatomic, readonly, null_resettable) STUShapedString *shapedText;

/// The label size supplied for layout, including content insets.
@property (nonatomic, readonly) CGSize size;

/// The dimensions that can shrink to fit the text.
@property (nonatomic, readonly) STULabelPrerendererSizeOptions sizeOptions;

/// The padding between the label bounds and the text, in points.
@property (nonatomic, readonly) UIEdgeInsets contentInsets;

/// The padding expressed using leading and trailing edges.
@property (nonatomic, readonly) STUDirectionalEdgeInsets directionalContentInsets;

/// Fixes the outer width and fits the height up to the specified maximum.
///
/// Both dimensions include the insets. This selects `shrinkLabelHeightToFit`.
- (void)setWidth:(CGFloat)width maxHeight:(CGFloat)maxHeight contentInsets:(UIEdgeInsets)contentInsets;

/// Fixes the outer width and fits the height using leading and trailing insets.
///
/// Both dimensions include the insets. This selects `shrinkLabelHeightToFit`.
- (void)setWidth:(CGFloat)width
                   maxHeight:(CGFloat)maxHeight
    directionalContentInsets:(STUDirectionalEdgeInsets)contentInsets;

/// Fits both dimensions within the supplied limits, including the insets.
///
/// This selects both `shrinkLabelWidthToFit` and `shrinkLabelHeightToFit`.
- (void)setMaxWidth:(CGFloat)maxWidth maxHeight:(CGFloat)maxHeight contentInsets:(UIEdgeInsets)contentInsets;

/// Fits both dimensions within the supplied limits using leading and trailing insets.
///
/// Both limits include the insets. This selects `shrinkLabelWidthToFit` and `shrinkLabelHeightToFit`.
- (void)setMaxWidth:(CGFloat)maxWidth
                   maxHeight:(CGFloat)maxHeight
    directionalContentInsets:(STUDirectionalEdgeInsets)contentInsets;

/// Sets the outer bounds and the padding around the text.
///
/// Pass the target label's bounds size, including the insets. Use an empty option set
/// to keep both dimensions fixed. A dimension with a fitting option acts as a maximum.
- (void)setSize:(CGSize)size contentInsets:(UIEdgeInsets)contentInsets options:(STULabelPrerendererSizeOptions)options;

/// Sets the outer bounds and resolves leading and trailing padding using the layout direction.
///
/// Include the insets in the supplied size. Use an empty option set for fixed bounds.
- (void)setSize:(CGSize)size
    directionalContentInsets:(STUDirectionalEdgeInsets)contentInsets
                     options:(STULabelPrerendererSizeOptions)options;

/// The scale used for layout and drawing, initially taken from the target trait collection.
@property (nonatomic) CGFloat displayScale;

/// The vertical placement of text inside the content insets. The default is `.top`.
@property (nonatomic) STULabelVerticalAlignment verticalAlignment;

// MARK: - STUTextFrameOptions properties

/// Applies the text frame options while preserving the prerenderer's `defaultTextAlignment`.
/// Pass nil to restore the default label options.
- (void)setTextFrameOptions:(nullable STUTextFrameOptions *)options;

/// The rules for line height and baseline placement. The default is `.default`.
@property (nonatomic) STUTextLayoutMode textLayoutMode;

/// Default value: 1
@property (nonatomic) NSInteger maximumNumberOfLines;

/// How to truncate the last visible line. The default is `.end`.
@property (nonatomic) STULastLineTruncationMode lastLineTruncationMode;

/// Default value: `nil`
@property (nonatomic, copy, nullable) NSAttributedString *truncationToken;

/// The smallest scale to use when fitting text. The default of `1` disables shrinking.
@property (nonatomic) CGFloat minimumTextScaleFactor;

/// Default value: 1/128.0 (May change in the future.)
@property (nonatomic) CGFloat textScaleFactorStepSize;

/// Default value: `.alignFirstBaseline`
@property (nonatomic) STUBaselineAdjustment textScalingBaselineAdjustment;

/// Default value: `nil`
@property (nonatomic, nullable) STULastHyphenationLocationInRangeFinder lastHyphenationLocationInRangeFinder;

// MARK: - Configuration properties that do not influence the text layout

/// The resolved background color to use when drawing.
///
/// Resolve dynamic colors using the target traits. After configuring a view, set the
/// dynamic color on the view again if its background needs to adapt to appearance changes.
@property (nonatomic, nullable) CGColorRef backgroundColor;

@property (nonatomic, getter=isHighlighted) bool highlighted;

@property (nonatomic, nullable) STUTextHighlightStyle *highlightStyle;

@property (nonatomic) STUTextRange highlightRange;

- (void)setHighlightRange:(NSRange)range type:(STUTextRangeType)rangeType NS_SWIFT_NAME(setHighlightRange(_:type:));

/// Default value: true
@property (nonatomic) bool overrideColorsApplyToHighlightedText;

/// An optional color to use in place of the text's foreground colors.
@property (nonatomic, nullable) UIColor *overrideTextColor;

/// The color the label will use for links.
///
/// Match its tint or its disabled link color to allow reuse of an image containing links.
@property (nonatomic, nullable) UIColor *overrideLinkColor;

@property (nonatomic, nullable) STULabelDrawingBlock drawingBlock;

/// Default value: `.textLayoutBoundsPlusInsets`
@property (nonatomic) STULabelDrawingBounds drawingBlockImageBounds;

@property (nonatomic) STULabelDrawingBlockColorOptions drawingBlockColorOptions;

/// Whether to clip glyphs and decorations to the label bounds. The default is `false`.
@property (nonatomic) bool clipsContentToBounds;

/// Default value: false
@property (nonatomic) bool neverUsesGrayscaleBitmapFormat;

/// Prevents use of an extended RGB bitmap. Initially true for an sRGB target display gamut.
@property (nonatomic) bool neverUsesExtendedRGBBitmapFormat;

/// Whether to release the shaped string after rendering. The default is `false`.
@property (nonatomic) bool releasesShapedStringAfterRendering;

/// Whether to release the text frame after rendering when possible. The default is `false`.
@property (nonatomic) bool releasesTextFrameAfterRendering;

// MARK: - Getting layout information

/// Indicates whether the layout, size and links are available through their getters.
@property (nonatomic, readonly) bool hasLayoutInfo;

/// Returns the layout metrics, measuring the text if necessary.
///
/// On a frozen prerenderer, read this property only when `hasLayoutInfo` is true.
/// A successful read makes the size and links available too.
@property (nonatomic, readonly) STULabelLayoutInfo layoutInfo;

/// Measures the text, including content insets, without starting an image render.
///
/// Reading this property computes any missing layout and sets `hasLayoutInfo` to true.
/// On a frozen prerenderer, read it only when `hasLayoutInfo` is already true.
/// Otherwise, use `tryGet(sizeThatFits:layoutInfo:)`.
@property (nonatomic, readonly) CGSize sizeThatFits;

/// Copies available layout results without starting layout or waiting for the worker.
///
/// Returns true if layout has completed, even if drawing is still in progress. Pass nil for
/// either output you don't need. If the method returns false, both outputs remain unchanged.
- (bool)tryGetSizeThatFits:(nullable CGSize *)outSizeThatFits
                layoutInfo:(nullable STULabelLayoutInfo *)outLayoutInfo NS_SWIFT_NAME(tryGet(sizeThatFits:layoutInfo:));

/// Returns the links in the displayed text, computing any missing layout.
///
/// On a frozen prerenderer, read this property only when `hasLayoutInfo` is true.
/// A successful read makes the layout metrics available too.
@property (nonatomic, readonly) STUTextLinkArray *links;

/// Indicates whether the prerenderer can return its text frame without laying out the text.
@property (nonatomic, readonly) bool hasTextFrame;

/// Returns the text frame and makes its layout metrics available.
///
/// Reading this property on a mutable prerenderer creates the frame if necessary.
/// On a frozen prerenderer, read it only when `hasTextFrame` is true.
@property (nonatomic, readonly) STUTextFrame *textFrame;

// MARK: - Starting the rendering

/// Freezes the prerenderer and renders synchronously on the calling thread.
///
/// Call only while `isFrozen` is false. When the method returns, the layout metrics
/// are available. The text frame is available unless `releasesTextFrameAfterRendering` is true.
- (void)render;

/// Freezes the prerenderer and schedules rendering on the default global queue.
///
/// Call only while `isFrozen` is false. This is equivalent to `[self renderAsyncOnQueue:nil]`.
- (void)renderAsync;

/// Schedules preparation on the supplied queue, or the default global queue if nil.
///
/// Call only while `isFrozen` is false. This call freezes the prerenderer before returning.
/// You can pass it to an asynchronous label immediately. The label can receive the image later.
- (void)renderAsyncOnQueue:(nullable dispatch_queue_t)queue;

/// Freezes the prerenderer and lets a custom scheduler dispatch the rendering task.
///
/// Call only while `isFrozen` is false. Empty text completes synchronously without a task.
/// If the scheduler receives a task, run it exactly once even if the request is cancelled.
- (void)renderUsingScheduler:(STU_NOESCAPE STULabelRenderTaskSchedulerBlock)scheduler;

@end

STU_ASSUME_NONNULL_AND_STRONG_END
