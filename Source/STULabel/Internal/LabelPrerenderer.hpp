// Copyright 2017–2018 Stephan Tolksdorf

#import "STULabel/STULabelPrerenderer-Internal.hpp"

#import "STULabel/STUTextFrameOptions-Internal.hpp"

#import "InputClamping.hpp"
#import "LabelRenderTask.hpp"
#import "Once.hpp"

namespace stu_label {

class LabelPrerenderer final : public LabelTextShapingAndLayoutAndRenderTask,
                               public LabelPropertiesCRTPBase<LabelPrerenderer>
{
  friend LabelRenderTask;
  friend LabelPropertiesCRTPBase<LabelPrerenderer>;

  bool isFrozen_{};
  bool stringIsEmpty_;
  bool hasShapedString_{};
  bool hasLayoutInfo_{};
  bool fontIsExplicit_{};
  bool textFrameOptionsIsPrivate_{};
  bool contentInsetsAreDirectional_{};
  CGSize size_{};
  UIEdgeInsets contentInsets_{};

  alignas(void*) Byte objcObjectStorage[];

  LabelPrerenderer();

  static STULabelPrerenderer* create(Class prerendererClass) NS_RETURNS_RETAINED;

  friend STULabelPrerenderer* ::STULabelPrerendererAlloc(Class);
  friend void detail::labelPrerendererObjCObjectWasDestroyed(LabelPrerenderer&);
  void objcObjectWasDestroyed();

  void destroyAndDeallocate();

public:
  struct WaitingLabelSetNode  {
  private:
    friend LabelPrerenderer;

    LabelLayer* nextLabel;
    LabelLayer* previousLabel;

    // Defined in STULabelLayer.mm
    static WaitingLabelSetNode& get(LabelLayer&);
  };

  void registerWaitingLabelLayer(LabelLayer& label);

private:

  void deregisterWaitingLabelLayer(LabelLayer& label);

  Optional<LabelLayer&> popLabelFromWaitingSet();

  void checkNotFrozen() {
    if (STU_UNLIKELY(isFrozen_)) {
      attemptedMutationOfFrozenObject();
    }
  }
  void attemptedMutationOfFrozenObject() STU_NO_RETURN;

  void freeze() {
    checkNotFrozen();
    params_.freezeDrawingOptions();
    isFrozen_ = true;
  }

  void invalidateShapedString() {
    if (hasShapedString_) {
      shapedString_ = nil;
      hasShapedString_ = false;
    }
    // An empty string can have a measured layout without ever being shaped.
    invalidateLayout();
  }

  void layout();

  void invalidateLayout() {
    if (hasLayoutInfo_) {
      invalidateLayout_slowPath();
    }
  }
  void invalidateLayout_slowPath();


public:
  // MARK: - Public interface that mirrors STULabelPrerenderer's interface

  bool isFrozen() const { return isFrozen_; }

  void setTraitCollection(UITraitCollection* __unsafe_unretained traitCollection) {
    checkNotFrozen();
    traitCollection_ = [traitCollection copy];
    labelDefaultFont_ = [UIFont preferredFontForTextStyle:UIFontTextStyleBody
                              compatibleWithTraitCollection:traitCollection_];
    setDisplayScale(traitCollection.displayScale);
    setUserInterfaceLayoutDirection(
      static_cast<UIUserInterfaceLayoutDirection>(traitCollection.layoutDirection));
    setNeverUsesExtendedRGBBitmapFormat(traitCollection.displayGamut == UIDisplayGamutSRGB);
  }

  bool renderingTraitsMatch(UITraitCollection* __unsafe_unretained traitCollection) const {
    // The requested raster scale is separate configuration and is imported with the result.
    return [traitCollection_ isEqual:traitCollection];
  }

  // A previous recipient may have released the last CGImage protecting the pixels.
  // The next createCGImage() consumes the acquired access.
  bool tryAcquireRenderedContent() {
    STU_DEBUG_ASSERT(isFinished() && !stringIsEmpty_);
    return renderInfo_.mode == LabelRenderMode::tiledSublayer
        || image_.tryMakeNonPurgeableUntilNextCGImageIsCreated();
  }

  NSAttributedString* __nullable attributedString() const { return attributedString_; }

  bool fontIsExplicit() const { return fontIsExplicit_; }

  void setAttributedString(NSAttributedString* __unsafe_unretained attributedString) {
    checkNotFrozen();
    if (attributedString_ == attributedString) return;
    attributedString_ = [attributedString copy];
    stringIsEmpty_ = !attributedString_ || attributedString_.length == 0;
    fontIsExplicit_ = !stringIsEmpty_ && [attributedString_ attribute:NSFontAttributeName
                                                              atIndex:0
                                                       effectiveRange:nil] != nil;
    invalidateShapedString();
  }

  bool stringIsEmpty() const { return STU_UNLIKELY(stringIsEmpty_); }

  bool hasShapedString() const { return hasShapedString_; }

  /// Main-thread handoff only. A worker publishes shaping along with layout, even when
  /// the caller never requested shapedText before freezing the prerenderer.
  Unretained<STUShapedString* __nullable> shapedStringForLayer() const {
    if (stringIsEmpty_ || (!hasShapedString_ && !completedLayout())) return nil;
    return shapedString_;
  }

  Unretained<STUShapedString* __nonnull> shapedString() {
    if (!hasShapedString_) {
      checkNotFrozen();
      if (!stringIsEmpty_) {
        createShapedString(nullptr);
      }
      hasShapedString_ = true;
    }
    return stringIsEmpty_ ? emptyShapedString(params_.defaultBaseWritingDirection).unretained
                          : shapedString_;
  }

  void setShapedString(STUShapedString* __unsafe_unretained __nullable stuShapedString) {
    checkNotFrozen();
    if (stuShapedString == shapedString_ && (stuShapedString || stringIsEmpty_)) return;
    shapedString_ = stuShapedString;
    invalidateLayout();
    if (stuShapedString) {
      const ShapedString& s = *stuShapedString->shapedString;
      attributedString_ = s.attributedString;
      stringIsEmpty_ = s.stringLength == 0;
      fontIsExplicit_ = !stringIsEmpty_ && [attributedString_ attribute:NSFontAttributeName
                                                                atIndex:0
                                                         effectiveRange:nil] != nil;
    } else {
      attributedString_ = nil;
      stringIsEmpty_ = true;
      fontIsExplicit_ = false;
    }
    hasShapedString_ = true;
  }

  const CGSize& size() const { return size_; }

  bool contentInsetsAreDirectional() const { return contentInsetsAreDirectional_; }

  STULabelPrerendererSizeOptions sizeOptions() const { return sizeOptions_; }

private:
  void setSizeAndContentInsets(CGSize size, UIEdgeInsets contentInsets, bool insetsAreDirectional,
                               STULabelPrerendererSizeOptions options)
  {
    checkNotFrozen();
    contentInsetsAreDirectional_ = insetsAreDirectional;
    sizeOptions_ = options & (STUShrinkLabelWidthToFit | STUShrinkLabelHeightToFit);
    size_ = clampSizeInput(size);
    contentInsets_ = clampNonNegativeEdgeInsetsInput(contentInsets);
    params_.setSizeAndEdgeInsets(size_, contentInsets_);
    if (hasLayoutInfo_) {
      if (textFrameInfo_.isValidForSize(params_.maxTextFrameSize(), params_.displayScale())) {
        const CGPoint previousOrigin = textFrameOriginInLayer_;
        updateLayoutGeometry();
        if (links_ && previousOrigin != textFrameOriginInLayer_) {
          links_ = STUTextLinkArrayCopyWithShiftedTextFrameOrigin(links_, textFrameOriginInLayer_);
        }
      } else {
        invalidateLayout();
      }
    }
  }

public:
  void setSizeAndContentInsets(CGSize size, UIEdgeInsets contentInsets,
                               STULabelPrerendererSizeOptions options)
  {
    setSizeAndContentInsets(size, contentInsets, false, options);
  }

  void setSizeAndContentInsets(CGSize size, STUDirectionalEdgeInsets contentInsets,
                               STULabelPrerendererSizeOptions options)
  {
    setSizeAndContentInsets(size, edgeInsets(contentInsets, params_.defaultBaseWritingDirection),
                            true, options);
  }

  void setDisplayScale(CGFloat scale) {
    checkNotFrozen();
    scale = clampDisplayScaleInput(scale);
    if (!params_.setDisplayScaleAndIfChangedUpdateSizeAndEdgeInsets(
                   DisplayScale::createOrIfInvalidUseOne(scale), size_, contentInsets_))
    {
      return;
    }
    invalidateLayout();
  }

  void setVerticalAlignment(STULabelVerticalAlignment verticalAlignment) {
    checkNotFrozen();
    verticalAlignment = clampVerticalAlignmentInput(verticalAlignment);
    if (params_.verticalAlignment == verticalAlignment) return;
    params_.verticalAlignment = verticalAlignment;
    invalidateLayout();
  }


  // MARK: - STUTextFrameOptions properties

  Unretained<STUTextFrameOptions* __nonnull> textFrameOptions() {
    textFrameOptionsIsPrivate_ = false;
    STU_DEBUG_ASSERT(textFrameOptions_ != nil);
    return textFrameOptions_;
  }

  // MARK: - Properties that do not affect layout

  void setBackgroundColor(CGColor* __nullable backgroundColor) {
    checkNotFrozen();
    params_.setBackgroundColor(backgroundColor);
  }

  void setIsHighlighted(bool highlighted) {
    checkNotFrozen();
    params_.setIsHighlighted(highlighted);
  }

  void setHighlightStyle(STUTextHighlightStyle* __unsafe_unretained highlightStyle) {
    checkNotFrozen();
    params_.setHighlightStyle(highlightStyle);
  }

  void setHighlightRange(NSRange range, STUTextRangeType rangeType) {
    checkNotFrozen();
    params_.setHighlightRange(range, rangeType);
  }

  void setOverrideColorsApplyToHighlightedText(bool value) {
    checkNotFrozen();
    params_.setOverrideColorsApplyToHighlightedText(value);
  }

  void setOverrideTextColor(UIColor* __unsafe_unretained color) {
    checkNotFrozen();
    params_.setOverrideTextColor(color);
  }

  void setOverrideLinkColor(UIColor* __unsafe_unretained color) {
    checkNotFrozen();
    params_.setOverrideLinkColor(color);
  }

  void setDrawingBlock(STULabelDrawingBlock __unsafe_unretained drawingBlock) {
    checkNotFrozen();
    params_.drawingBlock = drawingBlock;
  }

  void setDrawingBlockColorOptions(STULabelDrawingBlockColorOptions colorOptions) {
    checkNotFrozen();
    params_.drawingBlockColorOptions = clampLabelDrawingBlockColorOptions(colorOptions);
  }

  void setDrawingBlockImageBounds(STULabelDrawingBounds drawingBounds) {
    checkNotFrozen();
    params_.drawingBlockImageBounds = clampLabelDrawingBounds(drawingBounds);
  }

  void setClipsContentToBounds(bool clipsContentToBounds) {
    checkNotFrozen();
    params_.clipsContentToBounds = clipsContentToBounds;
  }

  void setNeverUsesGrayscaleBitmapFormat(bool neverUsesGrayscaleBitmapFormat) {
    checkNotFrozen();
    params_.neverUseGrayscaleBitmapFormat = neverUsesGrayscaleBitmapFormat;
  }

  void setNeverUsesExtendedRGBBitmapFormat(bool neverUsesExtendedRGBBitmapFormat) {
    checkNotFrozen();
    params_.neverUsesExtendedRGBBitmapFormat = neverUsesExtendedRGBBitmapFormat;
    params_.explicitlySet.neverUsesExtendedRGBBitmapFormat = true;
  }

  void setReleasesShapedStringAfterRendering(bool releasesShapedStringAfterRendering) {
    checkNotFrozen();
    params_.releasesShapedStringAfterRendering = releasesShapedStringAfterRendering;
    params_.explicitlySet.releasesShapedStringAfterRendering = true;
  }

  void setReleasesTextFrameAfterRendering(bool releasesTextFrameAfterRendering) {
    checkNotFrozen();
    params_.releasesTextFrameAfterRendering = releasesTextFrameAfterRendering;
    params_.explicitlySet.releasesTextFrameAfterRendering = true;
  }

  // MARK: - Getting layout information

  bool hasLayoutInfo() const { return hasLayoutInfo_; }

  CGSize sizeThatFits() {
    if (!hasLayoutInfo_) {
      layout();
    }
    return textFrameInfo_.sizeThatFits(contentInsets_, params_.displayScale());
  }

  STULabelLayoutInfo layoutInfo() {
    if (!hasLayoutInfo_) {
      layout();
    }
    return stuLabelLayoutInfo(textFrameInfo_, textFrameOriginInLayer_,
                              params_.displayScale());
  }

  bool tryGetSizeThatFitsAndLayoutInfo(CGSize* outSizeThatFits, STULabelLayoutInfo* outInfo) const {
    if (completedLayout()) {
      if (outSizeThatFits) {
        *outSizeThatFits = textFrameInfo_.sizeThatFits(contentInsets_, params_.displayScale());
      }
      if (outInfo) {
        *outInfo = stuLabelLayoutInfo(textFrameInfo_, textFrameOriginInLayer_,
                                      params_.displayScale());
      }
      return true;
    }
    return false;
  }

  Unretained<STUTextLinkArray* __nonnull> links() {
    if (!hasLayoutInfo_) {
      layout();
    }
    return links_ ?: emptySTUTextLinkArray();
  }

  bool hasTextFrame() const {
    return hasLayoutInfo_ && (!isFrozen_ || !params_.releasesTextFrameAfterRendering);
  }

  Unretained<STUTextFrame* __nonnull> textFrame() {
    if (!hasTextFrame()) {
      layout();
    }
    return stringIsEmpty_ ? emptySTUTextFrame().unretained : textFrame_;
  }

  // Published layout remains immutable until the main-thread handoff is complete.
  void releaseLayoutAfterRendering() {
    if (params_.releasesShapedStringAfterRendering) {
      shapedString_ = nil;
    }
    if (params_.releasesTextFrameAfterRendering && renderInfo_.mode != LabelRenderMode::tiledSublayer) {
      textFrame_ = nil;
    }
  }

  // MARK: - Starting the rendering

  void render() {
    if (!hasLayoutInfo_) {
      layout();
    }
    freeze();
    if (!stringIsEmpty_) {
      renderImage(nullptr);
      releaseLayoutAfterRendering();
      hasShapedString_ = !params_.releasesShapedStringAfterRendering;
    }
    isFinished_ = true;
  }

  void renderAsyncOnQueue(__nullable dispatch_queue_t queue) {
    if (!queue) {
      queue = dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0);
    }
    renderUsingScheduler([queue](void* context, dispatch_function_t function) {
      dispatch_async_f(queue, context, function);
    });
  }

  template <typename Scheduler>
    requires (isCallable<Scheduler, void(void*, void(*)(void*))>)
  void renderUsingScheduler(Scheduler&& scheduler) {
    if (stringIsEmpty_) {
      // No worker will deliver this result. Finish before a layer can register as a waiter.
      return render();
    }
    freeze();
    const dispatch_function_t function = hasLayoutInfo_ ? LabelRenderTask::run
        : hasShapedString_ ? LabelLayoutAndRenderTask::run
                           : LabelTextShapingAndLayoutAndRenderTask::run;
    hasShapedString_ &= !params_.releasesShapedStringAfterRendering;
    referers_.store(Referers::layerOrPrerenderer | Referers::task, std::memory_order_relaxed);
    std::forward<Scheduler>(scheduler)(this, function);
  }
};

} // stu_label
