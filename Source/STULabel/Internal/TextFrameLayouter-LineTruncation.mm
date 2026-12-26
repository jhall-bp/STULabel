// Copyright 2016–2018 Stephan Tolksdorf

#import "TextFrameLayouter.hpp"

#import "LineTruncation.hpp"
#import "Once.hpp"
#import "UnicodeCodePointProperties.hpp"

#include "DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h"

namespace stu_label {

void TextFrameLayouter::addAttributesNotYetPresentInAttributedString(
    NSMutableAttributedString *const attributedString,
    const NSRange fullRange,
    NSDictionary<NSAttributedStringKey, id> *const attributes)
{
  [attributedString
      enumerateAttributesInRange:fullRange
                         options:NSAttributedStringEnumerationLongestEffectiveRangeNotRequired
                      usingBlock:^(NSDictionary<NSAttributedStringKey, id> *const __unsafe_unretained oldAttributes,
                                   const NSRange range,
                                   BOOL *) {
                        if (oldAttributes.count == 0) {
                          [attributedString setAttributes:attributes range:range];
                        } else {
                          NSMutableDictionary<NSAttributedStringKey, id> *const dict = [attributes mutableCopy];
                          [dict addEntriesFromDictionary:oldAttributes]; // We want to keep the oldAttributes.
                          [attributedString setAttributes:dict range:range];
                        }
                      }];
}

static NSDictionary<NSAttributedStringKey, id> *
getAttributesThatApplyToWholeRangeIgnoringTrailingWhitespace(const NSAttributedStringRef &attributedString,
                                                             const CTFont *__nullable font,
                                                             const Range<Int> fullRange,
                                                             // Here 'para' means 'text separated by line terminators'.
                                                             const Int firstParaStartIndex,
                                                             const Int firstParaTrailingWhitespaceIndex,
                                                             const Int secondParaStartIndex)
{
  STU_DEBUG_ASSERT(firstParaStartIndex <= fullRange.start);
  STU_DEBUG_ASSERT(fullRange.start <= firstParaTrailingWhitespaceIndex);
  STU_DEBUG_ASSERT(firstParaTrailingWhitespaceIndex <= secondParaStartIndex);
  Range<Int> attributesRange{uninitialized};
  NSDictionary<NSAttributedStringKey, id> *const attributes =
      attributedString.attributesAtIndex(fullRange.start, OutEffectiveRange{attributesRange});

  __block NSMutableDictionary<NSAttributedStringKey, id> *mutableAttributes = nil;

  if (attributesRange.end < fullRange.end) {
    const NSStringRef &string = attributedString.string;
    // Start and middle truncation can leave a visible suffix in this paragraph.
    const Int firstEnd = min(fullRange.end, firstParaTrailingWhitespaceIndex);
    [attributes enumerateKeysAndObjectsUsingBlock:^(
                    NSAttributedStringKey __unsafe_unretained key, id __unsafe_unretained value, BOOL *) {
      // A single attribute can span many paragraphs and unrelated style changes.
      // Check only the text after its last match, skipping trailing whitespace.
      Int matchedEnd = attributesRange.end;
      const auto matches = [&](Int start, Int end) {
        if (start >= end || matchedEnd >= end) return true;
        const id other = attributedString.attributeAtStartOf(
            key, {max(start, matchedEnd), fullRange.end}, OutEndOfLongestEffectiveRange{matchedEnd});
        return matchedEnd >= end && equal(value, other);
      };
      bool keep = matches(fullRange.start, firstEnd);
      for (Int i = secondParaStartIndex; keep && matchedEnd < fullRange.end && i < fullRange.end;) {
        // Resume at the start of the line containing the change. Whitespace
        // before the change can make the rest of that line insignificant.
        if (i < matchedEnd) {
          i = string.indexOfEndOfLastCodePointWhere({i, matchedEnd}, [](Char32 cp) {
            return cp <= 0xFFFF && isLineTerminator(static_cast<Char16>(cp));
          });
        }
        const Int end = string.indexOfFirstUTF16CharWhere({i, fullRange.end}, isLineTerminator);
        keep = matches(i, string.indexOfTrailingWhitespaceIn({i, end}));
        i = end + (string.hasCRLFAtIndex(end) ? 2 : 1);
      }
      if (!keep) {
        if (!mutableAttributes) mutableAttributes = [attributes mutableCopy];
        [mutableAttributes removeObjectForKey:key];
      }
    }];
  }
  CTFont *originalFont = (__bridge CTFont *)[(mutableAttributes ?: attributes) objectForKey:NSFontAttributeName];
  const bool needsFontAttribute = !originalFont;
  if (needsFontAttribute) {
    const Int i = fullRange.start - (fullRange.start > firstParaStartIndex);
    originalFont = (__bridge CTFont *)attributedString.attributeAtIndex(NSFontAttributeName, i);
    if (!originalFont) {
      originalFont = defaultCoreTextFont();
    }
  }
  const bool fontIsDifferent = font && font != originalFont && !CFEqual(font, originalFont);
  if (needsFontAttribute || fontIsDifferent) {
    if (!mutableAttributes) {
      mutableAttributes = [attributes mutableCopy];
    }
    if (fontIsDifferent) {
      // The original font will be the one assumed for the TextStyle.
      [mutableAttributes setObject:(__bridge UIFont *)originalFont forKey:STUOriginalFontAttributeName];
    }
    [mutableAttributes setObject:(__bridge UIFont *)(font ?: originalFont) forKey:NSFontAttributeName];
  }
  return mutableAttributes ?: attributes;
}

/// Returns the font with the most glyphs, or, in case of a tie, the font that is associated with
/// the least string index.
static CTFont *__nullable findMostCommonFont(const NSArrayRef<CTRun *> &runs, RunGlyphIndex start, RunGlyphIndex end)
{
  if (start.runIndex < 0)
    return nullptr;
  if (end.runIndex < 0) {
    end.runIndex = runs.count();
    end.glyphIndex = 0;
  }
  const Int lastRunIndex = end.runIndex - (end.glyphIndex == 0);
  if (start.runIndex == lastRunIndex) {
    return GlyphRunRef{runs[lastRunIndex]}.font();
  }
  // Instantiating another HashTable just for this function would be a bit wasteful. So we use a
  // simple LRU-sorted vector (whose implementation uses type-erased non-inline functions).
  struct Entry
  {
    CTFont *font;
    Int32 glyphCount;
    Int32 minStringIndex;
  };
  Vector<Entry, 7> lruTable;
  for (Int i = start.runIndex; i <= lastRunIndex; ++i) {
    const GlyphRunRef run = runs[i];
    CTFont *const font = run.font();
    if (!font)
      continue;
    const Int32 glyphCount = narrow_cast<Int32>((i == end.runIndex ? end.glyphIndex : run.count()) -
                                                (i == start.runIndex ? start.glyphIndex : 0));
    const Int32 stringIndex = narrow_cast<Int32>(run.stringRange().start);
    if (auto optIndex = lruTable.indexWhere([&](auto p) { return p.font == font; })) {
      Int index = *optIndex;
      Entry e = lruTable[index];
      e.glyphCount += glyphCount;
      e.minStringIndex = min(e.minStringIndex, stringIndex);
      for (; index != 0; --index) {
        lruTable[index] = lruTable[index - 1];
      }
      lruTable[0] = e;
    } else {
      lruTable.insert(0, Entry{.font = font, .glyphCount = narrow_cast<Int32>(glyphCount), .minStringIndex = stringIndex});
    }
  }
  if (lruTable.isEmpty())
    return nullptr;
  auto mc = lruTable[0];
  for (const auto &e : lruTable[{1, $}]) {
    if (e.glyphCount < mc.glyphCount || (e.glyphCount == mc.glyphCount && e.minStringIndex > mc.minStringIndex)) {
      continue;
    }
    mc = e;
  }
  return mc.font;
}

void TextFrameLayouter::truncateLine(TextFrameLine &line,
                                     Int32 stringEndIndex,
                                     Range<Int32> originalTruncatableRange,
                                     CTLineTruncationType truncationMode,
                                     NSAttributedString *__unsafe_unretained __nullable truncationToken,
                                     __unsafe_unretained __nullable STUTruncationRangeAdjuster truncationRangeAdjuster,
                                     STUTextFrameParagraph &para,
                                     TextStyleBuffer &tokenStyleBuffer) const
{
  const Int32 paraTerminatorIndex = para.rangeInOriginalString.end - para.paragraphTerminatorInOriginalStringLength;
  const Int32 start = line.rangeInOriginalString.start;
  STU_DEBUG_ASSERT(stringEndIndex >= paraTerminatorIndex);
  line.isFollowedByTerminatorInOriginalString = para.paragraphTerminatorInOriginalStringLength != 0;
  const Int32 firstBreak = stringParas()[para.paragraphIndex].firstLineTerminatorIndex;
  const Int maxEnd = start <= firstBreak
                         ? min(firstBreak, paraTerminatorIndex)
                         : attributedString_.string.indexOfFirstUTF16CharWhere({start, paraTerminatorIndex}, isLineTerminator);
  const Int terminatorEndIndex = maxEnd == paraTerminatorIndex
                                     ? para.rangeInOriginalString.end
                                     : maxEnd + 1; // The line-only terminator can't be "\r\n".
  const bool isSingleLineTruncation = maxEnd == paraTerminatorIndex && stringEndIndex <= para.rangeInOriginalString.end;
  const Int end = attributedString_.string.indexOfTrailingWhitespaceIn({start, maxEnd});
  const Range<Int> untruncatedRange = {start, end};
  CTLine *untruncatedLine = untruncatedRange.isEmpty()
                                ? nullptr
                                : CTTypesetterCreateLineWithOffset(typesetter_, untruncatedRange, lineHeadIndent_);
  const Float64 untruncatedWidth = typographicWidth(untruncatedLine);
  if (STU_UNLIKELY(untruncatedLine && untruncatedWidth == 0)) {
    CFRelease(untruncatedLine);
    untruncatedLine = nullptr;
  }
  const auto keepOriginalLine = [&] {
    line.init_step2(
        TextFrameLine::InitStep2Params{.rangeInOriginalStringEnd = end,
                                       .rangeInTruncatedStringCount = untruncatedRange.count(),
                                       .trailingWhitespaceInTruncatedStringLength = terminatorEndIndex - end,
                                       .ctLine = untruncatedLine,
                                       .width = untruncatedWidth});
  };
  if (!isSingleLineTruncation) {
    truncationMode = kCTLineTruncationEnd;
  } else if (untruncatedWidth <= lineMaxWidth_) {
    return keepOriginalLine();
  }

  const auto untruncatedRuns = glyphRuns(untruncatedLine);
  const TruncatableTextLine truncatableTextLine = {
      .attributedString = attributedString_,
      .stringRange = untruncatedRange,
      .runs = untruncatedRuns,
      .width = untruncatedWidth,
      .isRightToLeftLine = untruncatedRuns.count() == 1   ? GlyphRunRef{untruncatedRuns[0]}.isRightToLeft()
                           : untruncatedRuns.count() == 0 ? para.baseWritingDirection != STUWritingDirectionLeftToRight
                                                          : GlyphRunRef{untruncatedRuns[0]}.stringRange().start >
                                                                GlyphRunRef{untruncatedRuns[$ - 1]}.stringRange().start,
      .truncatableStringRange = untruncatedRange.intersection(originalTruncatableRange)};

  Int32 tokenLength;
  UTF16Char tokenChar = 0x2026; ///< Only meaningful if tokenLength == 1.
  bool firstTokenCharHasFontAttribute = false;
  if (!truncationToken) {
    tokenLength = 1;
  } else {
    const UInt length = truncationToken.length;
    if (0 < length && length < 4096) {
      tokenLength = narrow_cast<Int32>(length);
      if (length == 1) {
        tokenChar = [truncationToken.string characterAtIndex:0];
        firstTokenCharHasFontAttribute = !![truncationToken attribute:NSFontAttributeName atIndex:0 effectiveRange:nil];
      }
    } else {
      truncationToken = nil;
      tokenLength = 1;
    }
  }

  // The initial attributes dictionary is just a guess.
  NSDictionary<NSAttributedStringKey, id> *tokenAttributes =
      attributedString_.attributesAtIndex(truncationMode != kCTLineTruncationEnd ? start : max(end - 1, start));
  NSAttributedString *token = nil;
  STUWritingDirection tokenBaseWritingDirection{truncatableTextLine.isRightToLeftLine};

  CTLine *tokenLine = nullptr;
  Float64 tokenWidth = 0;

  /// The excised range for which the tokenAttributes were computed. We use this to avoid
  /// recomputing the attributes when possible.
  Range<Int> tokenAttributesExcisedRange{-1, -1};

  Range<Int> excisedRange{uninitialized};
  Float64 lineWidth;
  Float64 leftPartWidth;
  Float64 rightPartXOffset;
  RunGlyphIndex leftPartEnd;
  RunGlyphIndex rightPartStart;
  bool keepUntruncated;

  // Inheriting a different font can change the excision and hence the next font.
  // Keep the immutable token and its measured line together even if they oscillate.
  constexpr int maxTokenMeasurements = 3;
  for (int pass = 1;; ++pass) {
    NSAttributedString *candidate;
    if (!truncationToken) {
      candidate = [[NSAttributedString alloc] initWithString:@"…" attributes:tokenAttributes];
    } else {
      NSMutableAttributedString *const mutableToken = [truncationToken mutableCopy];
      if (tokenAttributes) {
        addAttributesNotYetPresentInAttributedString(mutableToken, NSRange{0, sign_cast(tokenLength)}, tokenAttributes);
      }
      NSParagraphStyle *__unsafe_unretained paraStyle;
      if (tokenBaseWritingDirection == STUWritingDirectionLeftToRight) {
        STU_STATIC_CONST_ONCE(NSParagraphStyle *, ltrStyle, ([] {
                                NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
                                style.baseWritingDirection = NSWritingDirectionLeftToRight;
                                return style;
                              }()));
        paraStyle = ltrStyle;
      } else {
        // TODO: Add radar numbers for CoreText RTL bugs.
        STU_STATIC_CONST_ONCE(NSParagraphStyle *, rtlStyle, ([] {
                                NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
                                style.baseWritingDirection = NSWritingDirectionRightToLeft;
                                return style;
                              }()));
        paraStyle = rtlStyle;
      }
      [mutableToken addAttribute:NSParagraphStyleAttributeName value:paraStyle range:NSRange(Range{0, tokenLength})];
      candidate = mutableToken;
    }
    if (tokenLine) {
      if ([token isEqualToAttributedString:candidate])
        break;
      CFRelease(tokenLine);
    }
    token = truncationToken ? [candidate copy] : candidate;
    tokenLine = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)token);
    STU_ASSERT(tokenLine);
    const Float64 previousTokenWidth = tokenWidth;
    tokenWidth = typographicWidth(tokenLine);
    // If the width didn't change, the truncation range and thus the attributes won't change either.
    if (pass > 1 && tokenWidth == previousTokenWidth)
      break;
    if (tokenWidth >= lineMaxWidth_) {
      if (isSingleLineTruncation && tokenWidth >= untruncatedWidth) {
        CFRelease(tokenLine);
        return keepOriginalLine();
      }
      // Prefer an oversized token to no indication of truncation.
      rightPartXOffset = 0;
      leftPartEnd = rightPartStart = RunGlyphIndex{-1, -1};
      excisedRange = Range{start, stringEndIndex};
      keepUntruncated = false;
      lineWidth = tokenWidth;
      leftPartWidth = 0;
      tokenBaseWritingDirection = para.baseWritingDirection;
    } else {
      keepUntruncated = true;
      const Float64 availableWidth = lineMaxWidth_ - tokenWidth;
      if (availableWidth >= untruncatedWidth) {
        // We can get here if the stringRange contains multiple line terminators and the first line
        // isn't long.
        STU_ASSERT(truncationMode == kCTLineTruncationEnd);
        excisedRange = Range{end, stringEndIndex};
        lineWidth = narrow_cast<Float32>(untruncatedWidth + tokenWidth);
        tokenBaseWritingDirection = para.baseWritingDirection;
        // We shouldn't have to adjust the kerning between the line and the token here.
        // An empty first line has no original runs on either side of the token.
        if (!untruncatedLine || para.baseWritingDirection == STUWritingDirectionLeftToRight) {
          leftPartWidth = narrow_cast<Float32>(untruncatedWidth);
          rightPartXOffset = 0;
          leftPartEnd = rightPartStart = RunGlyphIndex{-1, -1};
        } else {
          leftPartWidth = 0;
          rightPartXOffset = tokenWidth;
          leftPartEnd = rightPartStart = RunGlyphIndex{0, 0};
        }
      } else { // availableWidth < untruncatedWidth
        tokenBaseWritingDirection = STUWritingDirection{truncatableTextLine.isRightToLeftLine};
        const ExcisedGlyphRange span = findRangeToExciseForTruncation(
            truncatableTextLine,
            truncationMode,
            availableWidth,
            truncationRangeAdjuster
#if STU_TRUNCATION_TOKEN_KERNING
            ,
            TokenForKerningPurposes{glyphRuns(tokenLine), tokenWidth, NSAttributedStringRef{token}}
#endif
        );
        excisedRange = span.stringRange;
        if (excisedRange.end == end) {
          excisedRange.end = stringEndIndex;
        }
        lineWidth = span.adjustedWidthLeftOfExcision + span.adjustedWidthRightOfExcision + tokenWidth;
        leftPartWidth = span.adjustedWidthLeftOfExcision;
        rightPartXOffset = lineWidth - untruncatedWidth;
        leftPartEnd = span.start;
        rightPartStart = span.end;
      }
    }
    if (pass == maxTokenMeasurements || excisedRange.isEmpty())
      break;
    if (excisedRange != tokenAttributesExcisedRange) {
      // For single character tokens we prefer the font most frequently occurring in the excised
      // glyph run range (which may differ from any font in the attributed string due to font
      // substitution). This way we get e.g. the ellipsis character from the Hiragino font when
      // truncating Japanese text set in the system font.
      CTFont *font = nullptr;
      if (tokenLength == 1 && !firstTokenCharHasFontAttribute) {
        font = findMostCommonFont(untruncatedRuns, leftPartEnd, rightPartStart);
        if (font) {
          // Check that the font has a glyph for the token character.
          CGGlyph glyph;
          if (!CTFontGetGlyphsForCharacters(font, &tokenChar, &glyph, 1)) {
            font = nullptr;
          }
        }
      }
      tokenAttributes = getAttributesThatApplyToWholeRangeIgnoringTrailingWhitespace(
          attributedString_, font, excisedRange, para.rangeInOriginalString.start, end, terminatorEndIndex);
      tokenAttributesExcisedRange = excisedRange;
    }
  }

  // Unfortunately, Clang's analysis currently can't handle the loop properly.
  STU_DISABLE_CLANG_WARNING("-Wconditional-uninitialized")
  // clang analyzer false positive
  if (!keepUntruncated && untruncatedLine) {
    CFRelease(untruncatedLine);
    untruncatedLine = nullptr;
  }

  const Int tokenStylesOffset = tokenStyleBuffer.data().count();
  const TextFlags tokenTextFlags = tokenStyleBuffer.encode(token);
  STU_DEBUG_ASSERT(!tokenStyleBuffer.needToFixAttachmentAttributes());
  para.truncationTokenLength = tokenLength;
  para.truncationToken = token;
  incrementRefCount(token);

  para.excisedRangeInOriginalString.start = narrow_cast<Int32>(excisedRange.start);
  para.excisedRangeInOriginalString.end = min(narrow_cast<Int32>(excisedRange.end), para.rangeInOriginalString.end);

  line.init_step2(TextFrameLine::InitStep2Params{
      .rangeInOriginalStringEnd = end,
      .rangeInTruncatedStringCount =
          untruncatedRange.count() - (min(end, excisedRange.end) - excisedRange.start) + tokenLength,
      .trailingWhitespaceInTruncatedStringLength = max(0, terminatorEndIndex - max(excisedRange.end, end)),
      .ctLine = untruncatedLine,
      .width = lineWidth,
      .token = {.isRightToLeftLine = truncatableTextLine.isRightToLeftLine,
                .leftPartEnd = leftPartEnd,
                .rightPartStart = rightPartStart,
                .leftPartWidth = leftPartWidth,
                .rightPartXOffset = rightPartXOffset,
                .tokenCTLine = tokenLine,
                .tokenWidth = tokenWidth,
                .tokenTextFlags = tokenTextFlags,
                .tokenStylesOffset = tokenStylesOffset}});

  STU_REENABLE_CLANG_WARNING
  // clang analyzer false positive: Potential leak of 'tokenLine' and 'untruncatedLine'
}

} // namespace stu_label
