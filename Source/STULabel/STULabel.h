// Copyright 2017–2018 Stephan Tolksdorf

#import "NSLayoutAnchor+STULabelSpacing.h"
#import "STULabelLayer.h"
#import "STULabelOverlayStyle.h"

@protocol STULabelDelegate;

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

/// A label view with a @c STULabelLayer layer.
///
/// @note
/// @c encodeWithCoder: (@c encode(with:)) only calls the superclass method and doesn't encode
/// any of the @c STULabel properties itself. If you need to persist more state, you could e.g.
/// subclass @c STULabel and overwrite @c encodeWithCoder: and @c initWithCoder:.
STU_EXPORT
@interface STULabel : UIView <STULabelLayerDelegate, UIContentSizeCategoryAdjusting>

@property (nonatomic, readonly) STULabelLayer *layer;

@property (nonatomic, weak, nullable) id<STULabelDelegate> delegate;

/// Default value: false
@property (nonatomic) bool displaysAsynchronously;

/// Adopts the prerenderer's background as a static UIColor, replacing the view's previous background.
/// Assign a dynamic UIColor to backgroundColor afterward if the background should adapt to traits.
- (void)configureWithPrerenderer:(nonnull STULabelPrerenderer *)prerenderer;

/// The attributed string that should be displayed in the label.
///
/// Setting the @c attributedText also sets the values of the @c text, @c font, @c textColor and
/// @c textAlignment properties. The values of the @c font, @c textColor and
/// @c textAlignment properties are set to the corresponding attribute values of the first character
/// in the string.
///
/// The label uses the preferred @c UIFontTextStyleBody font resolved for @c self.traitCollection
/// and @c UIColor.labelColor for ranges in the attributed string that have no font or foreground
/// color attribute. Consumer-provided fonts are preserved.
@property (nonatomic, copy, null_resettable) NSAttributedString *attributedText;

@property (nonatomic, copy, null_resettable) NSString *text;

/// The default value is the preferred @c UIFontTextStyleBody font resolved for
/// @c self.traitCollection.
///
/// When automatic adjustment is disabled, a trait change preserves the effective implicit font of
/// existing text. Assigning replacement text resolves a new implicit default for the current traits.
/// A font explicitly assigned by the consumer persists across both operations.
@property (nonatomic, null_resettable) UIFont *font;

@property (nonatomic, null_resettable) UIColor *textColor;

@property (nonatomic) NSTextAlignment textAlignment;

/// The alignment of text paragraphs whose implicit or explicit @c NSTextAlignment is @c .natural
/// or @c .justified.
///
/// Default value: @c .leading
@property (nonatomic) STULabelDefaultTextAlignment defaultTextAlignment;

/// The @c STUShapedString instance used by the label for layout and rendering purposes.
///
/// If necessary, the label lazily constructs the @c STUShapedString from @c self.attributedText
/// (with the default base writing direction corresponding to
/// @c self.effectiveUserInterfaceLayoutDirection).
///
/// If the attributed text is null, the getter returns an empty shaped string.
///
/// Since text shaping can be a relatively expensive operation, creating the shaped string in
/// advance on a background thread, e.g. from a collection view prefetch handler, and then
/// setting the label's @c shapedText instead of the @c attributedText can be an effective
/// optimization. (If you know the layout width of the label in advance, you could alternatively
/// use a @c STULabelPrerenderer to reduce the work on the main-thread even further.)
@property (nonatomic, null_resettable) STUShapedString *shapedText;

/// Default value: @c .top
@property (nonatomic) STULabelVerticalAlignment verticalAlignment;

/// Default value: @c .zero
@property (nonatomic) UIEdgeInsets contentInsets;

/// Default value: @c .zero
@property (nonatomic) STUDirectionalEdgeInsets directionalContentInsets;

/// Default value: false
@property (nonatomic) bool clipsContentToBounds;

