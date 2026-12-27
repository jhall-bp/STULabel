// Copyright 2016–2018 Stephan Tolksdorf

#import "STULabelPrerenderer.h"
#import "STULayerWithNullDefaultActions.h"
#import "STUTextFrameAccessibilityElement.h"

#import <UIKit/UIKit.h>

@protocol STULabelLayerDelegate;

/// A Core Animation layer that lays out and draws attributed text.
///
/// Use this layer only on the main thread. Keep `renderingTraitCollection` up to date
/// when using it outside an `STULabel` view.
///
/// > Note: `encodeWithCoder:` (`encode(with:)`) encodes only the superclass state.
STU_EXPORT
@interface STULabelLayer : STULayerWithNullDefaultActions

/// The object that receives layer layout and display callbacks.
@property (nonatomic, weak, nullable) NSObject<STULabelLayerDelegate> *labelLayerDelegate;

/// A Boolean value that enables asynchronous display. The default is `false`.
///
/// Set this before configuring the layer. An asynchronous layer requires a frozen prerenderer.
@property (nonatomic) bool displaysAsynchronously;

/// The traits used for rendering, including resolving semantic colors.
///
/// A `STULabel` automatically keeps this property synchronized with its trait collection.
/// Code that uses an `STULabelLayer` directly must update this property when the layer's
/// rendering environment changes.
///
/// The initial value is `UITraitCollection.currentTraitCollection`.
@property (nonatomic, copy, nonnull) UITraitCollection *renderingTraitCollection;

/// Configures the layer with prepared text, reusing compatible layout and drawing work.
///
/// If `displaysAsynchronously` is true, the prerenderer must already be frozen by a render call.
/// The layer can receive an in-progress result when it finishes. Keep `renderingTraitCollection`
/// in sync with the target environment so the layer can reuse the image.
- (void)configureWithPrerenderer:(nonnull STULabelPrerenderer *)prerenderer;

/// The attributed string that should be displayed in the label.
///
/// Setting the `attributedText` also sets the values of the `text`, `font`, `textColor` and
/// `textAlignment` properties. The values of the `font`, `textColor` and
/// `textAlignment` properties are set to the corresponding attribute values of the first character
/// in the string.
///
/// The label uses the preferred `UIFontTextStyleBody` font resolved for
/// `self.renderingTraitCollection` and `UIColor.labelColor` for ranges in the attributed string
/// that have no font or foreground color attribute. Consumer-provided fonts are preserved.
@property (nonatomic, copy, null_resettable) NSAttributedString *attributedText;

/// The plain text to display. Use `attributedText` to style individual ranges.
@property (nonatomic, copy, null_resettable) NSString *text;

/// The default value is the preferred `UIFontTextStyleBody` font resolved for
/// `self.renderingTraitCollection`.
///
/// Changing `renderingTraitCollection` preserves the effective implicit font of existing text.
/// Assigning replacement text resolves a new implicit default for the current traits. A font
/// explicitly assigned by the consumer persists across both operations.
@property (nonatomic, strong, null_resettable) UIFont *font;

/// The foreground color used for plain text.
@property (nonatomic, strong, null_resettable) UIColor *textColor;

/// The horizontal alignment of the text.
@property (nonatomic) NSTextAlignment textAlignment;

/// The alignment of text paragraphs whose implicit or explicit `NSTextAlignment` is `.natural`
/// or `.justified`.
///
/// Default value: `.leading`
@property (nonatomic) STULabelDefaultTextAlignment defaultTextAlignment;

/// This value is used for interpreting the `defaultTextAlignment` modes `.leading` and
/// `.trailing`.
/// It is also used as the `defaultBaseWritingDirection` when the `STULabelLayer` constructs a
/// `STUShapedString`.
///
/// The initial value of this property is `UIApplication.shared.userInterfaceLayoutDirection`.
///
/// If the `STULabelLayer` is owned by a `STULabel`, the label view automatically sets the layer's
/// `userInterfaceLayoutDirection` to the value of the view's
/// `effectiveUserInterfaceLayoutDirection` and updates the value when the view's
/// `semanticContentAttribute` or `traitCollection` change.
@property (nonatomic) UIUserInterfaceLayoutDirection userInterfaceLayoutDirection;

