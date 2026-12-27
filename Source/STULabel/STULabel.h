// Copyright 2017–2018 Stephan Tolksdorf

#import "NSLayoutAnchor+STULabelSpacing.h"
#import "STULabelLayer.h"
#import "STULabelOverlayStyle.h"

@protocol STULabelDelegate;

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

/// A UIKit view that displays attributed text using an `STULabelLayer`.
///
/// Use the view for Auto Layout, interactive links and read-only selection.
/// For scrolling cells, prepare content with a prerenderer and pass it to `configure(with:)`.
///
/// > Note: `encodeWithCoder:` (`encode(with:)`) encodes only the superclass state.
/// > To persist additional properties, subclass the label and override `encodeWithCoder:`
/// > and `initWithCoder:`.
STU_EXPORT
@interface STULabel : UIView <STULabelLayerDelegate, UIContentSizeCategoryAdjusting>

@property (nonatomic, readonly) STULabelLayer *layer;

/// The object that handles links and receives display and layout callbacks.
@property (nonatomic, weak, nullable) id<STULabelDelegate> delegate;

/// A Boolean value that enables asynchronous display. The default is `false`.
///
/// Set this before configuring the label with a prerenderer. An asynchronous label
/// requires a frozen prerenderer even if the text has already been measured.
@property (nonatomic) bool displaysAsynchronously;

/// Configures the label with prepared text, reusing compatible layout and drawing work.
///
/// If `displaysAsynchronously` is true, call a render method on the prerenderer first.
/// Rendering may still be in progress. A synchronous label can also accept a measured layout
/// without a render call.
///
/// Adopts the prerenderer's background as a static UIColor, replacing the view's previous background.
/// Assign a dynamic UIColor to backgroundColor afterward if the background should adapt to traits.
- (void)configureWithPrerenderer:(nonnull STULabelPrerenderer *)prerenderer;

/// The attributed string that should be displayed in the label.
///
/// Setting the `attributedText` also sets the values of the `text`, `font`, `textColor` and
/// `textAlignment` properties. The values of the `font`, `textColor` and
/// `textAlignment` properties are set to the corresponding attribute values of the first character
/// in the string.
///
/// The label uses the preferred `UIFontTextStyleBody` font resolved for `self.traitCollection`
/// and `UIColor.labelColor` for ranges in the attributed string that have no font or foreground
/// color attribute. Consumer-provided fonts are preserved.
@property (nonatomic, copy, null_resettable) NSAttributedString *attributedText;

/// The plain text to display. Use `attributedText` to style individual ranges.
@property (nonatomic, copy, null_resettable) NSString *text;

/// The default value is the preferred `UIFontTextStyleBody` font resolved for
/// `self.traitCollection`.
///
/// When automatic adjustment is disabled, a trait change preserves the effective implicit font of
/// existing text. Assigning replacement text resolves a new implicit default for the current traits.
/// A font explicitly assigned by the consumer persists across both operations.
@property (nonatomic, null_resettable) UIFont *font;

/// The foreground color used for plain text.
@property (nonatomic, null_resettable) UIColor *textColor;

/// The horizontal alignment of the text.
@property (nonatomic) NSTextAlignment textAlignment;

/// The alignment of text paragraphs whose implicit or explicit `NSTextAlignment` is `.natural`
/// or `.justified`.
///
/// Default value: `.leading`
@property (nonatomic) STULabelDefaultTextAlignment defaultTextAlignment;

/// The `STUShapedString` instance used by the label for layout and rendering purposes.
///
/// If necessary, the label lazily constructs the `STUShapedString` from `self.attributedText`
/// (with the default base writing direction corresponding to
/// `self.effectiveUserInterfaceLayoutDirection`).
///
/// If the attributed text is null, the getter returns an empty shaped string.
///
/// Since text shaping can be a relatively expensive operation, creating the shaped string in
/// advance on a background thread, e.g. from a collection view prefetch handler, and then
/// setting the label's `shapedText` instead of the `attributedText` can be an effective
/// optimization. (If you know the layout width of the label in advance, you could alternatively
/// use a `STULabelPrerenderer` to reduce the work on the main-thread even further.)
@property (nonatomic, null_resettable) STUShapedString *shapedText;

/// The vertical placement of text inside the content insets. The default is `.top`.
@property (nonatomic) STULabelVerticalAlignment verticalAlignment;

