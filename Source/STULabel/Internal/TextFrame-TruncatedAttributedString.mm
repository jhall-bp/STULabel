// Copyright 2017–2018 Stephan Tolksdorf

#import "TextFrame.hpp"

namespace stu_label {

NSDictionary<NSString *, id> *__nullable TextFrame::attributesAt(TextFrameIndex index) const
{
  if (index.indexInTruncatedString == sign_cast(truncatedStringLength)) {
    return nil;
  }
  TruncationTokenIndex tti;
  const Range<Int32> range = rangeInOriginalString(index, Out{tti});
  if (!tti.truncationToken) {
    // An inserted hyphen takes the attributes immediately before its insertion point.
    return [originalAttributedString attributesAtIndex:sign_cast(range.start - index.isIndexOfInsertedHyphen)
                                        effectiveRange:nil];
  } else {
    return [tti.truncationToken attributesAtIndex:sign_cast(tti.indexInToken) effectiveRange:nil];
  }
}

static NSAttributedString *__nonnull createTruncatedAttributedString(const TextFrame &textFrame)
    NS_RETURNS_RETAINED
{
  const auto range = textFrame.rangeInOriginalString();
  NSAttributedString *__unsafe_unretained const source = textFrame.originalAttributedString;
  if (!(textFrame.flags & STUTextFrameIsTruncated)) {
    return [source attributedSubstringFromRange:NSRange(range)];
  }

  const auto paras = textFrame.paragraphs();
  const auto &last = paras[$ - 1];
  const auto &tail = paras[textFrame.lines()[$ - 1].paragraphIndex];
  const Int32 end = last.rangeInOriginalString.end;
  const Range<Int32> gap{tail.excisedRangeInOriginalString().start, last.excisedRangeInOriginalString().end};

  // Copy and edit ordinary labels. For a large final excision, copy only the
  // retained prefix and suffix so the hidden text and its styles stay untouched.
  constexpr Int32 largeExcisionLength = 12 * 1024;
  const bool omitTail = tail.truncationToken && gap.count() >= largeExcisionLength;
  const Int32 copyEnd = omitTail ? gap.start : end;
  NSMutableAttributedString *const result =
      textFrame.rangeInOriginalStringIsFullString && copyEnd == range.end
      ? [source mutableCopy]
      : [[source attributedSubstringFromRange:NSRange(Range{range.start, copyEnd})] mutableCopy];

  const auto *const limit = omitTail ? &tail : paras.end();
  for (auto *p = paras.begin(); p < limit; ++p) {
    if (!p->truncationToken && p->excisedRangeInOriginalString().isEmpty()) continue;
    const auto &final = p->lastParagraphOfExcision();
    const Int32 length = final.excisedRangeInOriginalString().end - p->excisedRangeInOriginalString().start;
    const NSRange edit{sign_cast(p->rangeOfTruncationTokenInTruncatedString().start), sign_cast(length)};
    if (p->truncationToken) {
      [result replaceCharactersInRange:edit withAttributedString:p->truncationToken];
    } else {
      [result deleteCharactersInRange:edit];
    }
    p = &final;
  }
  if (omitTail) {
    [result appendAttributedString:tail.truncationToken];
    if (gap.end < end) {
      [result appendAttributedString:[source attributedSubstringFromRange:NSRange(Range{gap.end, end})]];
    }
  }
  return [result copy];
}

Unretained<NSAttributedString * __nonnull> TextFrame::truncatedAttributedString() const
{
  if (!(flags & STUTextFrameIsTruncated) && rangeInOriginalStringIsFullString) {
    return originalAttributedString;
  }
  _Atomic(CFAttributedStringRef) *const pAttributedString =
      const_cast<_Atomic(CFAttributedStringRef) *>(&_truncatedAttributedString);
  if (atomic_load_explicit(pAttributedString, memory_order_relaxed)) {
    return (__bridge NSAttributedString *)atomic_load_explicit(pAttributedString, memory_order_acquire);
  }
  CFAttributedStringRef expected = nil;
  CFAttributedStringRef retained =
      (__bridge_retained CFAttributedStringRef)createTruncatedAttributedString(*this);
  if (atomic_compare_exchange_strong_explicit(
          pAttributedString, &expected, retained, memory_order_release, memory_order_acquire)) {
    return (__bridge NSAttributedString *)retained;
  } else {
    discard((__bridge_transfer NSAttributedString *)(retained)); // Release again.
    return (__bridge NSAttributedString *)expected;
  }
}

} // namespace stu_label