/// The `STUShapedString` instance used by the label for layout and rendering purposes.
///
/// If necessary, the label lazily constructs the `STUShapedString` from `self.attributedText`
/// (with the default base writing direction corresponding to `self.userInterfaceLayoutDirection`).
///
/// If the attributed text is null, the getter returns an empty shaped string.
///
/// Since text shaping can be a relatively expensive operation, creating the shaped string in
/// advance on a background thread, e.g. from a collection view prefetch handler, and then
/// setting the label's `shapedText` instead of the `attributedText` can be an effective
/// optimization. (If you know the layout width of the label in advance, you could alternatively
/// use a `STULabelPrerenderer` to reduce the work on the main-thread even further.)
@property (nonatomic, strong, null_resettable) STUShapedString *shapedText;

/// The vertical placement of text inside the content insets. The default is `.top`.
@property (nonatomic) STULabelVerticalAlignment verticalAlignment;

/// The padding around the text in points. The default is `.zero`.
@property (nonatomic) UIEdgeInsets contentInsets;

/// The padding using leading and trailing edges. The default is `.zero`.
@property (nonatomic) STUDirectionalEdgeInsets directionalContentInsets;

/// Whether to clip glyphs and decorations to the label bounds. The default is `false`.
@property (nonatomic) bool clipsContentToBounds;

/// Applies the text frame options while preserving the layer's `defaultTextAlignment`.
/// Pass nil to restore the default label options.
- (void)setTextFrameOptions:(nullable STUTextFrameOptions *)options;

/// The rules for line height and baseline placement. The default is `.default`.
@property (nonatomic) STUTextLayoutMode textLayoutMode;

/// The maximum number of lines.
///
/// A value of 0 means that there is no maximum.
/// Default value: 1
@property (nonatomic) NSInteger maximumNumberOfLines;

/// How to truncate the last visible line. The default is `.end`.
@property (nonatomic) STULastLineTruncationMode lastLineTruncationMode;

/// If the label's last line is truncated, this string will be inserted into the text at the
/// point where the truncation starts.
///
/// If this string is nil or empty, an ellipsis '…' character will be used as the truncation token.
///
/// Any string attribute that is consistent over the full excised range from the original text
/// (ignoring any trailing whitespace) will be copied to the truncation token, without overwriting
/// any attribute already present in the token.
///
/// Default value: `nil`
@property (nonatomic, copy, nullable) NSAttributedString *truncationToken;

/// An optional callback that adjusts the range of text to remove during truncation.
@property (nonatomic, nullable) STUTruncationRangeAdjuster truncationRangeAdjuster;

/// The smallest scale to use when fitting text. The default of `1` disables shrinking.
@property (nonatomic) CGFloat minimumTextScaleFactor;

/// Default value: 1/128.0 (May change in the future.)
@property (nonatomic) CGFloat textScaleFactorStepSize;

/// Default value: `.alignFirstBaseline`
@property (nonatomic) STUBaselineAdjustment textScalingBaselineAdjustment;

/// Default value: `nil`
@property (nonatomic, nullable) STULastHyphenationLocationInRangeFinder lastHyphenationLocationInRangeFinder;

/// The background color displayed by the `STULabelLayer`.
@property (nonatomic, nullable) CGColorRef displayedBackgroundColor;

/// The `CALayer` background color, which may be null even though the background color of the
/// displayed content is `displayedBackgroundColor`.
///
/// The `STULabelLayer` will automatically set and clear this property to optimize rendering
/// performance.
STU_DISABLE_CLANG_WARNING("-Wproperty-attribute-mismatch")
@property (nonatomic, nullable)
    CGColorRef backgroundColor DEPRECATED_MSG_ATTRIBUTE("Use displayedBackgroundColor instead.");
STU_REENABLE_CLANG_WARNING

@property (nonatomic, getter=isHighlighted) bool highlighted;

@property (nonatomic, strong, nullable) STUTextHighlightStyle *highlightStyle;