/// The padding around the text in points. The default is `.zero`.
@property (nonatomic) UIEdgeInsets contentInsets;

/// The padding using leading and trailing edges. The default is `.zero`.
@property (nonatomic) STUDirectionalEdgeInsets directionalContentInsets;

/// Whether to clip glyphs and decorations to the label bounds. The default is `false`.
@property (nonatomic) bool clipsContentToBounds;

/// Tracks the view frame without the content insets.
@property (readonly, nonnull) UILayoutGuide *contentLayoutGuide;

/// Indicates whether the label updates fonts when its preferred content size category or
/// legibility weight (Bold Text) changes.
///
/// The default value is false.
///
/// Enabling this property adjusts the current font and the fonts in `attributedText` immediately.
/// Subsequent assignments preserve explicit fonts until the category or legibility weight changes.
/// Use fonts compatible with the label's current traits when assigning new content.
///
/// The label can adjust preferred fonts and fonts created using `UIFontMetrics`.
/// The default label font uses `UIFontTextStyleBody` and will be scaled.
///
/// Since font changes usually require changes to the label size, the automatic font adjustment
/// by the label is only really practical when using Auto Layout.
///
@property (nonatomic) BOOL adjustsFontForContentSizeCategory;

/// Applies the text frame options while preserving the label's `defaultTextAlignment`.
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

@property (nonatomic, getter=isHighlighted) BOOL highlighted;

@property (nonatomic, nullable) STUTextHighlightStyle *highlightStyle;

@property (nonatomic) STUTextRange highlightRange;

- (void)setHighlightRange:(NSRange)range type:(STUTextRangeType)rangeType;

@property (nonatomic, getter=isEnabled) BOOL enabled;

/// Default value: `[UIColor.labelColor colorWithProminence:UIColorProminenceSecondary]`.
@property (nonatomic, nullable) UIColor *disabledTextColor;

/// Default value: `[UIColor.linkColor colorWithProminence:UIColorProminenceSecondary]`.
/// Assigning `nil` makes a disabled label fall back to its effective tint or regular link color.
@property (nonatomic, nullable) UIColor *disabledLinkColor;

/// Runs with the label's complete target trait collection, including during async and tiled drawing.
/// The label observes standard appearance, content-size, direction, display, and size-class traits.
/// For additional traits used by custom drawing or dynamic colors, register with UIKit and call
/// setNeedsDisplay when they change. Worker-thread trait reads are not automatically tracked.
/// For example, in Swift:
///
///     label.registerForTraitChanges([MyDrawingTrait.self]) { (label: STULabel, _) in
///       label.setNeedsDisplay()
///     }
@property (nonatomic, nullable) STULabelDrawingBlock drawingBlock;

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

/// An array with `STUTextLink` objects for every link contained in the label's truncated text.
///
/// This property is a proxy for `self.layer.links`.
///
/// You can track links across text layout changes with the help of a `STULabelLinkObserver`.
@property (nonatomic, readonly) STUTextLinkArray *links;

/// The link currently tracking a touch, if any.
@property (nonatomic, readonly, nullable) STUTextLink *activeLink;

/// The appearance of the overlay drawn over an active link.
@property (nonatomic, nullable) STULabelOverlayStyle *activeLinkOverlayStyle;

/// The touchable area of each link in the label view is extended by this radius.
///
/// When a touch falls into the extended area of multiple links, the link closest to the touch will
/// be considered touched. (If multiple links are equally close, one is selected in an unspecified
/// way.)
///
/// The default value currently is 10.
@property (nonatomic) CGFloat linkTouchAreaExtensionRadius;

/// Indicates whether drag interaction is enabled for this label.
/// Equivalent to `self.dragInteraction.enabled`, except getting or setting this property doesn't
/// trigger the lazy creation of the `UIDragInteraction` instance unless necessary.
/// Has no effect if `UIDragInteraction` is not available.
@property (nonatomic) bool dragInteractionEnabled;

/// The lazily created `UIDragInteraction` instance used by the label.
@property (nonatomic, readonly) UIDragInteraction *dragInteraction API_UNAVAILABLE(tvos);

/// The lazily created `UIContextMenuInteraction` instance used by the label for links.
@property (nonatomic, readonly) UIContextMenuInteraction *contextMenuInteraction API_UNAVAILABLE(tvos);