/// Tracks the view frame without the content insets.
@property (readonly, nonnull) UILayoutGuide *contentLayoutGuide;

/// Indicates whether the label updates fonts when its preferred content size category or
/// legibility weight (Bold Text) changes.
///
/// The default value is false.
///
/// Enabling this property adjusts the current font and the fonts in @c attributedText immediately.
/// Subsequent assignments preserve explicit fonts until the category or legibility weight changes.
/// Use fonts compatible with the label's current traits when assigning new content.
///
/// The label can adjust preferred fonts and fonts created using @c UIFontMetrics.
/// The default label font uses @c UIFontTextStyleBody and will be scaled.
///
/// Since font changes usually require changes to the label size, the automatic font adjustment
/// by the label is only really practical when using Auto Layout.
///
@property (nonatomic) BOOL adjustsFontForContentSizeCategory;

/// Applies the text frame options while preserving the label's @c defaultTextAlignment.
/// Pass nil to restore the default label options.
- (void)setTextFrameOptions:(nullable STUTextFrameOptions *)options;

@property (nonatomic) STUTextLayoutMode textLayoutMode;

/// The maximum number of lines.
///
/// A value of 0 means that there is no maximum.
/// Default value: 1
@property (nonatomic) NSInteger maximumNumberOfLines;

/// Default value: @c .end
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
/// Default value: @c nil
@property (nonatomic, copy, nullable) NSAttributedString *truncationToken;

/// Default value: @c nil
@property (nonatomic, nullable) STUTruncationRangeAdjuster truncationRangeAdjuster;

/// Default value: 1
@property (nonatomic) CGFloat minimumTextScaleFactor;

/// Default value: 1/128.0 (May change in the future.)
@property (nonatomic) CGFloat textScaleFactorStepSize;

/// Default value: @c .alignFirstBaseline
@property (nonatomic) STUBaselineAdjustment textScalingBaselineAdjustment;

/// Default value: @c nil
@property (nonatomic, nullable) STULastHyphenationLocationInRangeFinder lastHyphenationLocationInRangeFinder;

@property (nonatomic, getter=isHighlighted) BOOL highlighted;

@property (nonatomic, nullable) STUTextHighlightStyle *highlightStyle;

@property (nonatomic) STUTextRange highlightRange;

- (void)setHighlightRange:(NSRange)range type:(STUTextRangeType)rangeType;

@property (nonatomic, getter=isEnabled) BOOL enabled;

/// Default value: `[UIColor.labelColor colorWithProminence:UIColorProminenceSecondary]`.
@property (nonatomic, nullable) UIColor *disabledTextColor;

/// Default value: `[UIColor.linkColor colorWithProminence:UIColorProminenceSecondary]`.
/// Assigning @c nil makes a disabled label fall back to its effective tint or regular link color.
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

/// Default value: @c .textLayoutBoundsPlusInsets
@property (nonatomic) STULabelDrawingBounds drawingBlockImageBounds;

/// Default value: false
@property (nonatomic) bool neverUsesGrayscaleBitmapFormat;

/// Default value: false
@property (nonatomic) bool neverUsesExtendedRGBBitmapFormat;

/// Default value: false
@property (nonatomic) bool releasesShapedStringAfterRendering;

/// Default value: false
@property (nonatomic) bool releasesTextFrameAfterRendering;

/// An array with @c STUTextLink objects for every link contained in the label's truncated text.
///
/// This property is a proxy for @c self.layer.links.
///
/// You can track links across text layout changes with the help of a @c STULabelLinkObserver.
@property (nonatomic, readonly) STUTextLinkArray *links;

@property (nonatomic, readonly, nullable) STUTextLink *activeLink;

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
/// Equivalent to @c self.dragInteraction.enabled, except getting or setting this property doesn't
/// trigger the lazy creation of the @c UIDragInteraction instance unless necessary.
/// Has no effect if @c UIDragInteraction is not available.
@property (nonatomic) bool dragInteractionEnabled;

