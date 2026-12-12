// Copyright 2017–2018 Stephan Tolksdorf

#import "STULabel.h"
#import "STULabel+UITextInput-Internal.h"
#import "STULabelSwiftExtensions.h"

#import "Internal/DynamicTypeFontScaling.h"

#import "STULabelLayoutInfo-Internal.hpp"
#import "STUTextFrame-Unsafe.h"

#import "Internal/Color.hpp"
#import "Internal/LabelParameters.hpp"
#import "Internal/LabelRendering.hpp"
#import "Internal/Once.hpp"
#import "Internal/STULabelGhostingMaskLayer.h"
#import "Internal/STULabelLinkOverlayLayer.h"
#import "Internal/STULabelSubrangeView.h"

#import <objc/runtime.h>

#include <memory>
#include "Internal/DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h"

using namespace stu;
using namespace stu_label;

// The lower-level parts of the Auto Layout API are largely private, which makes the implementation
// of some Auto-Layout-related functionality here more complicated and a bit less efficient than it
// otherwise would be.

// MARK: - STULabelContentLayoutGuide

@interface STULabelContentLayoutGuide : UILayoutGuide
@end
@implementation STULabelContentLayoutGuide {
  NSLayoutConstraint *_leftConstraint;
  NSLayoutConstraint *_rightConstraint;
  NSLayoutConstraint *_topConstraint;
  NSLayoutConstraint *_bottomConstraint;
  UIEdgeInsets _contentInsets;
}

/// Also adds the guide to the label.
static void initContentLayoutGuide(STULabelContentLayoutGuide *self, STULabel *label)
{
  [label addLayoutGuide:self];
  self->_leftConstraint = [self.leftAnchor constraintEqualToAnchor:label.leftAnchor];
  self->_rightConstraint = [self.rightAnchor constraintEqualToAnchor:label.rightAnchor];
  self->_topConstraint = [self.topAnchor constraintEqualToAnchor:label.topAnchor];
  self->_bottomConstraint = [self.bottomAnchor constraintEqualToAnchor:label.bottomAnchor];
  self->_leftConstraint.identifier = @"contentInsets.left";
  self->_rightConstraint.identifier = @"contentInsets.right";
  self->_topConstraint.identifier = @"contentInsets.top";
  self->_bottomConstraint.identifier = @"contentInsets.bottom";
  [NSLayoutConstraint activateConstraints:@[
    self->_leftConstraint,
    self->_rightConstraint,
    self->_topConstraint,
    self->_bottomConstraint
  ]];
}

static void updateContentLayoutGuide(STULabelContentLayoutGuide *__unsafe_unretained self,
                                     const LabelParameters &params)
{
  const UIEdgeInsets &insets = params.edgeInsets();
  if (self->_contentInsets.left != insets.left) {
    self->_contentInsets.left = insets.left;
    self->_leftConstraint.constant = insets.left;
  }
  if (self->_contentInsets.right != insets.right) {
    self->_contentInsets.right = insets.right;
    self->_rightConstraint.constant = -insets.right;
  }
  if (self->_contentInsets.top != insets.top) {
    self->_contentInsets.top = insets.top;
    self->_topConstraint.constant = insets.top;
  }
  if (self->_contentInsets.bottom != insets.bottom) {
    self->_contentInsets.bottom = insets.bottom;
    self->_bottomConstraint.constant = -insets.bottom;
  }
}

@end

// MARK: - STULabelBaselinesLayoutGuide

@class STULabelBaselinesLayoutGuide;

static STULabelBaselinesLayoutGuide *baselinesLayoutGuide(STULabel *);

namespace stu_label {

struct SpacingConstraint;
static void removeLineHeightSpacingConstraintRef(STULabelBaselinesLayoutGuide *, const SpacingConstraint &);

struct FirstAndLastLineHeightInfo
{
  Float32 firstLineHeight;
  Float32 lastLineHeight;
  Float32 firstLineHeightAboveBaseline;
  Float32 lastLineHeightBelowBaseline;

  FirstAndLastLineHeightInfo() = default;

  /* implicit */ STU_INLINE
  FirstAndLastLineHeightInfo(const LabelTextFrameInfo &info)
      : firstLineHeight{info.firstLineHeight}, lastLineHeight{info.lastLineHeight},
        firstLineHeightAboveBaseline{info.firstLineHeightAboveBaseline},
        lastLineHeightBelowBaseline{info.lastLineHeightBelowBaseline}
  {}

  STU_INLINE
  friend bool operator==(const FirstAndLastLineHeightInfo&,
                         const FirstAndLastLineHeightInfo&) noexcept(false) = default;
};

struct alignas(8) SpacingConstraint
{
  enum class Item : UInt8
  {
    /// The left hand side of the constraint
    item1,
    /// The right hand side of the constraint
    item2
  };
  enum class Type : UInt8
  {
    /// item1.baseline == item2.baseline
    ///                   + multiplier*max(item1.lineHeight, item2.lineHeight)
    ///                   + offset
    lineHeightSpacing = 0,

    /// item1.baseline == item2.baseline
    ///                   + multiplier*(item1.heightAboveBaseline + item2.heightBelowBaseline)
    ///                   + offset
    defaultSpacingBelow = 1,

    /// item1.baseline == item2.baseline
    ///                   - multiplier*(item1.heightBelowBaseline + item2.heightAboveBaseline)
    ///                   - offset
    defaultSpacingAbove = 2
  };

  CGFloat spacing() const
  {
    if (type == Type::lineHeightSpacing) {
      return max(height1, height2) * multiplier + offset;
    } else {
      return (height1 + height2) * multiplier + offset;
    }
  }

  CGFloat layoutConstantForSpacing(CGFloat spacing, const DisplayScale &scale)
  {
    const CGFloat value = ceilToScale(spacing, scale);
    return type == Type::defaultSpacingAbove ? -value : value;
  }

  NSLayoutConstraint *__weak layoutConstraint;
  // If the layout constraint lives longer than a referenced STULabelBaselinesLayoutGuide,
  // STULabelBaselinesLayoutGuide's deinit will set the corresponding reference here to nil.
  STULabelBaselinesLayoutGuide *__unsafe_unretained layoutGuide1;
  STULabelBaselinesLayoutGuide *__unsafe_unretained layoutGuide2;
  Type type;
  STUFirstOrLastBaseline baseline1;
  STUFirstOrLastBaseline baseline2;
  CGFloat multiplier;
  CGFloat offset;
  Float32 height1;
  Float32 height2;

  ~SpacingConstraint()
  {
    if (layoutGuide1) {
      removeLineHeightSpacingConstraintRef(layoutGuide1, *this);
    }
    if (layoutGuide2) {
      removeLineHeightSpacingConstraintRef(layoutGuide2, *this);
    }
  }

  void setHeight(Item item, const FirstAndLastLineHeightInfo &info)
  {
    const STUFirstOrLastBaseline baseline = item == Item::item1 ? baseline1 : baseline2;
    Float32 h;
    if (type == Type::lineHeightSpacing) {
      h = baseline == STUFirstBaseline ? info.firstLineHeight : info.lastLineHeight;
    } else {
      if ((type == Type::defaultSpacingBelow) == (item == Item::item1)) {
        h = baseline == STUFirstBaseline ? info.firstLineHeightAboveBaseline
                                         : info.lastLineHeight - info.lastLineHeightBelowBaseline;
      } else {
        h = baseline == STULastBaseline ? info.lastLineHeightBelowBaseline
                                        : info.firstLineHeight - info.firstLineHeightAboveBaseline;
      }
    }
    if (item == Item::item1) {
      height1 = h;
    } else {
      height2 = h;
    }
  }
};

} // namespace stu_label

/// Is attached to the NSLayoutConstraint instance as an associated object.
@interface STULabelSpacingConstraint : NSObject {
@package
  stu_label::SpacingConstraint impl;
}
@end
@implementation STULabelSpacingConstraint
@end

namespace stu_label {

class SpacingConstraintRef
{
  UInt taggedPointer_;

public:
  SpacingConstraintRef(SpacingConstraint &constraint, SpacingConstraint::Item item)
      : taggedPointer_{reinterpret_cast<UInt>(&constraint) | static_cast<UInt>(item)}
  {
    static_assert(alignof(SpacingConstraint) >= 2);
  }

  SpacingConstraint &constraint() const { return *reinterpret_cast<SpacingConstraint *>(taggedPointer_ & ~UInt{1}); }

  SpacingConstraint::Item item() const { return static_cast<SpacingConstraint::Item>(taggedPointer_ & 1); }
};
} // namespace stu_label

/// The topAnchor is positioned at the Y-coordinate of the first baseline, and
/// the bottomAchor is positioned at the Y-coordinate of the last baseline.
@interface STULabelBaselinesLayoutGuide : UILayoutGuide
@end
@implementation STULabelBaselinesLayoutGuide {
  NSLayoutConstraint *_firstBaselineConstraint;
  NSLayoutConstraint *_lastBaselineConstraint;
  CGFloat _firstBaseline;
  CGFloat _lastBaseline;
  CGFloat _displayScale;
  FirstAndLastLineHeightInfo _lineHeightInfo;
  stu::Vector<SpacingConstraintRef, 3> _lineHeightConstraints;
}

- (void)dealloc
{
  for (auto &constraintRef : _lineHeightConstraints) {
    auto &constraint = constraintRef.constraint();
    if (constraintRef.item() == SpacingConstraint::Item::item1) {
      constraint.layoutGuide1 = nil;
    } else {
      constraint.layoutGuide2 = nil;
    }
  }
}

static void stu_label::removeLineHeightSpacingConstraintRef(STULabelBaselinesLayoutGuide *__unsafe_unretained self,
                                                            const SpacingConstraint &constraint)
{
  auto &constraints = self->_lineHeightConstraints;
  for (Int i = 0; i < constraints.count(); ++i) {
    if (&constraints[i].constraint() == &constraint) {
      constraints.removeRange({i, Count{1}});
      return;
    }
  }
}

static STULabel *__nullable owningSTULabel(STULabelBaselinesLayoutGuide *__unsafe_unretained self)
{
  UIView *const label = self.owningView;
  STU_CHECK_MSG([label isKindOfClass:STULabel.class],
                "STULabelBaselinesLayoutGuide must not be removed from its owning STULabel view");
  return static_cast<STULabel *>(label);
}

static NSLayoutYAxisAnchor *firstBaselineAnchor(STULabelBaselinesLayoutGuide *__unsafe_unretained self)
{
  NSLayoutYAxisAnchor *const anchor = self.topAnchor;
  if (!self->_firstBaselineConstraint) {
    STULabel *const label = owningSTULabel(self);
    self->_firstBaselineConstraint = [anchor constraintEqualToAnchor:label.topAnchor constant:self->_firstBaseline];
    self->_firstBaselineConstraint.identifier = @"firstBaseline";
    self->_firstBaselineConstraint.active = true;
    lastBaselineAnchor(self);
  }
  return anchor;
}

static NSLayoutYAxisAnchor *lastBaselineAnchor(STULabelBaselinesLayoutGuide *__unsafe_unretained self)
{
  NSLayoutYAxisAnchor *const anchor = self.bottomAnchor;
  if (!self->_lastBaselineConstraint) {
    STULabel *const label = owningSTULabel(self);
    self->_lastBaselineConstraint = [anchor constraintEqualToAnchor:label.topAnchor constant:self->_lastBaseline];
    self->_lastBaselineConstraint.identifier = @"lastBaseline";
    self->_lastBaselineConstraint.active = true;
    firstBaselineAnchor(self);
  }
  return anchor;
}

static CGFloat displayScale(const SpacingConstraint &constraint)
{
  return constraint.layoutGuide2   ? constraint.layoutGuide2->_displayScale
         : constraint.layoutGuide1 ? constraint.layoutGuide1->_displayScale
                                   : 0;
}

