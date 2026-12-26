// Copyright 2017–2018 Stephan Tolksdorf

#import "LabelParameters.hpp"

namespace stu_label {

NSAttributedString *attributedStringByAddingMissingLabelDefaults(
    NSAttributedString *__unsafe_unretained attributedString,
    FunctionRef<UIFont *()> defaultFont) NS_RETURNS_RETAINED
{
  const auto string = (__bridge CFAttributedStringRef)attributedString;
  const CFIndex length = sign_cast(attributedString.length);
  if (!length) return attributedString;

  const auto fontKey = (__bridge CFStringRef)NSFontAttributeName;
  const auto colorKey = (__bridge CFStringRef)NSForegroundColorAttributeName;
  CFRange run;
  const auto first = CFAttributedStringGetAttributes(string, 0, &run);
  if (run.length == length) {
    const bool hasFont = CFDictionaryGetValue(first, fontKey);
    const bool hasColor = CFDictionaryGetValue(first, colorKey);
    if (hasFont && hasColor) return attributedString;
    NSMutableDictionary *const style = [(__bridge NSDictionary *)first mutableCopy];
    if (!hasFont) style[NSFontAttributeName] = defaultFont();
    if (!hasColor) style[NSForegroundColorAttributeName] = UIColor.labelColor;
    return [[NSAttributedString alloc] initWithString:attributedString.string attributes:style];
  }

  NSMutableAttributedString *result = nil;
  // Find the first gap once per key. From there, skip unrelated changes
  // to links, emphasis, and the other default attribute.
  const auto fill = [&](CFStringRef key, CFIndex i, id value) {
    if (!result) result = [attributedString mutableCopy];
    for (CFRange gap; i < length; i = gap.location + gap.length) {
      if (!CFAttributedStringGetAttributeAndLongestEffectiveRange(string, i, key, {i, length - i}, &gap)) {
        [result addAttribute:(__bridge NSString *)key value:value
                       range:NSRange{sign_cast(i), sign_cast(gap.length)}];
      }
    }
  };
  CFIndex fontStart = length, colorStart = length;
  auto attrs = first;
  for (CFIndex i = 0;;) {
    if (fontStart == length && !CFDictionaryGetValue(attrs, fontKey)) fontStart = i;
    if (colorStart == length && !CFDictionaryGetValue(attrs, colorKey)) colorStart = i;
    i = run.location + run.length;
    if (i == length || (fontStart < length && colorStart < length)) break;
    attrs = CFAttributedStringGetAttributes(string, i, &run);
  }
  if (fontStart < length) fill(fontKey, fontStart, defaultFont());
  if (colorStart < length) fill(colorKey, colorStart, UIColor.labelColor);
  return result ? [result copy] : attributedString;
}

STU_NO_INLINE
void LabelParametersWithoutSize::ensureDrawingOptionsIsNotFrozen_slowPath()
{
  const bool wasNull = drawingOptions == nil;
  drawingOptions = STUTextFrameDrawingOptionsCopy(drawingOptions);
  if (wasNull) {
    drawingOptions->impl.setHighlightRange(NSRange{}, STURangeInTruncatedString);
  }
}

LabelParameters::ChangeStatus LabelParameters::setEdgeInsets(UIEdgeInsets edgeInsets)
{
  if (edgeInsets == UIEdgeInsets{}) {
    if (!edgeInsetsAreNonZero_) {
      return ChangeStatus::noChange;
    }
    edgeInsetsAreNonZero_ = false;
  } else {
    edgeInsets = roundLabelEdgeInsetsToScale(edgeInsets, displayScale_);
    const CGFloat edgesWidth = edgeInsets.left + edgeInsets.right;
    const CGFloat edgesHeight = edgeInsets.top + edgeInsets.bottom;
    if (STU_UNLIKELY(edgesWidth > size_.width || edgesHeight > size_.height)) {
      if (edgesWidth > size_.width) {
        edgeInsets.left *= (size_.width / edgesWidth);
        edgeInsets.right = size_.width - edgeInsets.left;
      }
      if (edgesHeight > size_.height) {
        edgeInsets.top *= (size_.height / edgesHeight);
        edgeInsets.bottom = size_.height - edgeInsets.top;
      }
      edgeInsets = roundLabelEdgeInsetsToScale(edgeInsets, displayScale_);
    }
    if (edgeInsets == edgeInsets_)
      return ChangeStatus::noChange;
    edgeInsetsAreNonZero_ = edgeInsets != UIEdgeInsets{};
  }
  edgeInsets_ = edgeInsets;
  return ChangeStatus::edgeInsetsChanged;
}

CGSize maxTextFrameSizeForLabelSize(CGSize size, const UIEdgeInsets &insets, const DisplayScale &scale)
{
  const UIEdgeInsets roundedInsets = roundLabelEdgeInsetsToScale(insets, scale);
  return {max(0.f, size.width - (roundedInsets.left + roundedInsets.right)),
          max(0.f, floorToScale(size.height, scale) - (roundedInsets.top + roundedInsets.bottom))};
}

} // namespace stu_label