@property (nonatomic) STUTextRange highlightRange;

- (void)setHighlightRange:(NSRange)range type:(STUTextRangeType)rangeType NS_SWIFT_NAME(setHighlightRange(_:type:));

/// Default value: true
@property (nonatomic) bool overrideColorsApplyToHighlightedText;

/// An optional color to use in place of the text's foreground colors.
@property (nonatomic, strong, nullable) UIColor *overrideTextColor;

@property (nonatomic, strong, nullable) UIColor *overrideLinkColor;

@property (nonatomic, strong, nullable) STULabelDrawingBlock drawingBlock;

@property (nonatomic) STULabelDrawingBlockColorOptions drawingBlockColorOptions;

/// Default value: `.textLayoutBoundsPlusInsets`
@property (nonatomic) STULabelDrawingBounds drawingBlockImageBounds;

/// Default value: false
@property (nonatomic) bool neverUsesGrayscaleBitmapFormat;

/// Default value: false
@property (nonatomic) bool neverUsesExtendedRGBBitmapFormat;

/// Whether to release the shaped string after rendering. The default is `false`.
@property (nonatomic) bool releasesShapedStringAfterRendering;

/// Whether to release the text frame after rendering when possible. The default is `false`.
@property (nonatomic) bool releasesTextFrameAfterRendering;

/// Returns a size that fits the given space using the current scaling and truncation settings.
- (CGSize)sizeThatFits:(CGSize)size;

/// The layout bounds, baselines and scale of the current text.
@property (nonatomic, readonly) STULabelLayoutInfo layoutInfo;

/// An array with `STUTextLink` objects for every link contained in the label's truncated text.
@property (nonatomic, readonly, nonnull) STUTextLinkArray *links;

@property (nonatomic, readonly, nonnull) STUTextFrame *textFrame NS_REFINED_FOR_SWIFT;
// var textFrame: STUTextFrameWithOrigin

@property (nonatomic, readonly) CGPoint textFrameOrigin NS_REFINED_FOR_SWIFT;

@property (copy, nonnull) NSString *contentsGravity STU_UNAVAILABLE(
    "Use verticalAlignment and textAlignment or  NSParagraphStyle.textAlignment instead.");

@property BOOL drawsAsynchronously STU_UNAVAILABLE("Use displaysAsynchronously instead.");

@end

@protocol STULabelLayerDelegate <NSObject>
@optional

/// The proposed value is usually the current value of `labelLayer.displaysAsynchronously`,
/// but it may be `false` even when `labelLayer.displaysAsynchronously` is `true` if the
/// label implementation has determined that synchronous drawing may on this occasion be preferable
/// to avoid visible flickering.
- (bool)labelLayer:(nonnull STULabelLayer *)labelLayer shouldDisplayAsynchronouslyWithProposedValue:(bool)proposedValue;

/// Tells the delegate that the label layer displayed text in the specified bounds.
/// @param labelLayer The label layer.
/// @param flags Flags indicating various properties of the displayed text.
/// @param contentBounds
///  The bounds of the displayed text in the local coordinate system of the label layer.
- (void)labelLayer:(nonnull STULabelLayer *)labelLayer
    didDisplayTextWithFlags:(STUTextFrameFlags)flags
                     inRect:(CGRect)contentBounds;

/// Tells the delegate that the displayed text moved to the specified bounds.
///
/// This delegate method is only called when the label's bounds change in a way that doesn't
/// invalidate the text layout except for the relative position of the text within the label
/// and only when the label was already displaying the text before the change.
///
/// @param labelLayer The label layer.
/// @param contentBounds
///  The new bounds of the displayed text in the local coordinate system of the label layer.
- (void)labelLayer:(nonnull STULabelLayer *)labelLayer didMoveDisplayedTextToRect:(CGRect)contentBounds;

- (void)labelLayerTextLayoutWasInvalidated:(nonnull STULabelLayer *)labelLayer;

- (void)labelLayer:(nonnull STULabelLayer *)labelLayer needsVisibleBoundsUpdates:(bool)needsVisibleBoundsUpdates;

@end