static void updateBaselinesLayoutGuide(STULabelBaselinesLayoutGuide *__unsafe_unretained self,
                                       CGFloat guideDisplayScale,
                                       const LabelTextFrameInfo &info,
                                       CGFloat textFrameOriginY,
                                       CGFloat boundsMinY)
{
  const CGFloat baselineOffset = textFrameOriginY - boundsMinY;
  const CGFloat firstBaseline = info.firstBaseline + baselineOffset;
  const CGFloat lastBaseline = info.lastBaseline + baselineOffset;
  if (self->_firstBaselineConstraint && self->_firstBaseline != firstBaseline) {
    self->_firstBaselineConstraint.constant = firstBaseline;
  }
  if (self->_lastBaselineConstraint && self->_lastBaseline != lastBaseline) {
    self->_lastBaselineConstraint.constant = lastBaseline;
  }
  const bool lineHeightConstraintsNeedUpdate =
      self->_lineHeightInfo != info || self->_displayScale != guideDisplayScale;
  self->_displayScale = guideDisplayScale;
  if (!self->_lineHeightConstraints.isEmpty() && lineHeightConstraintsNeedUpdate) {
    const FirstAndLastLineHeightInfo lineHeightInfo{info};
    for (SpacingConstraintRef &cr : self->_lineHeightConstraints) {
      SpacingConstraint &c = cr.constraint();
      c.setHeight(cr.item(), lineHeightInfo);
      const DisplayScale scale = DisplayScale::createOrIfInvalidUseOne(displayScale(c));
      c.layoutConstraint.constant = c.layoutConstantForSpacing(c.spacing(), scale);
    }
  }
  self->_firstBaseline = firstBaseline;
  self->_lastBaseline = lastBaseline;
  self->_lineHeightInfo = info;
}

static const char *const spacingConstraintAssociatedObjectKey = "STULabelSpacingConstraint";