/// A Boolean value that indicates whether the label's displayed text is selectable.
///
/// When set to `true`, the label installs its non-editable `UITextInteraction`. The default
/// value is `false`.
@property (nonatomic, getter=isSelectable) BOOL selectable NS_SWIFT_NAME(isSelectable);

/// Returns a size that fits the given space using the current scaling and truncation settings.
- (CGSize)sizeThatFits:(CGSize)size;

/// The layout bounds, baselines and scale of the current text.
@property (nonatomic, readonly) STULabelLayoutInfo layoutInfo;

@property (nonatomic, readonly) CGSize intrinsicContentSize;

/// Indicates whether the label has an intrinsic content width.
///
/// The default value is true.
///
/// When this property is false, the label returns `UIViewNoIntrinsicMetric` as the
/// `width` value of the `intrinsicContentSize`.
///
/// You can set this property to false when the view's width is entirely determined by external
/// constraints, e.g. when the label's sides are pinned to the edges of a
/// `UITableViewCell.contentView`. This will improve the performance of `intrinsicContentSize`
/// for multi-line labels.
@property (nonatomic) bool hasIntrinsicContentWidth;

/// The Auto Layout anchor for the baseline of the first line.
@property (nonatomic, readonly) NSLayoutYAxisAnchor *firstBaselineAnchor;

/// The Auto Layout anchor for the baseline of the last line.
@property (nonatomic, readonly) NSLayoutYAxisAnchor *lastBaselineAnchor;

@property (nonatomic, readonly) STUTextFrame *textFrame NS_REFINED_FOR_SWIFT;
// var textFrame: STUTextFrameWithOrigin

@property (nonatomic, readonly) CGPoint textFrameOrigin NS_REFINED_FOR_SWIFT;

@property (nonatomic) bool accessibilityElementRepresentsUntruncatedText;

@property (nonatomic) size_t accessibilityElementParagraphSeparationCharacterThreshold;

@property (nonatomic) bool accessibilityElementSeparatesLinkElements;

@property (nonatomic, readonly) STUTextFrameAccessibilityElement *accessibilityElement;

/// Returns `[self.accessibilityElement]`
@property (nonatomic, readonly) NSArray *accessibilityElements;

@end

#if TARGET_OS_IOS
@interface STULabel () <UIDragInteractionDelegate, UIContextMenuInteractionDelegate>

/// Creates a targeted preview for a link, suitable for use with custom drag and context menu interactions.
/// @param link The link to create a targeted preview for.
/// @param dragItem The drag item
- (nullable UITargetedDragPreview *)targetedPreviewForLink:(STUTextLink *)link dragItem:(nullable UIDragItem *)dragItem;

@end
#endif

NS_SWIFT_UI_ACTOR
@protocol STULabelDelegate <NSObject>
@optional

/// Asks the delegate for the overlay style that should be used for the specified link.
/// @param label The label view.
/// @param link The active link.
/// @param defaultStyle The current value of `label.activeLinkOverlayStyle`.
- (nullable STULabelOverlayStyle *)label:(STULabel *)label
               overlayStyleForActiveLink:(STUTextLink *)link
                             withDefault:(nullable STULabelOverlayStyle *)defaultStyle;

/// Tells the delegate that the specified link was tapped.
/// @param label The label view.
/// @param link The tapped link.
/// @param point The location of the touch in the local coordinate system of the label view.
- (void)label:(STULabel *)label link:(STUTextLink *)link wasTappedAtPoint:(CGPoint)point;

/// Asks the delegate for the context menu configuration for the specified link.
///
/// The label preserves an existing text selection. Otherwise it temporarily selects the
/// selectable part of the link until the menu ends or the selection changes.
/// If the displayed text frame was released and a new layout is pending, the delegate still
/// receives the visible link, but the label omits the text preview and temporary selection.
///
/// @param label The label view.
/// @param link The touched link.
/// @param location The location of the interaction in the local coordinate system of the label.
/// @return The context menu configuration, or `nil` to prevent the menu from being displayed.
- (nullable UIContextMenuConfiguration *)label:(STULabel *)label
               contextMenuConfigurationForLink:(STUTextLink *)link
                                    atLocation:(CGPoint)location
    NS_SWIFT_NAME(label(_:contextMenuConfigurationForLink:at:)) API_UNAVAILABLE(tvos);

