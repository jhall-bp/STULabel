// Copyright 2017–2018 Stephan Tolksdorf

#include "LabelRenderTask.hpp"
#include "LabelPrerenderer.hpp"

namespace stu_label {

void LabelRenderTask::destroyAndDeallocate()
{
  switch (type_) {
  case Type::prerender:
    down_cast<LabelPrerenderer *>(this)->~LabelPrerenderer();
    break;
  case Type::textShapingAndLayoutAndRender:
    down_cast<LabelTextShapingAndLayoutAndRenderTask *>(this)->~LabelTextShapingAndLayoutAndRenderTask();
    break;
  case Type::layoutAndRender:
    down_cast<LabelLayoutAndRenderTask *>(this)->~LabelLayoutAndRenderTask();
    break;
  case Type::render:
    this->~LabelRenderTask();
    break;
  default:
    __builtin_trap();
  }
  free(this);
}

void LabelRenderTask::abandonedByLabel(LabelLayer &label)
{
  if (type_ != Type::prerender) {
    STU_DEBUG_ASSERT(label_ == &label);
    label_ = nullptr;
    cancel();
    releaseReference(Referers::layerOrPrerenderer);
  } else {
    down_cast<LabelPrerenderer &>(*this).deregisterWaitingLabelLayer(label);
  }
}

void LabelTextShapingAndLayoutAndRenderTask ::createShapedString(const STUCancellationFlag *__nullable cancellationFlag)
{
  const auto create = ^{
    // Layers already supply resolved attributes. A prerenderer keeps the caller's original text.
    NSAttributedString *__unsafe_unretained const source = attributedString_;
    NSAttributedString *const attributedString = type_ == Type::prerender
        ? attributedStringByAddingMissingLabelDefaults(source, [&] {
            return [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:traitCollection_];
          })
        : source;
    shapedString_ =
        STUShapedStringCreate(nil, attributedString, params_.defaultBaseWritingDirection, cancellationFlag);
  };
  if (traitCollection_) {
    [traitCollection_ performAsCurrentTraitCollection:create];
  } else {
    create();
  }
}

void LabelLayoutAndRenderTask::createTextFrame(const STUCancellationFlag *__nullable cancellationFlag)
{
  const auto create = ^{
    STU_DEBUG_ASSERT(shapedString_ && !textFrame_ && !links_);
    textFrame_ = STUTextFrameCreateWithShapedStringRange(
        shapedString_, NSRange{0, sign_cast(shapedString_->shapedString->stringLength)},
        params_.maxTextFrameSize(), params_.displayScale(), textFrameOptions_, cancellationFlag);
    if (!textFrame_) return;
    const TextFrame &textFrame = textFrameRef(textFrame_);
    textFrameInfo_ = labelTextFrameInfo(textFrame, params_.verticalAlignment, params_.displayScale());
    updateLayoutGeometry();
    if ((textFrameInfo_.flags & STUTextFrameHasLink) && type_ == Type::prerender) {
      links_ = STUTextLinkArrayCreateWithTextFrameOriginAndDisplayScale(
          textFrame, textFrameOriginInLayer_, TextFrameScaleAndDisplayScale{textFrame, params_.displayScale()});
    }
  };
  if (traitCollection_) {
    [traitCollection_ performAsCurrentTraitCollection:create];
  } else {
    create();
  }
}

void LabelRenderTask::renderImage(const STUCancellationFlag *__nullable cancellationFlag)
{
  if (traitCollection_) {
    [traitCollection_ performAsCurrentTraitCollection:^{
      renderImageInCurrentTraitCollection(cancellationFlag);
    }];
  } else {
    renderImageInCurrentTraitCollection(cancellationFlag);
  }
}

void LabelRenderTask::renderImageInCurrentTraitCollection(const STUCancellationFlag *__nullable cancellationFlag)
{
  STU_DEBUG_ASSERT(textFrame_);
  renderInfo_ = labelTextFrameRenderInfo(textFrame_,
                                         textFrameInfo_,
                                         textFrameOriginInLayer_,
                                         params_,
                                         allowExtendedRGBBitmapFormat_,
                                         true,
                                         cancellationFlag);
  // Measuring glyph bounds can take long enough for the request to be cancelled.
  if (renderInfo_.mode != LabelRenderMode::tiledSublayer && !renderingIsCancelled_) {
    image_ = createLabelTextFrameImage(textFrame_, renderInfo_, params_, cancellationFlag);
  }
}

void LabelTextShapingAndLayoutAndRenderTask::run(void *taskPointer)
{
  auto &task = *down_cast<LabelTextShapingAndLayoutAndRenderTask *>(taskPointer);
  if (!task.isCancelled_) {
    task.createShapedString(&task.isCancelled_);
    LabelLayoutAndRenderTask::run(&task);
    return;
  }
  task.releaseReference(Referers::task);
}

void LabelLayoutAndRenderTask::run(void *taskPointer)
{
  auto &task = *down_cast<LabelLayoutAndRenderTask *>(taskPointer);
  if (!task.isCancelled_) {
    task.createTextFrame(&task.isCancelled_);
  }
  if (task.textFrame_) {
    task.completedLayout_.store(true, std::memory_order_release);
    LabelRenderTask::run(&task);
    return;
  }
  task.releaseReference(Referers::task);
}

void LabelRenderTask::run(void *taskPointer)
{
  auto &task = *down_cast<LabelRenderTask *>(taskPointer);
  if (!task.renderingIsCancelled_) {
    task.renderImage(&task.renderingIsCancelled_);
    if (!task.renderingIsCancelled_) {
      dispatch_async_f(dispatch_get_main_queue(), &task, finish_onMainThread);
      return;
    }
  }
  task.releaseReference(Referers::task);
}

} // namespace stu_label
