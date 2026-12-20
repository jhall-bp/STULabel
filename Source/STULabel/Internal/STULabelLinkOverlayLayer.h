// Copyright 2017 Stephan Tolksdorf

#import "STULabel/STULabelOverlayStyle.h"
#import "STULabel/STULayerWithNullDefaultActions.h"
#import "STULabel/STUTextLink.h"

/// The bounds are always CGRectZero, but the shape extends beyond the bounds.
@interface STULabelLinkOverlayLayer : STUShapeLayerWithNullDefaultActions

/// Starts hidden so the first appearance can fade in.
- (null_unspecified instancetype)initWithStyle:(nonnull STULabelOverlayStyle *)style
                                          link:(nonnull STUTextLink *)link NS_DESIGNATED_INITIALIZER;

@property (nonatomic, strong, nonnull) STUTextLink *link;

@property (nonatomic, strong, nonnull) STULabelOverlayStyle *overlayStyle;

- (void)updateColorsForTraitCollection:(nonnull UITraitCollection *)traitCollection;

- (void)setHidden:(BOOL)hidden;

- (void)setHidden:(BOOL)hidden
    withAnimationCompletion:(void (^__nullable)(STULabelLinkOverlayLayer *__nonnull))completion;

@end