/// Asks the delegate whether the label should be displayed asynchronously.
///
/// The proposed value is usually the current value of `label.displaysAsynchronously`,
/// but it may be `false` even when `label.displaysAsynchronously` is `true` if the
/// label implementation has determined that synchronous drawing may on this occasion be preferable
/// to avoid visible flickering.
- (bool)label:(STULabel *)label shouldDisplayAsynchronouslyWithProposedValue:(bool)proposedValued;

/// Tell the delegate that the label displayed text in the specified bounds.
/// @param label The label view.
/// @param flags Flags indicating various properties of the displayed text.
/// @param contentBounds
///  The bounds of the displayed text in the local coordinate system of the label view.
- (void)label:(STULabel *)label
    didDisplayTextWithFlags:(STUTextFrameFlags)flags
                     inRect:(CGRect)contentBounds NS_SWIFT_NAME(label(_:didDisplayTextWithFlags:in:));

/// Tells the delegate that the displayed text moved to the specified bounds.
///
/// This delegate method is only called when the label's bounds change in a way that doesn't
/// invalidate the text layout except for the relative position of the text within the label
/// and only when the label was already displaying the text before the change.
/// @param label The label view.
/// @param contentBounds
///  The new bounds of the displayed text in the local coordinate system of the label view.
- (void)label:(STULabel *)label didMoveDisplayedTextToRect:(CGRect)contentBounds;

/// Tells the delegate that the text layout was invalidated.
- (void)labelTextLayoutWasInvalidated:(STULabel *)label;

- (bool)label:(STULabel *)label link:(STUTextLink *)link canBeDraggedFromPoint:(CGPoint)point API_UNAVAILABLE(tvos);

/// Asks the delegate for the drag item for the specified link.
- (nullable UIDragItem *)label:(STULabel *)label
               dragItemForLink:(STUTextLink *)link NS_SWIFT_NAME(label(_:dragItemForLink:)) API_UNAVAILABLE(tvos);

/// Asks the delegate for the background color for the `UITargetedDragPreview` for the specified
/// `UIDragItem`.
- (nullable UIColor *)label:(STULabel *)label
    backgroundColorForTargetedPreviewOfDragItem:(UIDragItem *)dragItem
                                    withDefault:(nullable UIColor *)defaultColor
    NS_SWIFT_NAME(label(_:backgroundColorForTargetedPreviewOfDragItem:withDefault:)) API_UNAVAILABLE(tvos);
@end

typedef void (^STULabelLinkObserverBlock)(STULabel *__nullable label,
                                          STUTextLink *__nullable oldLink,
                                          STUTextLink *__nullable newLink) NS_SWIFT_NAME(STULabelLinkObserver.Function);

/// Provides a way to track a link across text layout changes.
///
/// `STULabelLinkObserver` is e.g. useful for updating an overlay view when a label's size changes
/// due to a device rotation.
///
/// > Note: The label or link will not keep strong references to a `STULabelLinkObserver` instance.
/// > You need to keep the `STULabelLinkObserver` instance alive yourself by keeping a strong
/// > reference to the instance for as long as you need it.
@interface STULabelLinkObserver : NSObject

- (instancetype)initWithLabel:(STULabel *)label
                         link:(STUTextLink *)link
                     observer:(nullable STULabelLinkObserverBlock)observerBlock NS_DESIGNATED_INITIALIZER;

/// A weak reference to the label for which this observer was created.
@property (nonatomic, readonly, weak, nullable) STULabel *label;

/// The current form of the link, which may be null if the link is currently not contained in the
/// label's truncated text.
@property (nonatomic, readonly, nullable) STUTextLink *link;

/// The most recent non-null value of the `link` property.
@property (nonatomic, readonly) STUTextLink *mostRecentNonNullLink;

/// This method is called when the `link` property changed.
///
/// The default implementation calls the `observer` block that was passed to the
/// initializer, except if the block is null.
///
/// If you override this method in a subclass, you don't need to call the superclass implementation.
- (void)linkDidChangeFrom:(nullable STUTextLink *)oldValue to:(nullable STUTextLink *)newValue;

- (instancetype)init NS_UNAVAILABLE;

@end

STU_ASSUME_NONNULL_AND_STRONG_END
