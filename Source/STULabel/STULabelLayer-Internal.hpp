// Copyright 2017–2018 Stephan Tolksdorf

#import "STULabelLayer.h"

#import "STUImageUtils.h"

#import "Internal/Unretained.hpp"

NS_ASSUME_NONNULL_BEGIN

// Implemented by the owning view; invoked only on the main thread at render boundaries.
@protocol STULabelRenderingEnvironment <NSObject>
- (void)stu_labelLayerPrepareRenderingEnvironment:(STULabelLayer *)layer;
@end

@interface STULabelLayer ()

- (void)stu_didMoveToWindow:(nullable UIWindow *)window;

// These setters keep the current explicit-versus-implicit font provenance while applying
// Dynamic Type adjustments initiated by the owning STULabel.
- (void)stu_setAttributedTextAfterAdjustingFonts:(nullable NSAttributedString *)attributedText;
- (void)stu_setFontAfterAdjustingForContentSizeCategory:(nonnull UIFont *)font;

@property (nonatomic, setter=stu_setAlwaysUsesContentSublayer:) bool stu_alwaysUsesContentSublayer;

@property (readonly, nullable) CALayer* stu_contentSublayer;
@property (nonatomic, readonly) bool stu_hasDisplayedContent;

/// Reuse the layer's link cache when it still matches the visible layout.
- (STUTextLinkArray *)stu_linksForTextFrame:(STUTextFrame *)frame
                                    origin:(CGPoint)origin
                              displayScale:(CGFloat)displayScale;
/// Recreate a released frame only while its displayed layout is still current.
- (nullable STUTextFrame *)stu_textFrameForDisplayedLinks:(STUTextLinkArray *)links;
/// Respect the layer's frame release policy when querying accessibility or selection.
- (STUTextFrame *)stu_temporaryTextFrame;

@end

NS_ASSUME_NONNULL_END

namespace stu_label {
  struct LabelParameters;
  struct LabelTextFrameInfo;
  Unretained<STUTextFrameOptions* __nonnull> defaultLabelTextFrameOptions();
}

// For some reason LabelLayer can't friend this function if the CGSize is returned by value.
const CGSize& STULabelLayerGetSize(const STULabelLayer* __nonnull);

bool STULabelLayerIsAttributed(const STULabelLayer* __nonnull);

const stu_label::LabelParameters& STULabelLayerGetParams(const STULabelLayer* __nonnull);

NSInteger STULabelLayerGetMaximumNumberOfLines(const STULabelLayer* __nonnull);

const stu_label::LabelTextFrameInfo& STULabelLayerGetCurrentTextFrameInfo(STULabelLayer* __nonnull);
