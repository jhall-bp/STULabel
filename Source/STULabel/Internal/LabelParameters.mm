// Copyright 2017–2018 Stephan Tolksdorf

#import "LabelParameters.hpp"

namespace stu_label {

NSAttributedString *attributedStringByAddingMissingLabelDefaults(
    NSAttributedString *__unsafe_unretained attributedString,
    FunctionRef<UIFont *()> defaultFont)
{
  const auto string = (__bridge CFAttributedStringRef)attributedString;
  const CFIndex length = sign_cast(attributedString.length);
  const auto fontKey = (__bridge CFStringRef)NSFontAttributeName;
  const auto colorKey = (__bridge CFStringRef)NSForegroundColorAttributeName;
  NSMutableAttributedString *result = nil;
  const auto addDefault = [&](CFStringRef key, CFRange range) {
    if (!result) result = [attributedString mutableCopy];
    id value = key == fontKey ? defaultFont() : UIColor.labelColor;
    [result addAttribute:(__bridge NSString *)key value:value
                   range:NSRange{sign_cast(range.location), sign_cast(range.length)}];
  };

  // Check both attributes together while the text style changes from run to run.
  CFIndex start = 0;
  CFTypeRef previousFont = nullptr;
  CFTypeRef previousColor = nullptr;
  while (start < length) {
    CFRange range;
    const auto attributes = CFAttributedStringGetAttributes(string, start, &range);
    const auto font = CFDictionaryGetValue(attributes, fontKey);
    const auto color = CFDictionaryGetValue(attributes, colorKey);
    const CFIndex end = range.location + range.length;
    if (!font || !color) {
      if (end < length) break;
      // The final run includes the common case of a single style for the whole string.
      const CFRange suffix{start, length - start};
      if (!font) addDefault(fontKey, suffix);
      if (!color) addDefault(colorKey, suffix);
    }
    start = end;
    if (font == previousFont && color == previousColor) break;
    previousFont = font;
    previousColor = color;
  }

  // A gap or repeated style can span many unrelated changes (e.g. links or underlines).
  // Use the longest range of each key so each missing span needs just one edit.
  for (const auto key : {fontKey, colorKey}) {
    for (CFIndex i = start; i < length;) {
      CFRange range;
      if (!CFAttributedStringGetAttributeAndLongestEffectiveRange(
              string, i, key, CFRange{i, length - i}, &range)) {
        addDefault(key, range);
      }
      i = range.location + range.length;
    }
  }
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
