// Copyright 2017–2018 Stephan Tolksdorf

#import "LabelPrerenderer.hpp"

namespace stu_label {

LabelPrerenderer::LabelPrerenderer(UITraitCollection *__unsafe_unretained traits)
    : LabelTextShapingAndLayoutAndRenderTask(Type::prerender)
{
  referers_.store(Referers::layerOrPrerenderer, std::memory_order_relaxed);
  params_.defaultBaseWritingDirection = stu_defaultBaseWritingDirection();
  textFrameOptions_ = defaultLabelTextFrameOptions().unretained;
  traitCollection_ = [traits copy];
  params_.setDisplayScale_assumingSizeAndEdgeInsetsAreAlreadyCorrectlyRounded(
      DisplayScale::createOrIfInvalidUseOne(clampDisplayScaleInput(traits.displayScale)));
  setUserInterfaceLayoutDirection(static_cast<UIUserInterfaceLayoutDirection>(traits.layoutDirection));
  setNeverUsesExtendedRGBBitmapFormat(traits.displayGamut == UIDisplayGamutSRGB);
}

STU_NO_INLINE STU_NO_RETURN void LabelPrerenderer::attemptedMutationOfFrozenObject()
{
  STU_CHECK_MSG(false, "ERROR: Attempted mutation of frozen STULabelPrerenderer object.");
}

void LabelPrerenderer::invalidateLayout_slowPath()
{
  // A fitted size is an output of the old layout, never the next layout's constraint.
  if (sizeOptions_) {
    params_.setSizeAndEdgeInsets(size_, contentInsets_);
  }
  textFrame_ = nil;
  links_ = nil;
  textFrameInfo_.isValid = false;
  hasLayoutInfo_ = false;
  completedLayout_.store(false, std::memory_order_relaxed);
}

void LabelPrerenderer::layout()
{
  checkNotFrozen();
  STU_DEBUG_ASSERT(!hasLayoutInfo_);
  if (!stringIsEmpty_) {
    if (!shapedString_) {
      createShapedString(nullptr);
      hasShapedString_ = true;
    }
    createTextFrame(nullptr); // Also calculates the layout info and links.
  } else {             // stringIsEmpty_
    textFrameInfo_ = LabelTextFrameInfo::empty;
    updateLayoutGeometry();
  }
  completedLayout_.store(true, std::memory_order_relaxed);
  hasLayoutInfo_ = true;
}

void LabelPrerenderer::registerWaitingLabelLayer(LabelLayer &label, STULabelPrerenderer *__unsafe_unretained owner)
{
  if (!label_) {
    label_ = &label;
    waitingOwner_ = owner;
  } else {
    WaitingLabelSetNode::get(label).previousLabel = label_;
    WaitingLabelSetNode::get(*label_).nextLabel = &label;
    label_ = &label;
  }
}

void LabelPrerenderer::deregisterWaitingLabelLayer(LabelLayer &label)
{
  WaitingLabelSetNode &node = WaitingLabelSetNode::get(label);
  LabelLayer *const previousLabel = node.previousLabel;
  if (previousLabel) {
    WaitingLabelSetNode::get(*previousLabel).nextLabel = node.nextLabel;
    node.previousLabel = nullptr;
  }
  if (node.nextLabel) {
    WaitingLabelSetNode::get(*node.nextLabel).previousLabel = previousLabel;
    node.nextLabel = nullptr;
  } else {
    STU_ASSERT(label_ == &label);
    label_ = previousLabel;
    if (!previousLabel) {
      waitingOwner_ = nil;
    }
  }
}

Optional<LabelLayer &> LabelPrerenderer::popLabelFromWaitingSet()
{
  LabelLayer *const label = label_;
  if (label) {
    STU_DEBUG_ASSERT(WaitingLabelSetNode::get(*label).nextLabel == nullptr);
    deregisterWaitingLabelLayer(*label);
  }
  return label;
}

} // namespace stu_label