static NSLayoutConstraint *createSpacingConstraint(SpacingConstraint::Type type,
                                                   NSLayoutYAxisAnchor *__unsafe_unretained anchor,
                                                   NSLayoutRelation relation,
                                                   STULabel *__unsafe_unretained label,
                                                   STUFirstOrLastBaseline baseline,
                                                   CGFloat multiplier,
                                                   CGFloat offset)
{
  if (!label)
    return nil;
  STULabelBaselinesLayoutGuide *const guide = baselinesLayoutGuide(label);
  NSLayoutAnchor *const labelAnchor =
      baseline == STUFirstBaseline ? firstBaselineAnchor(guide) : lastBaselineAnchor(guide);
  NSLayoutConstraint *constraint = nil;
  switch (relation) {
  case NSLayoutRelationLessThanOrEqual:
    constraint = [anchor constraintLessThanOrEqualToAnchor:labelAnchor];
    break;
  case NSLayoutRelationEqual:
    constraint = [anchor constraintEqualToAnchor:labelAnchor];
    break;
  case NSLayoutRelationGreaterThanOrEqual:
    constraint = [anchor constraintGreaterThanOrEqualToAnchor:labelAnchor];
    break;
  }
  if (!constraint)
    return nil;

  auto *const object = [[STULabelSpacingConstraint alloc] init];
  objc_setAssociatedObject(constraint, spacingConstraintAssociatedObjectKey, object, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  SpacingConstraint &c = object->impl;

  using Item = SpacingConstraint::Item;

  c.layoutConstraint = constraint;
  c.multiplier = clampFloatInput(multiplier);
  c.offset = clampFloatInput(offset);
  c.layoutGuide2 = guide;
  c.type = type;
  c.baseline2 = clampFirstOrLastBaseline(baseline);
  c.setHeight(Item::item2, guide->_lineHeightInfo);
  guide->_lineHeightConstraints.append(SpacingConstraintRef(c, Item::item2));

  const id otherItem = constraint.firstItem;
  STU_STATIC_CONST_ONCE(Class, baselinesLayoutGuideClass, STULabelBaselinesLayoutGuide.class);
  if ([otherItem isKindOfClass:baselinesLayoutGuideClass]) {
    auto *const other = static_cast<STULabelBaselinesLayoutGuide *>(otherItem);
    const auto attribute = constraint.firstAttribute;
    if (attribute == NSLayoutAttributeTop || attribute == NSLayoutAttributeBottom) {
      c.layoutGuide1 = other;
      c.baseline1 = attribute == NSLayoutAttributeTop ? STUFirstBaseline : STULastBaseline;
      c.setHeight(Item::item1, other->_lineHeightInfo);
      other->_lineHeightConstraints.append(SpacingConstraintRef(c, Item::item1));
    }
  }

  if (const CGFloat spacing = c.spacing(); spacing != 0) {
    const auto scale = DisplayScale::createOrIfInvalidUseOne(guide->_displayScale);
    constraint.constant = c.layoutConstantForSpacing(spacing, scale);
  }

  return constraint;
}

static STULabelSpacingConstraint *__nullable spacingConstraint(NSLayoutConstraint *constraint)
{
  return objc_getAssociatedObject(constraint, spacingConstraintAssociatedObjectKey);
}

@end

// MARK: -

@implementation NSLayoutYAxisAnchor (STULabelLineHeightSpacing)

- (NSLayoutConstraint *)stu_constraintWithRelation:(NSLayoutRelation)relation
                                                to:(STUFirstOrLastBaseline)baseline
                                                of:(STULabel *)label
                        plusLineHeightMultipliedBy:(CGFloat)lineHeightMultiplier
                                              plus:(CGFloat)offset
{
  return createSpacingConstraint(
      SpacingConstraint::Type::lineHeightSpacing, self, relation, label, baseline, lineHeightMultiplier, offset);
}

- (NSLayoutConstraint *)stu_constraintWithRelation:(NSLayoutRelation)relation
                                   toPositionAbove:(STUFirstOrLastBaseline)baseline
                                                of:(STULabel *)label
                                 spacingMultiplier:(CGFloat)spacingMultiplier
                                            offset:(CGFloat)offset
{
  return createSpacingConstraint(
      SpacingConstraint::Type::defaultSpacingAbove, self, relation, label, baseline, spacingMultiplier, -offset);
}

- (NSLayoutConstraint *)stu_constraintWithRelation:(NSLayoutRelation)relation
                                   toPositionBelow:(STUFirstOrLastBaseline)baseline
                                                of:(STULabel *)label
                                 spacingMultiplier:(CGFloat)spacingMultiplier
                                            offset:(CGFloat)offset
{
  return createSpacingConstraint(
      SpacingConstraint::Type::defaultSpacingBelow, self, relation, label, baseline, spacingMultiplier, offset);
}

@end

@implementation NSLayoutConstraint (STULabelSpacing)

- (bool)stu_isLabelSpacingConstraint
{
  return spacingConstraint(self) != nil;
}

- (CGFloat)stu_labelSpacingConstraintMultiplier
{
  STULabelSpacingConstraint *const object = spacingConstraint(self);
  if (!object)
    return 0;
  SpacingConstraint &c = object->impl;
  return c.multiplier;
}

- (void)stu_setLabelSpacingConstraintMultiplier:(CGFloat)multiplier
{
  multiplier = clampFloatInput(multiplier);
  STULabelSpacingConstraint *const object = spacingConstraint(self);
  if (!object)
    return;
  SpacingConstraint &c = object->impl;
  c.multiplier = multiplier;
  const auto scale = DisplayScale::createOrIfInvalidUseOne(displayScale(c));
  self.constant = c.layoutConstantForSpacing(c.spacing(), scale);
}

- (CGFloat)stu_labelSpacingConstraintOffset
{
  STULabelSpacingConstraint *const object = spacingConstraint(self);
  if (!object)
    return 0;
  SpacingConstraint &c = object->impl;
  return c.type == SpacingConstraint::Type::defaultSpacingAbove ? -c.offset : c.offset;
}

- (void)stu_setLabelSpacingConstraintOffset:(CGFloat)offset
{
  offset = clampFloatInput(offset);
  STULabelSpacingConstraint *const object = spacingConstraint(self);
  if (!object)
    return;
  SpacingConstraint &c = object->impl;
  c.offset = c.type == SpacingConstraint::Type::defaultSpacingAbove ? -offset : offset;
  const auto scale = DisplayScale::createOrIfInvalidUseOne(displayScale(c));
  self.constant = c.layoutConstantForSpacing(c.spacing(), scale);
}

@end

// MARK: - STULabel

API_UNAVAILABLE(tvos)
@interface STULabelDragInteraction : UIDragInteraction {
@package
  STULabel *__unsafe_unretained stu_label; // This field is set and cleared by the owning label.
}
@end

static void updateLabelLinkObserversAfterLayoutChange(STULabel *label);
static void updateLabelLinkObserversInLabelDealloc(STULabel *label);
static void clearCurrentLabelTouch(STULabel *label);
static void updateLayoutGuides(STULabel *label);

namespace {
// Publish links and their rendering inputs together. A released frame leaves
// its link rectangles behind, so taps never have to lay out the next string.
struct DisplayedLinks {
  STULabelDisplayedText *document;
  STUTextLinkArray *releasedLinks;
  // An active selection may still own the frame. Reuse it for the menu's
  // previews without extending its lifetime past the end of the selection.
  __weak STULabelDisplayedText *selectionDocument;
  STUTextFrameDrawingOptions *options;
  STULabelDrawingBlock drawingBlock;
  UITraitCollection *traits;

  void releaseFrame(STULabelLayer *layer)
  {
    if (document) {
      releasedLinks = [document linksForLayer:layer];
      selectionDocument = document;
      document = nil;
    }
  }

  void publish(STULabel *label)
  {
    STULabelLayer *const layer = label.layer;
    if (layer.releasesTextFrameAfterRendering) {
      releasedLinks = layer.links;
      selectionDocument = nil;
      document = nil;
    } else {
      STUTextFrame *const frame = layer.textFrame;
      if (document.textFrame == frame && document.displayScale == layer.contentsScale)
        [document moveToOrigin:layer.textFrameOrigin];
      else
        document = [[STULabelDisplayedText alloc] initWithLabel:label textFrame:frame];
      releasedLinks = nil;
    }
    options = STULabelLayerGetParams(layer).frozenDrawingOptions().unretained;
    drawingBlock = layer.drawingBlock;
    traits = layer.renderingTraitCollection;
  }
};
} // namespace

@implementation STULabel {
  // The layer is owned by the view and stays constant, so we can safely cache a reference.
  __unsafe_unretained STULabelLayer *_layer;
  CGRect _contentBounds;
  CGSize _maxWidthIntrinsicContentSize;
  CGFloat _intrinsicContentSizeWidth;
  CGFloat _intrinsicContentSizeLayoutWidth;
  struct STULabelBitField
  {
    UInt8 oldTintAdjustmentMode : 2;
    bool isSettingBounds : 1;
    bool hasMeasuredIntrinsicContentSize : 1;
    bool needsIntrinsicContentSizeLayout : 1;
    bool hasIntrinsicContentWidth : 1;
    bool maxWidthIntrinsicContentSizeIsValid : 1;
    bool adjustsFontForContentSizeCategory : 1;
    bool hasActiveLinkOverlayLayer : 1;
    bool activeLinkOverlayIsHidden : 1;
    bool isEnabled : 1;
    bool accessibilityElementRepresentsUntruncatedText : 1;
    bool accessibilityElementSeparatesLinkElements : 1;
    bool delegateRespondsToOverlayStyleForActiveLink : 1;
    bool delegateRespondsToLinkWasTapped : 1;
    bool delegateRespondsToContextMenuConfigurationForLink : 1;
    bool delegateRespondsToShouldDisplayAsynchronously : 1;
    bool delegateRespondsToDidDisplayText : 1;
    bool delegateRespondsDidMoveDisplayedText : 1;
    bool delegateRespondsToTextLayoutWasInvalidated : 1;
    bool delegateRespondsToLinkCanBeDragged : 1;
    bool delegateRespondsToDragItemForLink : 1;
    bool dragInteractionEnabled : 1;
    bool isSelectable : 1;
  } _bits;
  CGFloat _linkTouchAreaExtensionRadius;
  size_t _touchCount;
  size_t _accessibilityElementParagraphSeparationCharacterThreshold;

@package // fileprivate
  STULabelLinkObserver *__unsafe_unretained _lastLinkObserver;
@private
  __weak id<STULabelDelegate> _delegate;
  UIColor *_backgroundColor;
  UIColor *_disabledTextColor;
  UIColor *_disabledLinkColor;
  STULabelBaselinesLayoutGuide *_baselinesLayoutGuide;
  STULabelContentLayoutGuide *_contentLayoutGuide;
  UIContentSizeCategory _contentSizeCategory;
  UILegibilityWeight _fontLegibilityWeight;
  UITouch *_currentTouch;
  STULabelOverlayStyle *_activeLinkOverlayStyle;
  /// A STULabelLinkOverlayLayer if _bits.hasActiveLinkOverlayLayer, else a STUTextLink, or null.
  id _activeLinkOrOverlayLayer;
  CGPoint _activeLinkContentOrigin;
  UIContextMenuInteraction *_contextMenuInteraction API_UNAVAILABLE(watchos, tvos);
  std::unique_ptr<DisplayedLinks> _displayedLinks;
  STULabelDragInteraction *_dragInteraction API_UNAVAILABLE(watchos, tvos);
  STULabelTextInteraction *_textInteraction API_UNAVAILABLE(watchos, tvos);
  STULabelGhostingMaskLayer *_ghostingMaskLayer;
  STUTextFrameAccessibilityElement *_textFrameAccessibilityElement;
}

+ (Class)layerClass
{
  return STULabelLayer.class;
}

@dynamic layer;

// Dummy method whose presence signals to UIKit that this view uses custom drawing. This ensures
// that the contentScaleFactor (== layer.contentsScale) gets properly updated.
- (void)drawRect:(CGRect __unused)rect
{}

// We override layerWillDraw with an empty method in order to prevent the default implementation
// from setting the contentsFormat of the layer.
- (void)layerWillDraw:(CALayer *__unused)layer
{}

static void initCommon(STULabel *self)
{
  static Class stuLabelLayerClass;
  static UIColor *disabledTextColor;
  static UIColor *disabledLinkColor;
  static STULabelOverlayStyle *defaultLabelOverlayStyle;
  static bool dragInteractionIsEnabledByDefault;
  static dispatch_once_t once;
  dispatch_once_f(&once, nullptr, [](void *) {
    stuLabelLayerClass = STULabelLayer.class;
    disabledTextColor = [UIColor.labelColor colorWithProminence:UIColorProminenceSecondary];
    disabledLinkColor = [UIColor.linkColor colorWithProminence:UIColorProminenceSecondary];
    defaultLabelOverlayStyle = STULabelOverlayStyle.defaultStyle;
    dragInteractionIsEnabledByDefault = [UIDragInteraction isEnabledByDefault];
  });

  self->_bits.hasIntrinsicContentWidth = true;
  self->_bits.isEnabled = true;
  self->_bits.dragInteractionEnabled = dragInteractionIsEnabledByDefault;
  self->_bits.accessibilityElementRepresentsUntruncatedText = true;
  self->_linkTouchAreaExtensionRadius = 10;
  self->_accessibilityElementParagraphSeparationCharacterThreshold = 280;
  self->_disabledTextColor = disabledTextColor;
  self->_disabledLinkColor = disabledLinkColor;
  self->_activeLinkOverlayStyle = defaultLabelOverlayStyle;

  self->_layer = static_cast<STULabelLayer *>([self layer]);
  STU_CHECK([self->_layer isKindOfClass:stuLabelLayerClass]);
  UITraitCollection *const traits = self.traitCollection;
  self->_layer.renderingTraitCollection = traits;
  self->_layer.contentsScale = traits.displayScale;
  self->_layer.labelLayerDelegate = self;
  self->_layer.overrideLinkColor = self.tintColor;

  // These dependencies invalidate rendering even when font adjustment is disabled.
  // Other drawing dependencies can use UIKit registration with setNeedsDisplay.
  STU_STATIC_CONST_ONCE(NSArray<Class<UITraitDefinition>> *, renderingTraits,
      ([UITraitCollection.systemTraitsAffectingColorAppearance arrayByAddingObjectsFromArray:@[
        UITraitDisplayScale.class, UITraitDisplayGamut.class, UITraitLayoutDirection.class,
        UITraitPreferredContentSizeCategory.class, UITraitLegibilityWeight.class,
        UITraitHorizontalSizeClass.class,
        UITraitVerticalSizeClass.class, UITraitUserInterfaceIdiom.class
      ]]));
  [self registerForTraitChanges:renderingTraits withAction:@selector(updateRenderingEnvironment)];
}

- (instancetype)initWithFrame:(CGRect)frame
{
  if ((self = [super initWithFrame:frame])) {
    initCommon(self);
  }
  return self;
}

- (nullable instancetype)initWithCoder:(NSCoder *)decoder
{
  if ((self = [super initWithCoder:decoder])) {
    initCommon(self);
  }
  return self;
}

- (void)dealloc
{
  if (_dragInteraction) {
    _dragInteraction->stu_label = nil;
  }
  if (_textInteraction) {
    [_textInteraction stu_invalidate];
  }
  if (!_lastLinkObserver)
    return;
  updateLabelLinkObserversInLabelDealloc(self);
}

- (void)setDelegate:(nullable id<STULabelDelegate>)delegate
{
  _textFrameAccessibilityElement = nil;
  _delegate = delegate;

  if (!delegate) {
    _bits.delegateRespondsToOverlayStyleForActiveLink = false;
    _bits.delegateRespondsToLinkWasTapped = false;
    _bits.delegateRespondsToContextMenuConfigurationForLink = false;
    _bits.delegateRespondsToShouldDisplayAsynchronously = false;
    _bits.delegateRespondsToDidDisplayText = false;
    _bits.delegateRespondsDidMoveDisplayedText = false;
    _bits.delegateRespondsToTextLayoutWasInvalidated = false;
    _bits.delegateRespondsToLinkCanBeDragged = false;
    _bits.delegateRespondsToDragItemForLink = false;
  } else {
    _bits.delegateRespondsToOverlayStyleForActiveLink =
        [delegate respondsToSelector:@selector(label:overlayStyleForActiveLink:withDefault:)];
    _bits.delegateRespondsToLinkWasTapped = [delegate respondsToSelector:@selector(label:link:wasTappedAtPoint:)];
    _bits.delegateRespondsToContextMenuConfigurationForLink =
        [delegate respondsToSelector:@selector(label:contextMenuConfigurationForLink:atLocation:)];
    _bits.delegateRespondsToShouldDisplayAsynchronously =
        [delegate respondsToSelector:@selector(label:shouldDisplayAsynchronouslyWithProposedValue:)];
    _bits.delegateRespondsToDidDisplayText = [delegate respondsToSelector:@selector(label:
                                                                              didDisplayTextWithFlags:inRect:)];
    _bits.delegateRespondsDidMoveDisplayedText = [delegate respondsToSelector:@selector(label:
                                                                                  didMoveDisplayedTextToRect:)];
    _bits.delegateRespondsToTextLayoutWasInvalidated =
        [delegate respondsToSelector:@selector(labelTextLayoutWasInvalidated:)];
    _bits.delegateRespondsToLinkCanBeDragged = [delegate respondsToSelector:@selector(label:
                                                                                       link:canBeDraggedFromPoint:)];
    _bits.delegateRespondsToDragItemForLink = [delegate respondsToSelector:@selector(label:dragItemForLink:)];
  }
  if (_displayedLinks && _bits.delegateRespondsToContextMenuConfigurationForLink)
    (void)self.contextMenuInteraction;
}

// MARK: - Layout related

- (void)setBounds:(CGRect)bounds
{
  const CGFloat oldWidth = STULabelLayerGetSize(_layer).width;
  const CGFloat oldBoundsMinY = CGRectGetMinY(self.bounds);
  const bool isRecursiveCall = _bits.isSettingBounds;
  _bits.isSettingBounds = true;
  [super setBounds:bounds];
  _bits.isSettingBounds = isRecursiveCall;

  if (_baselinesLayoutGuide && oldBoundsMinY != CGRectGetMinY(self.bounds)) {
    updateLayoutGuides(self);
  }

  // Note that [super setBounds] doesn't necessarily trigger a call to
  // labelLayerTextLayoutWasInvalidated, even when the size change invalidates the intrinsic content
  // size (when setBounds is called for a multi-line label with a larger size after the initial
  // call to intrinsicContentSize).
  if (_bits.hasMeasuredIntrinsicContentSize && oldWidth != STULabelLayerGetSize(_layer).width &&
      widthInvalidatesIntrinsicContentSize(self)) {
    [self invalidateIntrinsicContentSize];
  }
}

static void updateLayoutGuides(STULabel *__unsafe_unretained self)
{
  const LabelParameters &params = STULabelLayerGetParams(self->_layer);
  if (self->_contentLayoutGuide) {
    updateContentLayoutGuide(self->_contentLayoutGuide, params);
  }
  if (self->_baselinesLayoutGuide) {
    updateBaselinesLayoutGuide(self->_baselinesLayoutGuide,
                               params.displayScale(),
                               STULabelLayerGetCurrentTextFrameInfo(self->_layer),
                               self->_layer.textFrameOrigin.y,
                               CGRectGetMinY(self.bounds));
  }
}

- (void)updateConstraints
{
  [super updateConstraints];
  updateLayoutGuides(self);
}

- (bool)hasIntrinsicContentWidth
{
  return _bits.hasIntrinsicContentWidth;
}
- (void)setHasIntrinsicContentWidth:(bool)hasIntrinsicContentWidth
{
  if (_bits.hasIntrinsicContentWidth == hasIntrinsicContentWidth)
    return;
  _bits.hasIntrinsicContentWidth = hasIntrinsicContentWidth;
  [self invalidateIntrinsicContentSize];
}

- (CGSize)intrinsicContentSize
{
  CGFloat layoutWidth = STULabelLayerGetSize(_layer).width;
  const bool useMaxLayoutWidth = STULabelLayerGetMaximumNumberOfLines(_layer) == 1 ||
                                 !(layoutWidth > 0); // Optimization for newly created label views.
  if (!_bits.maxWidthIntrinsicContentSizeIsValid && (useMaxLayoutWidth || _bits.hasIntrinsicContentWidth)) {
    // We can't use an arbitrarily large width here, because paragraphs may be right-aligned and
    // the spacing between floating-point numbers increases with their magnitude.
    _maxWidthIntrinsicContentSize = [_layer sizeThatFits:CGSize{max(CGFloat(1 << 14), layoutWidth), maxValue<CGFloat>}];
    _bits.maxWidthIntrinsicContentSizeIsValid = true;
  }
  CGSize size;
  if (useMaxLayoutWidth ||
      (_bits.maxWidthIntrinsicContentSizeIsValid && layoutWidth >= _maxWidthIntrinsicContentSize.width)) {
    // If maximumNumberOfLines == 1 and layoutWidth < _maxWidthIntrinsicContentSize.width, the text
    // truncation could increase the typographic height if the truncation token has a line height
    // larger than the main text, but supporting such odd formatting doesn't seem worth the slow
    // down of intrinsicContentSize for single line labels.
    // Similarly, if the final layout width actually is 0 and the label is not empty, the intrinsic
    // height calculated here likely isn't large enough, but in that case the layout is broken
    // anyway.
    layoutWidth = _maxWidthIntrinsicContentSize.width;
    size = _maxWidthIntrinsicContentSize;
  } else {
    size = [_layer sizeThatFits:CGSize{layoutWidth, maxValue<CGFloat>}];
    if (_bits.hasIntrinsicContentWidth) {
      STU_DEBUG_ASSERT(_bits.maxWidthIntrinsicContentSizeIsValid);
      size.height = max(size.height, _maxWidthIntrinsicContentSize.height);
      size.width = _maxWidthIntrinsicContentSize.width;
    }
  }
  _bits.hasMeasuredIntrinsicContentSize = true;
  _intrinsicContentSizeLayoutWidth = layoutWidth;
  _intrinsicContentSizeWidth = size.width;
  if (!_bits.hasIntrinsicContentWidth) {
    size.width = UIViewNoIntrinsicMetric;
  }
  return size;
}

/// @pre hasMeasuredIntrinsicContentSize
static bool widthInvalidatesIntrinsicContentSize(STULabel *__unsafe_unretained self)
{
  STU_DEBUG_ASSERT(self->_bits.hasMeasuredIntrinsicContentSize);
  if (STULabelLayerGetMaximumNumberOfLines(self->_layer) == 1)
    return false;
  const CGFloat width = STULabelLayerGetSize(self->_layer).width;
  return width > self->_intrinsicContentSizeLayoutWidth ||
         width < min(self->_intrinsicContentSizeLayoutWidth,
                     self->_intrinsicContentSizeWidth);
}

- (void)invalidateIntrinsicContentSize
{
  if (_bits.hasMeasuredIntrinsicContentSize) {
    _bits.needsIntrinsicContentSizeLayout = true;
  }
  _bits.hasMeasuredIntrinsicContentSize = false;
  [super invalidateIntrinsicContentSize];
}

- (void)layoutSubviews
{
  [self updateRenderingEnvironment];
  updateLayoutGuides(self);
  [super layoutSubviews];
  // iOS 26 can query the new intrinsic size without applying it in the current layout
  // pass, particularly when baseline constraints also change. Request one follow-up
  // per invalidation, even if intrinsicContentSize has already been queried.
  if (_bits.needsIntrinsicContentSizeLayout) {
    _bits.needsIntrinsicContentSizeLayout = false;
    [self.superview setNeedsLayout];
  }
}

- (void)labelLayerTextLayoutWasInvalidated:(STULabelLayer *__unused)labelLayer
{
  _textFrameAccessibilityElement = nil;
  if (!_bits.isSettingBounds) {
    _bits.maxWidthIntrinsicContentSizeIsValid = false;
  }
  if (_bits.hasMeasuredIntrinsicContentSize && !_bits.isSettingBounds) {
    [self invalidateIntrinsicContentSize];
  }
  if (_bits.delegateRespondsToTextLayoutWasInvalidated) {
    [_delegate labelTextLayoutWasInvalidated:self];
  }
}

- (UILayoutGuide *)contentLayoutGuide
{
  if (!_contentLayoutGuide) {
    _contentLayoutGuide = [[STULabelContentLayoutGuide alloc] init];
    initContentLayoutGuide(_contentLayoutGuide, self);
    [self setNeedsUpdateConstraints];
  }
  return _contentLayoutGuide;
}

static STULabelBaselinesLayoutGuide *baselinesLayoutGuide(STULabel *__unsafe_unretained self)
{
  if (!self->_baselinesLayoutGuide) {
    self->_baselinesLayoutGuide = [[STULabelBaselinesLayoutGuide alloc] init];
    [self addLayoutGuide:self->_baselinesLayoutGuide];
    [self setNeedsUpdateConstraints];
  }
  return self->_baselinesLayoutGuide;
}

- (NSLayoutYAxisAnchor *)firstBaselineAnchor
{
  return firstBaselineAnchor(baselinesLayoutGuide(self));
}

- (NSLayoutYAxisAnchor *)lastBaselineAnchor
{
  return lastBaselineAnchor(baselinesLayoutGuide(self));
}

- (bool)accessibilityElementRepresentsUntruncatedText
{
  return _bits.accessibilityElementRepresentsUntruncatedText;
}
- (void)setAccessibilityElementRepresentsUntruncatedText:(bool)value
{
  if (_bits.accessibilityElementRepresentsUntruncatedText == value)
    return;
  _bits.accessibilityElementRepresentsUntruncatedText = value;
  _textFrameAccessibilityElement = nil;
}

- (size_t)accessibilityElementParagraphSeparationCharacterThreshold
{
  return _accessibilityElementParagraphSeparationCharacterThreshold;
}
- (void)setAccessibilityElementParagraphSeparationCharacterThreshold:(size_t)value
{
  if (_accessibilityElementParagraphSeparationCharacterThreshold == value)
    return;
  _accessibilityElementParagraphSeparationCharacterThreshold = value;
  _textFrameAccessibilityElement = nil;
}

- (bool)accessibilityElementSeparatesLinkElements
{
  return _bits.accessibilityElementSeparatesLinkElements;
}
- (void)setAccessibilityElementSeparatesLinkElements:(bool)value
{
  if (_bits.accessibilityElementSeparatesLinkElements == value)
    return;
  _bits.accessibilityElementSeparatesLinkElements = value;
  _textFrameAccessibilityElement = nil;
}

- (STUTextFrameAccessibilityElement *)accessibilityElement
{
  if (!_textFrameAccessibilityElement) {
    STUTextFrame *const textFrame = [_layer stu_textFrameForAccessibility];
    const size_t threshold = _accessibilityElementParagraphSeparationCharacterThreshold;
    bool separateParagraphs = threshold <= 1;
    if (threshold > 1 && threshold < maxValue<Int32>) {
      NSString *const string = _bits.accessibilityElementRepresentsUntruncatedText
                                   ? textFrame.originalAttributedString.string
                                   : textFrame.truncatedAttributedString.string;
      // UTF-16 length is an upper bound. Only longer strings need a grapheme walk.
      const Int limit = sign_cast(threshold) + 1;
      separateParagraphs = string.length > threshold && NSStringRef{string}.countGraphemeClusters(limit) == limit;
    }
    STUTextLinkArray *const links = _layer.links;
    const id<STULabelDelegate> delegate = _delegate;
    const bool delegateRespondsToLinkCanBeDragged = _bits.delegateRespondsToLinkCanBeDragged;
    const bool delegateRespondsToDragItemForLink = _bits.delegateRespondsToDragItemForLink;
    const bool isEnabled = _bits.isEnabled;
    STULabel *__weak weakSelf = self;

    // A whole, untruncated frame has identical original and displayed UTF-16 ranges.
    // Only retain a frame for the lifetime of the handler when it must translate ranges.
    const auto *data = __STUTextFrameGetData(textFrame);
    STUTextFrame *const mappingFrame =
        data->rangeInOriginalStringIsFullString && !(data->flags & STUTextFrameIsTruncated) ? nil : textFrame;
    STUTextLinkRangePredicate const linkActivationHandler =
        !isEnabled ? (STUTextLinkRangePredicate)nil : ^bool(STUTextRange range, id linkValue, CGPoint point) {
          STULabel *const label = weakSelf;
          if (!label)
            return false;
          const bool isOriginalRange = range.type == STURangeInOriginalString;
          NSRange originalRange = range.range;
          NSRange truncatedRange = range.range;
          if (mappingFrame) {
            if (isOriginalRange) {
              truncatedRange = STUTextFrameRangeGetRangeInTruncatedString(
                  [mappingFrame rangeForRangeInOriginalString:originalRange]);
            } else {
              originalRange = [mappingFrame rangeInOriginalStringForRange:
                  [mappingFrame rangeForRangeInTruncatedString:truncatedRange]];
            }
          }
          // Link identity survives origin-only moves; geometry belongs to the current layer.
          STUTextLink *link = [label.links linkMatchingAttributeValue:linkValue
                                               rangeInOriginalString:originalRange
                                              rangeInTruncatedString:truncatedRange];
          if (!link && isOriginalRange) { // The truncated string does not contain this link.
            link = [[STUTextLink alloc] initWithLinkAttributeValue:linkValue
                                             rangeInOriginalString:originalRange
                                            rangeInTruncatedString:truncatedRange
                                                     textRectArray:nil];
          }
          if (!link)
            return false;
          return [label stu_link:link wasTappedAtPoint:point];
        };

    _textFrameAccessibilityElement = [[STUTextFrameAccessibilityElement alloc]
        initWithAccessibilityContainer:self
                             textFrame:textFrame
                originInContainerSpace:_layer.textFrameOrigin
                          displayScale:_layer.contentsScale
              representUntruncatedText:_bits.accessibilityElementRepresentsUntruncatedText
                    separateParagraphs:separateParagraphs
                  separateLinkElements:_bits.accessibilityElementSeparatesLinkElements
                       isDraggableLink:^bool(STUTextRange range __unused, id linkValue, CGPoint point) {
                         if (!isEnabled || !self->_bits.dragInteractionEnabled)
                           return false;
                         if (!delegateRespondsToLinkCanBeDragged && !delegateRespondsToDragItemForLink) {
                           return isDefaultDraggableLinkValue(linkValue);
                         }
                         if (STUTextLink *const link = [links linkClosestToPoint:point maxDistance:0]) {
                           if (delegateRespondsToLinkCanBeDragged &&
                               ![delegate label:self link:link canBeDraggedFromPoint:point])
                             return false;
                           return delegateRespondsToDragItemForLink ? [delegate label:self dragItemForLink:link] != nil
                                                                  : isDefaultDraggableLinkValue(linkValue);
                         }
                         return false;
                       }
                 linkActivationHandler:linkActivationHandler];
  }
  return _textFrameAccessibilityElement;
}

- (NSArray *)accessibilityElements
{
  return @[ self.accessibilityElement ];
}

// MARK: - Determining the base writing direction from the UI layout direction

STU_INLINE UIContentSizeCategory preferredContentSizeCategory(UIView *self)
{
  UIContentSizeCategory category = self.traitCollection.preferredContentSizeCategory;
  if (![category isEqualToString:UIContentSizeCategoryUnspecified]) {
    return category;
  }
  return UIApplication.sharedApplication.preferredContentSizeCategory;
}

- (BOOL)adjustsFontForContentSizeCategory
{
  return _bits.adjustsFontForContentSizeCategory;
}
- (void)setAdjustsFontForContentSizeCategory:(BOOL)value
{
  if (_bits.adjustsFontForContentSizeCategory == value)
    return;

  _bits.adjustsFontForContentSizeCategory = value;
  if (value) {
    _contentSizeCategory = nil;
    [self updateFontsForCurrentTraits];
  } else {
    _contentSizeCategory = nil;
  }
}

static UIUserInterfaceLayoutDirection effectiveUILayoutDirection(UIView *__nonnull view)
{
  const UISemanticContentAttribute contentAttribute = view.semanticContentAttribute;
  switch (contentAttribute) {
  case UISemanticContentAttributeForceLeftToRight:
    return UIUserInterfaceLayoutDirectionLeftToRight;
  case UISemanticContentAttributeForceRightToLeft:
    return UIUserInterfaceLayoutDirectionRightToLeft;
  default:
    break;
  }
  return view.effectiveUserInterfaceLayoutDirection;
}

static_assert((int)UIUserInterfaceLayoutDirectionLeftToRight == (int)STUWritingDirectionLeftToRight);
static_assert((int)UIUserInterfaceLayoutDirectionRightToLeft == (int)STUWritingDirectionRightToLeft);

- (void)setSemanticContentAttribute:(UISemanticContentAttribute)semanticContentAttribute
{
  [super setSemanticContentAttribute:semanticContentAttribute];
  [self updateRenderingEnvironment];
}

- (void)updateFontsForCurrentTraits
{
  UITraitCollection *traits = self.traitCollection;
  const UIContentSizeCategory newCategory = preferredContentSizeCategory(self);
  if (![newCategory isEqualToString:_contentSizeCategory] || traits.legibilityWeight != _fontLegibilityWeight) {
    _contentSizeCategory = newCategory;
    _fontLegibilityWeight = traits.legibilityWeight;
    if (![newCategory isEqualToString:traits.preferredContentSizeCategory]) {
      traits = [UITraitCollection traitCollectionWithTraitsFromCollections:@[
        traits, [UITraitCollection traitCollectionWithPreferredContentSizeCategory:newCategory]
      ]];
    }
    if (STULabelLayerIsAttributed(_layer)) {
      if (NSAttributedString *const text = _layer.attributedText) {
        auto *const newText = [text stu_copyWithFontsAdjustedForTraitCollection:traits];
        if (text != newText) {
          [_layer stu_setAttributedTextAfterAdjustingFonts:newText];
        }
      }
    } else {
      UIFont *const font = _layer.font;
      UIFont *const newFont = [font stu_fontAdjustedForTraitCollection:traits];
      // Assign even when UIKit returns the same object. For an implicit default this materializes
      // the font selected for the layer's current rendering environment and invalidates any
      // attributed string that was previously constructed with an older default.
      [_layer stu_setFontAfterAdjustingForContentSizeCategory:newFont];
    }
  }
}

static void updateDisplayedBackgroundColor(STULabel *__unsafe_unretained self)
{
  self->_layer.displayedBackgroundColor =
      [self->_backgroundColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)updateRenderingEnvironment
{
  UITraitCollection *const traits = self.traitCollection;
  UITraitCollection *const previous = _layer.renderingTraitCollection;
  const bool traitsChanged = ![previous isEqual:traits];
  // Publish first: invalidation callbacks and all subsequent render preparation use this snapshot.
  _layer.renderingTraitCollection = traits;
  if (previous.displayScale != traits.displayScale) {
    _layer.contentsScale = traits.displayScale;
  }
  _layer.userInterfaceLayoutDirection = effectiveUILayoutDirection(self);
  if (_bits.adjustsFontForContentSizeCategory) {
    [self updateFontsForCurrentTraits];
  }
  if (traitsChanged) {
    _layer.displayedBackgroundColor = [_backgroundColor resolvedColorWithTraitCollection:traits].CGColor;
    if (_bits.hasActiveLinkOverlayLayer) {
      [(STULabelLinkOverlayLayer *)_activeLinkOrOverlayLayer updateColorsForTraitCollection:traits];
    }
    updateLayoutGuides(self);
  }
}

- (void)stu_labelLayerPrepareRenderingEnvironment:(STULabelLayer *__unused)layer
{
  [self updateRenderingEnvironment];
}

- (void)setNeedsDisplay
{
  if (_layer) {
    [self updateRenderingEnvironment];
  }
  [super setNeedsDisplay];
}

// MARK: - Tint and disabled colors

- (UIColor *)disabledTextColor
{
  return _disabledTextColor;
}
- (void)setDisabledTextColor:(UIColor *)disabledTextColor
{
  if (_disabledTextColor == disabledTextColor)
    return;
  _disabledTextColor = disabledTextColor;
  if (!_bits.isEnabled) {
    _layer.overrideTextColor = disabledTextColor;
  }
}

- (UIColor *)disabledLinkColor
{
  return _disabledLinkColor;
}

static UIColor *effectiveLinkColor(STULabel *__unsafe_unretained self)
{
  if (!self->_bits.isEnabled && self->_disabledLinkColor) {
    return self->_disabledLinkColor;
  }
  return self.tintColor;
}

static void updateEffectiveLinkColor(STULabel *__unsafe_unretained self)
{
  self->_layer.overrideLinkColor = effectiveLinkColor(self);
}

- (void)setDisabledLinkColor:(UIColor *)disabledLinkColor
{
  if (_disabledLinkColor == disabledLinkColor)
    return;
  _disabledLinkColor = disabledLinkColor;
  if (!_bits.isEnabled) {
    updateEffectiveLinkColor(self);
  }
}

static void tintColorMayHaveChanged(STULabel *__unsafe_unretained self) { updateEffectiveLinkColor(self); }

- (void)tintColorDidChange
{
  tintColorMayHaveChanged(self);
}

- (void)didMoveToSuperview
{
  // In contrast to the trait collection handling, UIKit doesn't call tintColorDidChange when
  // the inherited tint color changes due to a move to a (different) superview.
  if (self.superview) {
    tintColorMayHaveChanged(self);
  }
}

- (void)didMoveToWindow
{
  UIWindow *const window = self.window;
  tintColorMayHaveChanged(self);
  [self updateRenderingEnvironment];
  [_layer stu_didMoveToWindow:window];
}

- (void)setTintAdjustmentMode:(UIViewTintAdjustmentMode)tintAdjustmentMode
{
  _bits.oldTintAdjustmentMode = static_cast<UInt8>(tintAdjustmentMode);
  [super setTintAdjustmentMode:tintAdjustmentMode];
}

- (BOOL)isEnabled
{
  return _bits.isEnabled;
}
- (void)setEnabled:(BOOL)enabled
{
  enabled = !!enabled;
  if (_bits.isEnabled == enabled)
    return;
  _bits.isEnabled = enabled;
  _textFrameAccessibilityElement = nil;
  if (!enabled && _currentTouch) {
    clearCurrentLabelTouch(self);
  }
  if (UIViewTintAdjustmentMode{_bits.oldTintAdjustmentMode} == UIViewTintAdjustmentModeAutomatic) {
    if (enabled) {
      self.tintAdjustmentMode = UIViewTintAdjustmentModeAutomatic;
    } else {
      self.tintAdjustmentMode = UIViewTintAdjustmentModeDimmed;
      _bits.oldTintAdjustmentMode = static_cast<UInt8>(UIViewTintAdjustmentModeAutomatic);
    }
  }
  if (_disabledTextColor) {
    _layer.overrideTextColor = !enabled ? _disabledTextColor : nil;
  }
  updateEffectiveLinkColor(self);
}

// MARK: - Active link overlay

STU_INLINE STULabelLinkOverlayLayer *__nullable activeLinkOverlayLayer(STULabel *self)
{
  return !self->_bits.hasActiveLinkOverlayLayer ? nil : (STULabelLinkOverlayLayer *)self->_activeLinkOrOverlayLayer;
}

STU_INLINE STUTextLink *__nullable activeLink(STULabel *self)
{
  return self->_bits.hasActiveLinkOverlayLayer ? ((STULabelLinkOverlayLayer *)self->_activeLinkOrOverlayLayer).link
                                               : self->_activeLinkOrOverlayLayer;
}

- (nullable STUTextLink *)activeLink
{
  if (!_activeLinkOrOverlayLayer || _bits.activeLinkOverlayIsHidden)
    return nil;
  STUTextLink *const link = activeLink(self);
  return _activeLinkContentOrigin == _contentBounds.origin ? link : [self.stu_displayedLinks linkMatchingLink:link];
}

static void addActiveLinkOverlay(STULabel *self, STULabelOverlayStyle *style, STUTextLink *link, bool hidden)
{
  STU_DEBUG_ASSERT(self->_activeLinkContentOrigin == self->_contentBounds.origin);
  STULabelLinkOverlayLayer *overlay;
  if (!self->_bits.hasActiveLinkOverlayLayer) {
    overlay = [[STULabelLinkOverlayLayer alloc] initWithStyle:style link:link];
    self->_activeLinkOrOverlayLayer = overlay;
    self->_bits.hasActiveLinkOverlayLayer = true;
    [self->_layer addSublayer:overlay];
    self->_bits.activeLinkOverlayIsHidden = overlay.hidden;
  } else {
    overlay = self->_activeLinkOrOverlayLayer;
    overlay.position = CGPointZero;
    overlay.overlayStyle = style;
    overlay.link = link;
  }
  [overlay updateColorsForTraitCollection:self.traitCollection];
  if (self->_bits.activeLinkOverlayIsHidden != hidden) {
    self->_bits.activeLinkOverlayIsHidden = hidden;
    overlay.hidden = hidden;
  }
}

static void removeActiveLinkOverlay(STULabel *self, bool keepActiveLink)
{
  if (!self->_bits.hasActiveLinkOverlayLayer)
    return;
  self->_bits.activeLinkOverlayIsHidden = true;
  STULabel *__weak weakSelf = self;
  [activeLinkOverlayLayer(self) setHidden:true
                  withAnimationCompletion:^(STULabelLinkOverlayLayer *overlay) {
                    [overlay removeFromSuperlayer];
                    STULabel *const label = weakSelf;
                    if (!label || label->_activeLinkOrOverlayLayer != overlay)
                      return;
                    label->_activeLinkOrOverlayLayer = keepActiveLink ? overlay.link : nil;
                    label->_bits.hasActiveLinkOverlayLayer = false;
                    label->_bits.activeLinkOverlayIsHidden = false;
                  }];
}

static void updateActiveLinkOverlayIsHidden(STULabel *self)
{
  if (!self->_currentTouch)
    return;
  const CGPoint point =
      [self->_currentTouch locationInView:self] + (self->_activeLinkContentOrigin - self->_contentBounds.origin);
  STUTextLink *const link = activeLink(self);
  const STUIndexAndDistance iad = [link findRectClosestToPoint:point maxDistance:CGFLOAT_MAX];
  bool outOfArea = iad.distance > self->_linkTouchAreaExtensionRadius;
  if (outOfArea && self->_bits.hasActiveLinkOverlayLayer) {
    const UIEdgeInsets e = activeLinkOverlayLayer(self).overlayStyle.edgeInsets;
    stu_label::Rect rect = [link rectAtIndex:iad.index];
    rect.x.start += min(e.left, 0.f);
    rect.x.end -= min(e.right, 0.f);
    rect.y.start += min(e.top, 0.f);
    rect.y.end -= min(e.bottom, 0.f);
    outOfArea = rect.distanceTo(point) > self->_linkTouchAreaExtensionRadius;
  }
  if (outOfArea == self->_bits.activeLinkOverlayIsHidden)
    return;
  self->_bits.activeLinkOverlayIsHidden = outOfArea;
  if (self->_bits.hasActiveLinkOverlayLayer) {
    activeLinkOverlayLayer(self).hidden = outOfArea;
  }
}

static void clearCurrentLabelTouch(STULabel *self)
{
  self->_currentTouch = nil;
  removeActiveLinkOverlay(self, false);
}

- (void)setActiveLinkOverlayStyle:(nullable STULabelOverlayStyle *)style
{
  if (style == _activeLinkOverlayStyle)
    return;
  STULabelOverlayStyle *const oldStyle = _activeLinkOverlayStyle;
  _activeLinkOverlayStyle = style;
  if (_bits.hasActiveLinkOverlayLayer) {
    STULabelLinkOverlayLayer *const overlay = _activeLinkOrOverlayLayer;
    if (style) {
      // We don't overwrite the style if it was chosen by the delegate.
      if (overlay.overlayStyle != oldStyle)
        return;
    } else {
      removeActiveLinkOverlay(self, true);
    }
  }
  if (!style || !_activeLinkOrOverlayLayer)
    return;
  STUTextLink *link = activeLink(self);
  if (_activeLinkContentOrigin != _contentBounds.origin) {
    _activeLinkContentOrigin = _contentBounds.origin;
    link = [self.stu_displayedLinks linkMatchingLink:link];
    STU_ASSERT(link != nil);
  }
  addActiveLinkOverlay(self, style, link, _bits.activeLinkOverlayIsHidden);
  updateActiveLinkOverlayIsHidden(self);
}

- (void)setLinkTouchAreaExtensionRadius:(CGFloat)radius
{
  _linkTouchAreaExtensionRadius = clampFloatInput(radius);
  updateActiveLinkOverlayIsHidden(self);
}

// MARK: - Default link handling

static void openURL(NSURL *url)
{
  [UIApplication.sharedApplication openURL:url
      options:@{}
      completionHandler:^(BOOL success) {
        if (!success) {
#if STU_DEBUG
          NSLog(@"Failed to open URL %@", url);
#else
          NSLog(@"Failed to open URL");
#endif
        }
      }];
}

static bool isDefaultDraggableLinkValue(id __unsafe_unretained linkValue)
{
  return [linkValue isKindOfClass:NSURL.class] ||
         ([linkValue isKindOfClass:NSString.class] && [NSURL URLWithString:linkValue] != nil) ||
         [linkValue isKindOfClass:UIImage.class];
}

static NSURL *__nullable urlLinkAttribute(STUTextLink *__unsafe_unretained link)
{
  const id attribute = link.linkAttribute;
  if ([attribute isKindOfClass:NSURL.class]) {
    return attribute;
  }
  if ([attribute isKindOfClass:NSString.class]) {
    return [NSURL URLWithString:attribute];
  }
  return nil;
}

// MARK: - Touch event handling

- (STULabelDisplayedText *)stu_displayedLinkDocument
{
  if (!_displayedLinks)
    return nil;
  if (_displayedLinks->document)
    return _displayedLinks->document;
  if (STULabelDisplayedText *const selected = _displayedLinks->selectionDocument)
    return selected;
  STUTextFrame *const frame = [_layer stu_textFrameForDisplayedLinks:_displayedLinks->releasedLinks];
  if (!frame)
    return nil;
  STULabelDisplayedText *const document = [[STULabelDisplayedText alloc] initWithLabel:self textFrame:frame];
  _displayedLinks->selectionDocument = document;
  return document;
}

- (STUTextLinkArray *)stu_displayedLinks
{
  if (!_displayedLinks)
    return STUTextLinkArray.emptyArray;
  return _displayedLinks->releasedLinks ?: [_displayedLinks->document linksForLayer:_layer];
}

- (STUTextLink *)stu_interactiveLinkAtPoint:(CGPoint)point
{
  return [self.stu_displayedLinks linkClosestToPoint:point maxDistance:_linkTouchAreaExtensionRadius];
}

- (BOOL)canBecomeFirstResponder
{
  return YES;
}

- (BOOL)resignFirstResponder
{
  if (_textInteraction) {
    self.selectedTextRange = nil;
  }
  return [super resignFirstResponder];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  _touchCount += touches.count;
  if (!_bits.isEnabled)
    return [super touchesBegan:touches withEvent:event];
  if (_ghostingMaskLayer)
    return [super touchesBegan:touches withEvent:event];
  if (_currentTouch)
    return [super touchesBegan:touches withEvent:event]; // Could happen if self.isMultipleTouchEnabled.
  UITouch *const touch = touches.anyObject;
  const CGPoint point = [touch locationInView:self];
  STUTextLink *const link = [self stu_interactiveLinkAtPoint:point];
  if (!link)
    return [super touchesBegan:touches withEvent:event];
  STULabelOverlayStyle *const style = _bits.delegateRespondsToOverlayStyleForActiveLink
                                          ? [_delegate label:self
                                                overlayStyleForActiveLink:link
                                                              withDefault:_activeLinkOverlayStyle]
                                          : _activeLinkOverlayStyle;
  _currentTouch = touch;
  _activeLinkContentOrigin = _contentBounds.origin;
  if (!style) {
    _activeLinkOrOverlayLayer = link;
  } else {
    addActiveLinkOverlay(self, style, link, false);
  }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  if (!_currentTouch || ![touches containsObject:_currentTouch])
    return [super touchesMoved:touches withEvent:event];
  updateActiveLinkOverlayIsHidden(self);
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  const size_t touchesCount = touches.count;
  STU_DEBUG_ASSERT(touchesCount <= _touchCount);
  _touchCount -= touchesCount;
  if (!_currentTouch || ![touches containsObject:_currentTouch])
    return [super touchesCancelled:touches withEvent:event];
  clearCurrentLabelTouch(self);
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  const size_t touchesCount = touches.count;
  STU_DEBUG_ASSERT(touchesCount <= _touchCount);
  _touchCount -= touchesCount;
  if (!_currentTouch || ![touches containsObject:_currentTouch])
    return [super touchesEnded:touches withEvent:event];
  STUTextLink *const link = self.activeLink;
  const CGPoint point = [_currentTouch locationInView:self];
  clearCurrentLabelTouch(self);
  if (!link)
    return;
  [self stu_link:link wasTappedAtPoint:point];
}

- (bool)stu_link:(STUTextLink *)link wasTappedAtPoint:(CGPoint)point
{
  if (!_bits.isEnabled)
    return false;
  if (_bits.delegateRespondsToLinkWasTapped) {
    const id<STULabelDelegate> delegate = _delegate;
    if (!delegate)
      return false;
    [delegate label:self link:link wasTappedAtPoint:point];
    return true;
  }
  if (NSURL *const url = urlLinkAttribute(link)) {
    openURL(url);
    return true;
  }
  return false;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer
{
  if ([gestureRecognizer isKindOfClass:UITapGestureRecognizer.class]
      // We need to allow _UIDragAddItemsGesture here (and possibly other recognizers too).
      && strncmp(object_getClassName(gestureRecognizer), "_UI", 3) != 0 &&
      [self stu_interactiveLinkAtPoint:[gestureRecognizer locationInView:self]]) {
    return false;
  }
  return true;
}

// The delegate owns the configuration's identifier and providers. Keep the source
// link on the particular configuration or drag item that UIKit passes back to us.
static char associatedLinkKey;

static STUTextLink *__nullable associatedLink(id object)
{
  return objc_getAssociatedObject(object, &associatedLinkKey);
}

static void setAssociatedLink(id object, STUTextLink *__nullable link)
{
  objc_setAssociatedObject(object, &associatedLinkKey, link, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// MARK: - UIContextMenuInteraction

- (UIContextMenuInteraction *)contextMenuInteraction
{
  if (!_contextMenuInteraction) {
    _contextMenuInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
    [self addInteraction:_contextMenuInteraction];
  }
  return _contextMenuInteraction;
}

- (nullable UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *__unused)interaction
                                 configurationForMenuAtLocation:(CGPoint)location
{
  if (!_bits.isEnabled || !_bits.delegateRespondsToContextMenuConfigurationForLink)
    return nil;
  STUTextLink *const link = [self stu_interactiveLinkAtPoint:location];
  if (!link || [_ghostingMaskLayer hasGhostedLink:link])
    return nil;
  UIContextMenuConfiguration *const configuration = [_delegate label:self
                                     contextMenuConfigurationForLink:link
                                                          atLocation:location];
  if (configuration) {
    setAssociatedLink(configuration, link);
    if (STULabelDisplayedText *const document = self.stu_displayedLinkDocument) {
      [[self stu_textInteractionCreatingIfNeeded:true] stu_selectLink:link inDocument:document forMenu:configuration];
    }
  }
  return configuration;
}

- (nullable UITargetedPreview *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                                         configuration:(UIContextMenuConfiguration *)configuration
                 highlightPreviewForItemWithIdentifier:(id<NSCopying>)identifier
{
  return [self targetedPreviewForLink:associatedLink(configuration) dragItem:nil];
}

- (nullable UITargetedPreview *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                                         configuration:(UIContextMenuConfiguration *)configuration
                 dismissalPreviewForItemWithIdentifier:(id<NSCopying>)identifier
{
  return [self targetedPreviewForLink:associatedLink(configuration) dragItem:nil];
}

- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction
       willEndForConfiguration:(UIContextMenuConfiguration *)configuration
                      animator:(id<UIContextMenuInteractionAnimating>)animator
{
  [_textInteraction stu_endMenu:configuration];
}

// MARK: - UIDragInteraction

static void initializeDragInteraction(STULabel *self)
{
  STU_DEBUG_ASSERT(self->_dragInteraction == nil);
  self->_dragInteraction = [[STULabelDragInteraction alloc] initWithDelegate:self];
  if (self->_dragInteraction.enabled != self->_bits.dragInteractionEnabled) {
    self->_dragInteraction.enabled = self->_bits.dragInteractionEnabled;
  }
  self->_dragInteraction->stu_label = self;
  [self addInteraction:self->_dragInteraction];
}

- (UIDragInteraction *)dragInteraction
{
  if (!_dragInteraction) {
    initializeDragInteraction(self);
  }
  return _dragInteraction;
}

- (bool)dragInteractionEnabled
{
  return _bits.dragInteractionEnabled;
}

static void setDragInteractionEnabled(STULabel *self, bool enabled)
{
  if (self->_bits.dragInteractionEnabled != enabled) {
    self->_bits.dragInteractionEnabled = enabled;
    self->_textFrameAccessibilityElement = nil;
  }
}

- (void)setDragInteractionEnabled:(bool)enabled
{
  if (_bits.dragInteractionEnabled == enabled)
    return;
  if (!_dragInteraction) {
    setDragInteractionEnabled(self, enabled);
    if (enabled && _displayedLinks) {
      initializeDragInteraction(self);
    }
  } else {
    _dragInteraction.enabled = enabled; // Will also set _bits.dragInteractionEnabled;
  }
}

- (NSArray<UIDragItem *> *)stu_dragItemsForPoint:(CGPoint)point session:(nullable id<UIDragSession>)session
{
  STUTextLink *const link =
      self.activeLink ?: [self stu_interactiveLinkAtPoint:point];
  if (!link)
    return nil;
  if ([_ghostingMaskLayer hasGhostedLink:link])
    return nil;

  const id<STULabelDelegate> delegate = _delegate;
  if (_bits.delegateRespondsToLinkCanBeDragged && ![delegate label:self link:link canBeDraggedFromPoint:point]) {
    return nil;
  }
  UIDragItem *dragItem = nil;
  if (_bits.delegateRespondsToDragItemForLink) {
    dragItem = [delegate label:self dragItemForLink:link];
    if (!dragItem)
      return nil;
  }
  if (!dragItem || !dragItem.previewProvider) {
    NSURL *const url = urlLinkAttribute(link);
    UIImage *image = nil;
    if (!url) {
      if (const id value = link.linkAttribute; [value isKindOfClass:UIImage.class]) {
        image = value;
      }
    }
    if (!dragItem) {
      if (!url && !image)
        return nil;
      dragItem = [[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] initWithObject:url ?: image]];
    }
    if (!dragItem.previewProvider) {
      STUTextFrame *const textFrame = image ? nil : self.stu_displayedLinkDocument.textFrame;
      dragItem.previewProvider = ^UIDragPreview * {
        if (image) {
          return [[UIDragPreview alloc] initWithView:[[UIImageView alloc] initWithImage:image]];
        }
        if (!textFrame)
          return [UIDragPreview previewForURL:(url ?: [NSURL URLWithString:@""]) title:nil];
        NSAttributedString *const originalAttributedString = textFrame.originalAttributedString;
        const NSRange rangeInOriginalString = link.rangeInOriginalString;
        NSAttributedString *title;
        if (equal(link.linkAttribute,
                  [originalAttributedString attributesAtIndex:rangeInOriginalString.location
                                               effectiveRange:nil][NSLinkAttributeName])) {
          title = [originalAttributedString attributedSubstringFromRange:rangeInOriginalString];
        } else {
          title = [textFrame.truncatedAttributedString attributedSubstringFromRange:link.rangeInTruncatedString];
        }
        title = [title stu_attributedStringByReplacingSTUAttachmentsWithStringRepresentations];
        return [UIDragPreview previewForURL:(url ?: [NSURL URLWithString:@""]) title:title.string];
      };
    }
  }

  setAssociatedLink(dragItem, link);
  setAssociatedLink(session, link);

  return [NSArray arrayWithObject:dragItem];
}

- (NSArray<UIDragItem *> *)dragInteraction:(UIDragInteraction *__unused)interaction
                  itemsForBeginningSession:(id<UIDragSession>)session
{
  if (!_bits.isEnabled)
    return @[];
  return [self stu_dragItemsForPoint:[session locationInView:self] session:session];
}

- (NSArray<UIDragItem *> *)dragInteraction:(UIDragInteraction *__unused)interaction
                   itemsForAddingToSession:(id<UIDragSession>)session
                          withTouchAtPoint:(CGPoint)point
{
  if (!_bits.isEnabled)
    return @[];
  return [self stu_dragItemsForPoint:point session:session];
}

// MARK: - Shared link previews

static STUTextFrameRange linkPreviewRange(STUTextFrame *frame, STUTextLink *link)
{
  const NSRange visible = link.rangeInTruncatedString;
  const STUTextFrameRange range = [frame rangeForRangeInTruncatedString:visible];
  if (!(__STUTextFrameGetData(frame)->flags & STUTextFrameIsTruncated))
    return range;

  // Include a single adjacent ellipsis, but leave custom truncation controls alone.
  const STUTextFrameRange full = [frame rangeForRangeInOriginalString:link.rangeInOriginalString];
  const NSRange expanded = STUTextFrameRangeGetRangeInTruncatedString(full);
  if (expanded.length != visible.length + 1)
    return range;
  NSAttributedString *token = nil;
  [frame getRangeInOriginalString:nil
                  truncationToken:&token
                     indexInToken:nil
                         forIndex:expanded.location == visible.location ? range.end : full.start];
  return [token.string isEqualToString:@"…"] ? full : range;
}

static UIColor *linkPreviewBackground(STUTextFrame *frame, NSRange range, NSDictionary *attributes,
                                      STUTextFrameDrawingOptions *options)
{
  STUBackgroundAttribute *const background = options.highlightStyle.background;
  if (background) {
    const STUTextRange highlight = options.highlightRange;
    const Range<UInt> highlighted = highlight.type == STURangeInTruncatedString
        ? highlight.range
        : STUTextFrameRangeGetRangeInTruncatedString([frame rangeForRangeInOriginalString:highlight.range]);
    if (highlighted.contains(range))
      return background.color;
  }

  // Only a uniform background can cover the entire lift preview.
  const bool custom = attributes[STUBackgroundAttributeName] != nil;
  NSAttributedStringKey const key = custom ? STUBackgroundAttributeName : NSBackgroundColorAttributeName;
  if (!attributes[key])
    return nil;
  NSRange effective;
  id const value = [frame.truncatedAttributedString attribute:key atIndex:range.location
                                       longestEffectiveRange:&effective inRange:range];
  if (effective.length != range.length)
    return nil;
  return custom ? static_cast<STUBackgroundAttribute *>(value).color : static_cast<UIColor *>(value);
}

static constexpr CGFloat previewPaddingX = 14, previewPaddingY = 10;

static UIDragPreviewParameters *textPreviewParameters(STUTextRectArray *rects, CGPoint origin)
{
  // Keep UIKit's text lift animation, with the same rounded multi-line outline as the label.
  UIDragPreviewParameters *const params = [[UIDragPreviewParameters alloc] initWithTextLineRects:@[]];
  const CGAffineTransform transform = CGAffineTransformMakeTranslation(-origin.x, -origin.y);
  const UIEdgeInsets insets = UIEdgeInsetsMake(-previewPaddingY, -previewPaddingX, -previewPaddingY, -previewPaddingX);
  const CGPathRef path = [rects createPathWithEdgeInsets:insets
                                           cornerRadius:previewPaddingX
                extendTextLinesToCommonHorizontalBounds:true
                                       fillTextLineGaps:true
                                              transform:&transform];
  params.visiblePath = [UIBezierPath bezierPathWithCGPath:path];
  CFRelease(path);
  return params;
}

- (nullable UITargetedDragPreview *)targetedPreviewForLink:(STUTextLink *)link dragItem:(nullable UIDragItem *)dragItem
{
  // A UIPreviewTarget needs a container in a window. The original link may also
  // have moved or disappeared between highlighting and dismissal.
  if (!link || !self.window)
    return nil;
  link = [self.stu_displayedLinks linkMatchingLink:link];
  if (!link)
    return nil;

  STULabelDisplayedText *const document = self.stu_displayedLinkDocument;
  if (!document)
    return nil;
  STUTextFrame *const frame = document.textFrame;
  const CGPoint origin = document.frameOrigin;
  const CGFloat scale = document.displayScale;
  const STUTextFrameRange range = linkPreviewRange(frame, link);
  const NSRange visible = STUTextFrameRangeGetRangeInTruncatedString(range);
  NSDictionary *const attributes = [frame attributesAtIndexInTruncatedString:link.rangeInTruncatedString.location];

  CGRect bounds;
  UIDragPreviewParameters *params;
  STUTextAttachment *const attachment = visible.length == 1 ? attributes[STUAttachmentAttributeName] : nil;
  if (attachment) {
    // Lift the actual attachment, including its baseline offset, without the surrounding line.
    const CGFloat factor = __STUTextFrameGetData(frame)->textScaleFactor;
    bounds = CGRectApplyAffineTransform(attachment.typographicBounds, CGAffineTransformMakeScale(factor, factor));
    bounds.origin.x += link.bounds.origin.x;
    bounds.origin.y += [link baselineForRectAtIndex:0];
    params = [[UIDragPreviewParameters alloc] init];
  } else {
    STUTextRectArray *const rects = NSEqualRanges(visible, link.rangeInTruncatedString)
        ? link : [frame rectsForRange:range frameOrigin:origin displayScale:scale];
    bounds = CGRectInset(rects.bounds, -previewPaddingX, -previewPaddingY);
    params = textPreviewParameters(rects, bounds.origin);
  }

  STUTextFrameDrawingOptions *const options = _displayedLinks->options;
  const bool shouldTile = max(bounds.size.width, bounds.size.height) * scale > 4096;
  STULabelSubrangeView *const view =
      [(shouldTile ? [STULabelTiledSubrangeView alloc] : [STULabelSubrangeView alloc]) init];
  view.contentScaleFactor = scale;
  view.frame = bounds;
  view.drawingBlock = createLabelTextFrameDrawingBlock(frame, range, origin - bounds.origin, ContextBaseCTM_d{0},
                                                       options, _displayedLinks->drawingBlock, _displayedLinks->traits);

  UIColor *backgroundColor = linkPreviewBackground(frame, visible, attributes, options)
      ?: stu_label::colorByBlendingForegroundColor(self.tintColor, self.backgroundColor, 0.8);
  id<STULabelDelegate> delegate = _delegate;
  if (dragItem && delegate &&
      [delegate respondsToSelector:@selector(label:backgroundColorForTargetedPreviewOfDragItem:withDefault:)]) {
    backgroundColor = [delegate label:self
        backgroundColorForTargetedPreviewOfDragItem:dragItem
                                        withDefault:backgroundColor];
  }
  if (backgroundColor) {
    params.backgroundColor = backgroundColor;
  }
  UIDragPreviewTarget *const target = [[UIDragPreviewTarget alloc] initWithContainer:self center:view.center];
  return [[UITargetedDragPreview alloc] initWithView:view parameters:params target:target];
}

- (UITargetedDragPreview *)dragInteraction:(UIDragInteraction *__unused)interaction
                     previewForLiftingItem:(UIDragItem *)item
                                   session:(id<UIDragSession> __unused)session API_UNAVAILABLE(watchos, tvos)
{
  return [self targetedPreviewForLink:associatedLink(item) dragItem:item];
}

- (UITargetedDragPreview *)dragInteraction:(UIDragInteraction *__unused)interaction
                  previewForCancellingItem:(UIDragItem *)item
                               withDefault:(UITargetedDragPreview *__unused)defaultPreview
    API_UNAVAILABLE(watchos, tvos)
{
  return [self targetedPreviewForLink:associatedLink(item) dragItem:item];
}

- (void)stu_startedDragInteractionWithLink:(STUTextLink *)link
{
  if (!_ghostingMaskLayer) {
    _layer.stu_alwaysUsesContentSublayer = true;
    CALayer *const contentLayer = _layer.stu_contentSublayer;
    _ghostingMaskLayer = [[STULabelGhostingMaskLayer alloc] init];
    [_ghostingMaskLayer setMaskedLayerFrame:contentLayer.frame links:_layer.links];
    contentLayer.mask = _ghostingMaskLayer;
  }
  [_ghostingMaskLayer ghostLink:link];
}

- (void)stu_cancelledDragInteractionWithLink:(STUTextLink *)link
{
  if ([_ghostingMaskLayer unghostLink:link]) {
    [self stu_dragInteractionEnded];
  }
}

- (void)stu_dragInteractionEnded
{
  if (!_ghostingMaskLayer)
    return;
  [_ghostingMaskLayer removeFromSuperlayer];
  _ghostingMaskLayer = nil;
  _layer.stu_alwaysUsesContentSublayer = false;
}

- (void)dragInteraction:(UIDragInteraction *__unused)interaction
    willAnimateLiftWithAnimator:(id<UIDragAnimating>)animator
                        session:(id<UIDragSession>)session API_UNAVAILABLE(watchos, tvos)
{
  STUTextLink *const link = associatedLink(session);
  if (!link)
    return;
  setAssociatedLink(session, nil);
  [self stu_startedDragInteractionWithLink:link];
  [animator addCompletion:^(UIViewAnimatingPosition finalPosition) {
    if (finalPosition == UIViewAnimatingPositionEnd)
      return;
    [self stu_cancelledDragInteractionWithLink:link];
  }];
}

- (void)dragInteraction:(UIDragInteraction *__unused)interaction
                             item:(UIDragItem *)item
    willAnimateCancelWithAnimator:(id<UIDragAnimating>)animator API_UNAVAILABLE(watchos, tvos)
{
  [animator addCompletion:^(UIViewAnimatingPosition finalPosition) {
    if (finalPosition != UIViewAnimatingPositionEnd)
      return;
    [self stu_cancelledDragInteractionWithLink:associatedLink(item)];
  }];
}

- (void)dragInteraction:(UIDragInteraction *__unused)interaction
                session:(id<UIDragSession> __unused)session
    didEndWithOperation:(UIDropOperation __unused)operation API_UNAVAILABLE(watchos, tvos)
{
  [self stu_dragInteractionEnded];
}

// MARK: - UITextInteraction

- (UITextInteraction *)textInteraction
{
  return [self stu_textInteractionCreatingIfNeeded:true].stu_interaction;
}

- (STULabelTextInteraction *)stu_textInteractionCreatingIfNeeded:(bool)create
{
  if (create && !_textInteraction) {
    _textInteraction = [[STULabelTextInteraction alloc] initWithLabel:self];
  }
  return _textInteraction;
}

- (BOOL)isSelectable
{
  return _bits.isSelectable;
}

- (void)setSelectable:(BOOL)selectable
{
  if (_bits.isSelectable == selectable)
    return;
  if (selectable) {
    _bits.isSelectable = true;
    UITextInteraction *const interaction = self.textInteraction;
    [self addInteraction:interaction];
    // STULabel handles links through the responder touch methods. Delaying ended touches in the
    // text interaction can otherwise make a failed selection gesture interfere with a link tap.
    for (UIGestureRecognizer *const gesture in interaction.gesturesForFailureRequirements) {
      gesture.delaysTouchesEnded = false;
    }
  } else {
    _bits.isSelectable = false;
    if (_textInteraction) {
      self.selectedTextRange = nil;
      [self removeInteraction:_textInteraction.stu_interaction];
    }
  }
}

// MARK: - STULabelLayerDelegate methods (except labelLayerTextLayoutWasInvalidated)

- (bool)labelLayer:(STULabelLayer *__unused)labelLayer shouldDisplayAsynchronouslyWithProposedValue:(bool)value
{
  value &= _touchCount == 0;
  if (_bits.delegateRespondsToShouldDisplayAsynchronously) {
    // This is also an event notification, so we do the call even if we don't need the return value.
    value = [_delegate label:self shouldDisplayAsynchronouslyWithProposedValue:value];
  }
  // Synchronous drawing seems preferable for interactive usage and simplifies keeping the
  // the overlays in sync with the displayed content.
  if (_currentTouch || _ghostingMaskLayer) {
    return false;
  }
  return value;
}

- (void)labelLayer:(STULabelLayer *__unused)labelLayer
    didDisplayTextWithFlags:(STUTextFrameFlags)textFrameFlags
                     inRect:(CGRect)contentBounds
{
  _contentBounds = contentBounds;
  if (textFrameFlags & STUTextFrameHasLink) {
    if (!_displayedLinks)
      _displayedLinks = std::make_unique<DisplayedLinks>();
    _displayedLinks->publish(self);
    if (_bits.delegateRespondsToContextMenuConfigurationForLink && !_contextMenuInteraction)
      (void)self.contextMenuInteraction;
    if (!_dragInteraction && _bits.dragInteractionEnabled)
      initializeDragInteraction(self);
  } else {
    _displayedLinks.reset();
  }
  [_textInteraction stu_textDidDisplay];
  updateLayoutGuides(self);
  if (_activeLinkOrOverlayLayer || _ghostingMaskLayer) {
    STUTextLinkArray *const links = _layer.links;
    if (_activeLinkOrOverlayLayer) {
      STUTextLink *const link = [links linkMatchingLink:activeLink(self)];
      if (!link) {
        clearCurrentLabelTouch(self);
      } else {
        if (!_bits.hasActiveLinkOverlayLayer) {
          _activeLinkOrOverlayLayer = link;
        } else {
          STULabelLinkOverlayLayer *const overlay = self->_activeLinkOrOverlayLayer;
          overlay.link = link;
          overlay.position = CGPointZero;
        }
        updateActiveLinkOverlayIsHidden(self);
      }
    }
    if (self->_ghostingMaskLayer) {
      CALayer *const contentLayer = _layer.stu_contentSublayer;
      contentLayer.mask = _ghostingMaskLayer;
      [_ghostingMaskLayer setMaskedLayerFrame:contentLayer.frame links:links];
    }
  }
  if (_lastLinkObserver) {
    updateLabelLinkObserversAfterLayoutChange(self);
  }
  if (_bits.delegateRespondsToDidDisplayText) {
    [_delegate label:self didDisplayTextWithFlags:textFrameFlags inRect:contentBounds];
  }
}

- (void)labelLayer:(STULabelLayer *__unused)labelLayer didMoveDisplayedTextToRect:(CGRect)contentBounds
{
  _contentBounds.origin = contentBounds.origin;
  if (_displayedLinks && _displayedLinks->releasedLinks)
    _displayedLinks->releasedLinks = _layer.links;
  STULabelDisplayedText *const document = _textInteraction.stu_document;
  if (document || (_displayedLinks && _displayedLinks->document)) {
    const CGPoint origin = _layer.textFrameOrigin;
    [document moveToOrigin:origin];
    if (_displayedLinks && _displayedLinks->document != document)
      [_displayedLinks->document moveToOrigin:origin];
  }
  updateLayoutGuides(self);
  if (_textFrameAccessibilityElement) {
    _textFrameAccessibilityElement.textFrameOriginInContainerSpace = _layer.textFrameOrigin;
  }
  if (_activeLinkOrOverlayLayer) {
    if (_bits.hasActiveLinkOverlayLayer) {
      const CGPoint position = {_activeLinkContentOrigin.x - contentBounds.origin.x,
                                _activeLinkContentOrigin.y - contentBounds.origin.y};
      activeLinkOverlayLayer(self).position = position;
      updateActiveLinkOverlayIsHidden(self);
    }
  }
  if (_ghostingMaskLayer) {
    CALayer *const contentLayer = _layer.stu_contentSublayer;
    if (contentLayer.frame.size == _ghostingMaskLayer.frame.size) {
      _ghostingMaskLayer.position = contentLayer.position;
    } else {
      [_ghostingMaskLayer setMaskedLayerFrame:contentLayer.frame links:_layer.links];
    }
  }
  if (_lastLinkObserver) {
    updateLabelLinkObserversAfterLayoutChange(self);
  }
  if (_bits.delegateRespondsDidMoveDisplayedText) {
    [_delegate label:self didMoveDisplayedTextToRect:contentBounds];
  }
}

// MARK: - STULabelLayer forwarder methods

- (STULabelDrawingBlock)drawingBlock
{
  return _layer.drawingBlock;
}
- (void)setDrawingBlock:(STULabelDrawingBlock)drawingBlock
{
  _layer.drawingBlock = drawingBlock;
}

- (STULabelDrawingBlockColorOptions)drawingBlockColorOptions
{
  return _layer.drawingBlockColorOptions;
}
- (void)setDrawingBlockColorOptions:(STULabelDrawingBlockColorOptions)colorOptions
{
  _layer.drawingBlockColorOptions = colorOptions;
}

- (STULabelDrawingBounds)drawingBlockImageBounds
{
  return _layer.drawingBlockImageBounds;
}
- (void)setDrawingBlockImageBounds:(STULabelDrawingBounds)drawingBounds
{
  _layer.drawingBlockImageBounds = drawingBounds;
}

- (bool)displaysAsynchronously
{
  return _layer.displaysAsynchronously;
}
- (void)setDisplaysAsynchronously:(bool)displaysAsynchronously
{
  _layer.displaysAsynchronously = displaysAsynchronously;
}

- (STULabelVerticalAlignment)verticalAlignment
{
  return _layer.verticalAlignment;
}
- (void)setVerticalAlignment:(STULabelVerticalAlignment)verticalAlignment
{
  _layer.verticalAlignment = verticalAlignment;
}

- (UIEdgeInsets)contentInsets
{
  return _layer.contentInsets;
}
- (void)setContentInsets:(UIEdgeInsets)contentInsets
{
  _layer.contentInsets = contentInsets;
}

- (STUDirectionalEdgeInsets)directionalContentInsets
{
  return _layer.directionalContentInsets;
}
- (void)setDirectionalContentInsets:(STUDirectionalEdgeInsets)contentInsets
{
  _layer.directionalContentInsets = contentInsets;
}

- (UIColor *)backgroundColor
{
  return _backgroundColor;
}
- (void)setBackgroundColor:(UIColor *)backgroundColor
{
  if (_backgroundColor == backgroundColor)
    return;
  _backgroundColor = [backgroundColor copy];
  updateDisplayedBackgroundColor(self);
}

- (NSString *)text
{
  return _layer.text;
}
- (void)setText:(NSString *)text
{
  _layer.text = text;
}

- (UIFont *)font
{
  return _layer.font;
}
- (void)setFont:(UIFont *)font
{
  _layer.font = font;
}

- (UIColor *)textColor
{
  return _layer.textColor;
}
- (void)setTextColor:(UIColor *)textColor
{
  _layer.textColor = textColor;
}

- (NSTextAlignment)textAlignment
{
  return _layer.textAlignment;
}
- (void)setTextAlignment:(NSTextAlignment)textAlignment
{
  _layer.textAlignment = textAlignment;
}

- (STULabelDefaultTextAlignment)defaultTextAlignment
{
  return _layer.defaultTextAlignment;
}
- (void)setDefaultTextAlignment:(STULabelDefaultTextAlignment)defaultTextAlignment
{
  _layer.defaultTextAlignment = defaultTextAlignment;
}

- (NSAttributedString *)attributedText
{
  return _layer.attributedText;
}
- (void)setAttributedText:(NSAttributedString *)attributedText
{
  _layer.attributedText = attributedText;
}

- (STUShapedString *)shapedText
{
  return _layer.shapedText;
}
- (void)setShapedText:(STUShapedString *)shapedText
{
  _layer.shapedText = shapedText;
}

- (void)setTextFrameOptions:(nullable STUTextFrameOptions *)options
{
  [_layer setTextFrameOptions:options];
}

- (STUTextLayoutMode)textLayoutMode
{
  return _layer.textLayoutMode;
}
- (void)setTextLayoutMode:(STUTextLayoutMode)textLayoutMode
{
  _layer.textLayoutMode = textLayoutMode;
}

- (NSInteger)maximumNumberOfLines
{
  return _layer.maximumNumberOfLines;
}
- (void)setMaximumNumberOfLines:(NSInteger)maximumNumberOfLines
{
  _layer.maximumNumberOfLines = maximumNumberOfLines;
}

- (STULastLineTruncationMode)lastLineTruncationMode
{
  return _layer.lastLineTruncationMode;
}
- (void)setLastLineTruncationMode:(STULastLineTruncationMode)lastLineTruncationMode
{
  _layer.lastLineTruncationMode = lastLineTruncationMode;
}

- (NSAttributedString *)truncationToken
{
  return _layer.truncationToken;
}
- (void)setTruncationToken:(NSAttributedString *)truncationToken
{
  _layer.truncationToken = truncationToken;
}

- (STUTruncationRangeAdjuster)truncationRangeAdjuster
{
  return _layer.truncationRangeAdjuster;
}
- (void)setTruncationRangeAdjuster:(STUTruncationRangeAdjuster)truncationRangeAdjuster
{
  _layer.truncationRangeAdjuster = truncationRangeAdjuster;
}

- (CGFloat)minimumTextScaleFactor
{
  return _layer.minimumTextScaleFactor;
}
- (void)setMinimumTextScaleFactor:(CGFloat)minimumTextScaleFactor
{
  _layer.minimumTextScaleFactor = minimumTextScaleFactor;
}

- (CGFloat)textScaleFactorStepSize
{
  return _layer.textScaleFactorStepSize;
}
- (void)setTextScaleFactorStepSize:(CGFloat)textScaleFactorStepSize
{
  _layer.textScaleFactorStepSize = textScaleFactorStepSize;
}

- (STUBaselineAdjustment)textScalingBaselineAdjustment
{
  return _layer.textScalingBaselineAdjustment;
}
- (void)setTextScalingBaselineAdjustment:(STUBaselineAdjustment)textScalingBaselineAdjustment
{
  _layer.textScalingBaselineAdjustment = textScalingBaselineAdjustment;
}

- (STULastHyphenationLocationInRangeFinder)lastHyphenationLocationInRangeFinder
{
  return _layer.lastHyphenationLocationInRangeFinder;
}
- (void)setLastHyphenationLocationInRangeFinder:(STULastHyphenationLocationInRangeFinder)finder
{
  _layer.lastHyphenationLocationInRangeFinder = finder;
}

- (CGSize)sizeThatFits:(CGSize)size
{
  return [_layer sizeThatFits:size];
}

- (BOOL)isHighlighted
{
  return _layer.highlighted;
}
- (void)setHighlighted:(BOOL)highlighted
{
  _layer.highlighted = highlighted;
}

- (nullable STUTextHighlightStyle *)highlightStyle
{
  return _layer.highlightStyle;
}
- (void)setHighlightStyle:(nullable STUTextHighlightStyle *)highlightStyle
{
  _layer.highlightStyle = highlightStyle;
}

- (STUTextRange)highlightRange
{
  return _layer.highlightRange;
}
- (void)setHighlightRange:(STUTextRange)highlightRange
{
  _layer.highlightRange = highlightRange;
}
- (void)setHighlightRange:(NSRange)range type:(STUTextRangeType)rangeType
{
  [_layer setHighlightRange:range type:rangeType];
}

- (STULabelLayoutInfo)layoutInfo
{
  return _layer.layoutInfo;
}

- (nonnull STUTextLinkArray *)links
{
  return _layer.links;
}

- (void)configureWithPrerenderer:(nonnull STULabelPrerenderer *)prerenderer
{
  [self updateRenderingEnvironment];
  // Prerenderers own a resolved CGColor. Import it as a static UIColor into the view's
  // authoritative background state before the layer can notify its delegate.
  CGColorRef background = prerenderer.backgroundColor;
  _backgroundColor = background ? [UIColor colorWithCGColor:background] : nil;
  const LabelParameters &params = STULabelLayerGetParams(_layer);
  UIColor *const overrideTextColor = params.overrideTextColor().unretained;
  UIColor *const overrideLinkColor = params.overrideLinkColor().unretained;
  [_layer configureWithPrerenderer:prerenderer];
  if (!equal(params.overrideTextColor().unretained, overrideTextColor)) {
    _layer.overrideTextColor = overrideTextColor;
  }
  if (!equal(params.overrideLinkColor().unretained, overrideLinkColor)) {
    _layer.overrideLinkColor = overrideLinkColor;
  }
}

- (bool)clipsContentToBounds
{
  return _layer.clipsContentToBounds;
}
- (void)setClipsContentToBounds:(bool)clipsContentToBounds
{
  _layer.clipsContentToBounds = clipsContentToBounds;
}

- (bool)neverUsesGrayscaleBitmapFormat
{
  return _layer.neverUsesGrayscaleBitmapFormat;
}
- (void)setNeverUsesGrayscaleBitmapFormat:(bool)neverUsesGrayscaleBitmapFormat
{
  _layer.neverUsesGrayscaleBitmapFormat = neverUsesGrayscaleBitmapFormat;
}

- (bool)neverUsesExtendedRGBBitmapFormat
{
  return _layer.neverUsesExtendedRGBBitmapFormat;
}
- (void)setNeverUsesExtendedRGBBitmapFormat:(bool)neverUsesExtendedRGBBitmapFormat
{
  _layer.neverUsesExtendedRGBBitmapFormat = neverUsesExtendedRGBBitmapFormat;
}

- (bool)releasesShapedStringAfterRendering
{
  return _layer.releasesShapedStringAfterRendering;
}
- (void)setReleasesShapedStringAfterRendering:(bool)releasesShapedStringAfterRendering
{
  _layer.releasesShapedStringAfterRendering = releasesShapedStringAfterRendering;
}

- (bool)releasesTextFrameAfterRendering
{
  return _layer.releasesTextFrameAfterRendering;
}
- (void)setReleasesTextFrameAfterRendering:(bool)releasesTextFrameAfterRendering
{
  if (_displayedLinks && releasesTextFrameAfterRendering)
    _displayedLinks->releaseFrame(_layer);
  _layer.releasesTextFrameAfterRendering = releasesTextFrameAfterRendering;
}

- (STUTextFrame *)textFrame
{
  return _layer.textFrame;
}

- (CGPoint)textFrameOrigin
{
  return _layer.textFrameOrigin;
}

STU_EXPORT
STUTextFrameWithOrigin STULabelGetTextFrameWithOrigin(STULabel *self)
{
  return STULabelLayerGetTextFrameWithOrigin(self->_layer);
};

@end

@implementation STULabelDragInteraction
- (void)setEnabled:(BOOL)enabled
{
  if (stu_label) {
    setDragInteractionEnabled(stu_label, enabled);
  }
  [super setEnabled:enabled];
}
@end

@implementation STULabelLinkObserver {
  STULabelLinkObserver *__unsafe_unretained __nullable _next;
  STULabelLinkObserver *__unsafe_unretained __nullable _previous;
  STULabel *__unsafe_unretained __nullable _label;
  STUTextLink *_link;
  STULabelLinkObserverBlock __nullable _observerBlock;
  bool _linkIsNull;
}

- (instancetype)init
{
  [self doesNotRecognizeSelector:_cmd];
  __builtin_trap();
}

- (instancetype)initWithLabel:(STULabel *)label link:(STUTextLink *)link
{
  return [self initWithLabel:label link:link observer:nil];
}

- (instancetype)initWithLabel:(STULabel *)label
                         link:(STUTextLink *)link
                     observer:(STULabelLinkObserverBlock)observerBlock
{
  if (!label || !link)
    return nil;
  _label = label;
  _link = link;
  _linkIsNull = false;
  _observerBlock = observerBlock;

  // Add self to linked list.
  if (STULabelLinkObserver *__unsafe_unretained const last = label->_lastLinkObserver) {
    last->_next = self;
    self->_previous = last;
  }
  label->_lastLinkObserver = self;

  return self;
}

- (void)dealloc
{
  // Remove self from linked list.
  if (_next) {
    _next->_previous = _previous;
  } else if (_label) {
    STU_ASSERT(self == _label->_lastLinkObserver);
    _label->_lastLinkObserver = _previous;
  }
  if (_previous) {
    _previous->_next = _next;
  }
}

- (nullable STULabel *)label
{
  return _label;
}

- (nullable STUTextLink *)link
{
  return _linkIsNull ? nil : _link;
}

- (STUTextLink *)mostRecentNonNullLink
{
  return _link;
}

- (void)linkDidChangeFrom:(nullable STUTextLink *)oldValue to:(nullable STUTextLink *)newValue
{
  if (_observerBlock) {
    _observerBlock(_label, oldValue, newValue);
  }
}

static void updateLabelLinkObserversAfterLayoutChange(STULabel *label)
{
  STUTextLinkArray *const currentLinks = label.links;
  for (STULabelLinkObserver *__strong observer = label->_lastLinkObserver; observer; observer = observer->_previous) {
    STUTextLink *const link = [currentLinks linkMatchingLink:observer->_link];
    STUTextLink *const oldLink = observer->_linkIsNull ? nil : observer->_link;
    if (link == oldLink)
      continue;
    if (link) {
      observer->_link = link;
      observer->_linkIsNull = false;
    } else {
      observer->_linkIsNull = true;
    }
    if (link && oldLink && [link isEqual:oldLink])
      continue;
    [observer linkDidChangeFrom:oldLink to:link];
  }
}

static void updateLabelLinkObserversInLabelDealloc(STULabel *__unsafe_unretained label)
{
  // Nil out all __unsafe_unretained references to dealloc'd label before calling linkDidChange.
  for (STULabelLinkObserver *__unsafe_unretained observer = label->_lastLinkObserver; observer;
       observer = observer->_previous) {
    observer->_label = nil;
  }
  for (STULabelLinkObserver *__strong observer = label->_lastLinkObserver; observer; observer = observer->_previous) {
    const bool linkWasNull = observer->_linkIsNull;
    observer->_linkIsNull = true;
    [observer linkDidChangeFrom:(linkWasNull ? nil : observer->_link) to:nil];
  }
}
@end