/// The lazily created @c UIDragInteraction instance used by the label.
@property (nonatomic, readonly) UIDragInteraction *dragInteraction API_UNAVAILABLE(tvos);

/// The lazily created @c UIContextMenuInteraction instance used by the label for links.
@property (nonatomic, readonly) UIContextMenuInteraction *contextMenuInteraction API_UNAVAILABLE(tvos);

/// A Boolean value that indicates whether the label's displayed text is selectable.
///
/// When set to @c true, the label installs its non-editable @c UITextInteraction. The default
/// value is @c false.
@property (nonatomic, getter=isSelectable) BOOL selectable NS_SWIFT_NAME(isSelectable);

- (CGSize)sizeThatFits:(CGSize)size;

@property (nonatomic, readonly) STULabelLayoutInfo layoutInfo;

@property (nonatomic, readonly) CGSize intrinsicContentSize;

/// Indicates whether the label has an intrinsic content width.
///
/// The default value is true.
///
/// When this property is false, the label returns @c UIViewNoIntrinsicMetric as the
/// @c width value of the @c intrinsicContentSize.
///
/// You can set this property to false when the view's width is entirely determined by external
/// constraints, e.g. when the label's sides are pinned to the edges of a
/// @c UITableViewCell.contentView. This will improve the performance of @c intrinsicContentSize
/// for multi-line labels.
@property (nonatomic) bool hasIntrinsicContentWidth;

@property (nonatomic, readonly) NSLayoutYAxisAnchor *firstBaselineAnchor;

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
/// @param defaultStyle The current value of @c label.activeLinkOverlayStyle.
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
/// @return The context menu configuration, or @c nil to prevent the menu from being displayed.
- (nullable UIContextMenuConfiguration *)label:(STULabel *)label
               contextMenuConfigurationForLink:(STUTextLink *)link
                                    atLocation:(CGPoint)location
    NS_SWIFT_NAME(label(_:contextMenuConfigurationForLink:at:)) API_UNAVAILABLE(tvos);

/// Asks the delegate whether the label should be displayed asynchronously.
///
/// The proposed value is usually the current value of @c label.displaysAsynchronously,
/// but it may be @c false even when @c label.displaysAsynchronously is @c true if the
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

/// Asks the delegate for the background color for the @c UITargetedDragPreview for the specified
/// @c UIDragItem.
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
/// @c STULabelLinkObserver is e.g. useful for updating an overlay view when a label's size changes
/// due to a device rotation.
///
/// @note
///  The label or link will not keep strong references to a @c STULabelLinkObserver instance.
///  You need to keep the @c STULabelLinkObserver instance alive yourself by keeping a strong
///  reference to the instance for as long as you need it.
@interface STULabelLinkObserver : NSObject

- (instancetype)initWithLabel:(STULabel *)label
                         link:(STUTextLink *)link
                     observer:(nullable STULabelLinkObserverBlock)observerBlock NS_DESIGNATED_INITIALIZER;

/// A weak reference to the label for which this observer was created.
@property (nonatomic, readonly, weak, nullable) STULabel *label;

/// The current form of the link, which may be null if the link is currently not contained in the
/// label's truncated text.
@property (nonatomic, readonly, nullable) STUTextLink *link;

/// The most recent non-null value of the @c link property.
@property (nonatomic, readonly) STUTextLink *mostRecentNonNullLink;

/// This method is called when the @c link property changed.
///
/// The default implementation calls the @c observer block that was passed to the
/// initializer, except if the block is null.
///
/// If you override this method in a subclass, you don't need to call the superclass implementation.
- (void)linkDidChangeFrom:(nullable STUTextLink *)oldValue to:(nullable STUTextLink *)newValue;

- (instancetype)init NS_UNAVAILABLE;

@end

STU_ASSUME_NONNULL_AND_STRONG_END
