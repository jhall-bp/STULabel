// Copyright 2026 Stephan Tolksdorf

#pragma once

#import "TextFrame.hpp"
#import "NSStringRef.hpp"

#import <UIKit/UITextInput.h>

#include <algorithm>
#include <map>
#include <memory>
#include <vector>

namespace stu_label {

// A displayed soft hyphen replaces its invisible source character. Only the
// inserted glyph supplies that character's geometry, including in mixed bidi text.
inline bool replacesSoftHyphen(const TextFrameLine &line, NSString *string) {
  return line.hasInsertedHyphen && [string characterAtIndex:line.rangeInTruncatedString.end - 1] == 0x00AD;
}

inline bool isMonotonicInParagraphDirection(CTRunStatus status, bool paragraphRTL) {
  return !(status & kCTRunStatusNonMonotonic) && bool(status & kCTRunStatusRightToLeft) == paragraphRTL;
}

// Ordinary trailing whitespace belongs to the visual line. Its hard break
// separates two lines, including when the break occupies two UTF-16 units.
inline NSUInteger lineEndExcludingTerminator(const STUTextFrameLine *line, NSString *string) {
  const NSUInteger whitespace = line->trailingWhitespaceInTruncatedStringLength;
  const NSUInteger end = line->rangeInTruncatedString.end + whitespace;
  if (whitespace == 0)
    return end;
  const unichar last = [string characterAtIndex:end - 1];
  if (!isLineTerminator(last))
    return end;
  return end - 1 - (last == '\n' && whitespace > 1 && [string characterAtIndex:end - 2] == '\r');
}

// One visual stop may represent both affinities at an ordinary character boundary.
// At bidi boundaries the distinct logical positions remain separate, even at equal x.
struct TextInputCaret {
  NSUInteger index;
  CGFloat x;
  UITextStorageDirection affinity;
  bool hasBothAffinities = false;
  enum : uint8_t { leftSide = 1, rightSide = 2 };
  uint8_t glyphSides = 0;
  uint8_t runsOpposingParagraph = 0;

  UITextStorageDirection affinityForMovement(bool right) const {
    return !right && hasBothAffinities
               ? (affinity == UITextStorageDirectionForward ? UITextStorageDirectionBackward : UITextStorageDirectionForward)
               : affinity;
  }
};

struct TextInputGraphemeCache {
  CFString *source = nullptr; // The document generation owns the source through its text frame.
  RegionalIndicatorRunCache regionalIndicators;
};

class TextInputLineCarets {
  struct LogicalPosition {
    NSUInteger key;
    size_t visualIndex;
  };
  std::vector<LogicalPosition> logicalPositions_;

public:
  std::vector<TextInputCaret> visual;
  bool needsVisualTokenizerLookup;

  TextInputLineCarets(const TextFrameLine &line, NSString *string, TextInputGraphemeCache &graphemeCache)
      : needsVisualTokenizerLookup{line._tokenCTLine != nullptr} {
    ThreadLocalArenaAllocator::InitialBuffer<2048> buffer;
    ThreadLocalArenaAllocator allocator{Ref{buffer}};
    const bool hasVisibleSoftHyphen = replacesSoftHyphen(line, string);
    const auto append = [](std::vector<TextInputCaret> &carets, NSUInteger index, CGFloat x, bool leading,
                           uint8_t glyphSides = 0, bool opposite = false) {
      carets.push_back({.index = index, .x = x,
                        .affinity = leading ? UITextStorageDirectionForward : UITextStorageDirectionBackward,
                        .glyphSides = glyphSides,
                        .runsOpposingParagraph = static_cast<uint8_t>(opposite ? glyphSides : 0)});
    };
    struct Cluster {
      Range<Float64> x;
      bool leftToRight;
    };
    // A grapheme can span multiple glyphs or runs. Collect its outer bounds before
    // emitting its two edges, using only the spans that the renderer actually draws.
    std::map<std::pair<Int, Int>, Cluster> clusters;
    const auto addCluster = [&](Range<Int> range, Range<Float64> x, bool leftToRight) {
      if (range.isEmpty())
        return;
      auto [it, inserted] = clusters.try_emplace(std::pair{range.start, range.end}, Cluster{x, leftToRight});
      if (!inserted)
        it->second.x = it->second.x.convexHull(x);
    };
    const bool paragraphRTL = line.paragraphBaseWritingDirection == STUWritingDirectionRightToLeft;
    Int32 previousBoundary = paragraphRTL ? line.rangeInOriginalString.end : line.rangeInOriginalString.start;
    line.forEachStyledGlyphSpan(none, [&](const StyledGlyphSpan &span, const TextStyle &, Range<Float64> spanX) {
      if (span.part == TextLinePart::insertedHyphen) {
        const NSRange range = [string rangeOfComposedCharacterSequenceAtIndex:line.rangeInTruncatedString.end - 1];
        addCluster(Range<Int>{range}, spanX, span.writingDirection() == STUWritingDirectionLeftToRight);
        return;
      }
      const GlyphSpan glyphs = span.glyphSpan;
      if (glyphs.isEmpty())
        return;
      const auto status = glyphs.run().status();
      const bool leftToRight = !(status & kCTRunStatusRightToLeft);
      needsVisualTokenizerLookup |= !isMonotonicInParagraphDirection(status, paragraphRTL)
          || (paragraphRTL ? span.stringRange.end > previousBoundary : span.stringRange.start < previousBoundary);
      previousBoundary = paragraphRTL ? span.stringRange.start : span.stringRange.end;
      const auto indices = glyphs.stringIndicesArray();
      // Sorting just the visible indices also handles non-monotonic runs without
      // repeatedly scanning the full (potentially mostly truncated) Core Text run.
      std::vector<Int> boundaries(indices.begin(), indices.end());
      boundaries.push_back(span.stringRange.end);
      std::sort(boundaries.begin(), boundaries.end());
      const NSStringRef source{span.attributedString.string};
      if (graphemeCache.source != source) {
        graphemeCache.source = source;
        graphemeCache.regionalIndicators = {};
      }
      // A grapheme may cross a run boundary. Clip only to the visible line part.
      Range<Int> visibleRange{0, source.count()};
      if (span.part == TextLinePart::originalString) {
        visibleRange = Range<Int>{line.rangeInOriginalString};
        visibleRange.end -= hasVisibleSoftHyphen;
        const Range<Int> excised{span.paragraph->excisedRangeInOriginalString()};
        if (span.stringRange.start < excised.start)
          visibleRange.end = min(visibleRange.end, excised.start);
        else
          visibleRange.start = max(visibleRange.start, excised.end);
      }
      Float64 x = spanX.start;
      for (Int i = 0; i < glyphs.count(); ++i) {
        const Float64 nextX = i + 1 == glyphs.count() ? spanX.end
            : min(x + glyphs[{i, Count{1}}].typographicWidth(), spanX.end);
        const auto end = std::upper_bound(boundaries.begin(), boundaries.end(), indices[i]);
        if (end == boundaries.end()) {
          x = nextX;
          continue;
        }
        const Range<Int> glyphRange{indices[i], *end};
        Array<Range<Int>, Fixed, 16> ranges;
        const Int count = source.copyRangesOfGraphemeClustersSkippingTrailingIgnorables(
            glyphRange, ranges, &graphemeCache.regionalIndicators);
        Array<CGFloat, Fixed, 15> offsets;
        const bool split = count > 1 && count <= ranges.count()
            && glyphRange.contains(ranges[0]) && glyphRange.contains(ranges[count - 1])
            && glyphs.copyInnerCaretOffsetsForLigatureGlyphAtIndex(i, offsets[{0, count - 1}]);
        const auto add = [&](Range<Int> range, Range<Float64> bounds) {
          StyledGlyphSpan part = span;
          part.stringRange = Range<Int32>{range.intersection(visibleRange)};
          addCluster(Range<Int>{part.rangeInTruncatedString()}, bounds, leftToRight);
        };
        if (count <= ranges.count()) {
          Float64 startX = x;
          for (Int j = 0; j < count; ++j) {
            const Float64 endX = split && j + 1 < count ? min(x + offsets[j], nextX) : nextX;
            add(ranges[logicalLigatureClusterIndex(j, count, !leftToRight)], {startX, endX});
            if (split)
              startX = endX;
          }
        } else {
          add(glyphRange, {x, nextX});
        }
        x = nextX;
      }
    });
    const bool leftToRight = !paragraphRTL;
    for (const auto &[range, cluster] : clusters) {
      const bool hasWidth = !cluster.x.isEmpty();
      const bool opposite = cluster.leftToRight != leftToRight;
      append(visual, cluster.leftToRight ? range.first : range.second, cluster.x.start, cluster.leftToRight,
             hasWidth ? TextInputCaret::rightSide : 0, opposite);
      append(visual, cluster.leftToRight ? range.second : range.first, cluster.x.end, !cluster.leftToRight,
             hasWidth ? TextInputCaret::leftSide : 0, opposite);
    }

    // STULabel does not draw trailing whitespace. Its insertion positions belong
    // at the logical end of the line, rather than having no caret rectangle.
    const CGFloat trailingX = leftToRight ? line.width : 0;
    if (line.trailingWhitespaceInTruncatedStringLength > 0) {
      const NSStringRef source{string};
      const Int end = line.rangeInTruncatedString.end + line.trailingWhitespaceInTruncatedStringLength;
      std::vector<TextInputCaret> trailing;
      for (Int index = line.rangeInTruncatedString.end; index < end;) {
        const Int next = min(source.endIndexOfGraphemeClusterAt(index), end);
        append(trailing, index, trailingX, true);
        // The offset after a hard break belongs to the next line, including for hit testing.
        if (next < end || line.isLastLine || sign_cast(next) == lineEndExcludingTerminator(&line, string))
          append(trailing, next, trailingX, false);
        index = next;
      }
      if (leftToRight) {
        visual.insert(visual.end(), trailing.begin(), trailing.end());
      } else {
        visual.insert(visual.begin(), trailing.rbegin(), trailing.rend());
      }
    }
    if (visual.empty())
      visual.push_back({(NSUInteger)line.rangeInTruncatedString.start, trailingX, UITextStorageDirectionForward});

    // Keep the adjoining edges in visual order at bidi boundaries and zero-width characters.
    std::stable_sort(visual.begin(), visual.end(), [](const auto &a, const auto &b) { return a.x < b.x; });
    size_t count = 0;
    for (const auto caret : visual) {
      if (count && visual[count - 1].index == caret.index && visual[count - 1].x == caret.x) {
        visual[count - 1].hasBothAffinities |= visual[count - 1].affinity != caret.affinity;
        visual[count - 1].glyphSides |= caret.glyphSides;
        visual[count - 1].runsOpposingParagraph |= caret.runsOpposingParagraph;
      } else {
        visual[count++] = caret;
      }
    }
    visual.resize(count);
    logicalPositions_.reserve(2 * count);
    for (size_t i = 0; i < count; ++i) {
      const auto &caret = visual[i];
      logicalPositions_.push_back({2 * caret.index + (caret.affinity == UITextStorageDirectionBackward), i});
      if (caret.hasBothAffinities)
        logicalPositions_.push_back({2 * caret.index + (caret.affinity != UITextStorageDirectionBackward), i});
    }
    std::sort(logicalPositions_.begin(), logicalPositions_.end(),
              [](const auto &a, const auto &b) { return a.key < b.key; });
  }

  size_t visualIndex(NSUInteger index, UITextStorageDirection affinity) const {
    const NSUInteger key = 2 * index + (affinity == UITextStorageDirectionBackward);
    auto it = std::lower_bound(logicalPositions_.begin(), logicalPositions_.end(), key,
                              [](const auto &position, NSUInteger value) { return position.key < value; });
    if (it != logicalPositions_.end() && it->key / 2 == index)
      return it->visualIndex;
    if (it != logicalPositions_.begin() && (it - 1)->key / 2 == index)
      return (it - 1)->visualIndex;
    // UITextInput also permits UTF-16 offsets inside a composed character.
    if (affinity == UITextStorageDirectionForward && it != logicalPositions_.begin())
      --it;
    else if (it == logicalPositions_.end())
      --it;
    return it->visualIndex;
  }

  const TextInputCaret &caretBorderingGlyph(size_t i, uint8_t side) const {
    const auto &caret = visual[i];
    if (!(caret.glyphSides & side) && caret.x > visual.front().x && caret.x < visual.back().x) {
      // At a bidi junction two storage offsets can occupy the same x. Start
      // from the offset of the glyph on the side requested by the tokenizer.
      while (i > 0 && visual[i - 1].x == caret.x)
        --i;
      for (; i < visual.size() && visual[i].x == caret.x; ++i) {
        if (visual[i].glyphSides & side)
          return visual[i];
      }
    }
    return caret;
  }
};

// The cache is owned by the immutable document generation and shared by its
// selection-only copies. It is populated only by UITextInput queries on the main thread.
// Share the RI run context across lines so a long wrapped run is scanned only once.
class TextInputCaretCache {
  std::map<int32_t, TextInputLineCarets> lines_;
  TextInputGraphemeCache graphemes_;

public:
  const TextInputLineCarets &forLine(const TextFrameLine &line, NSString *string) {
    return lines_.try_emplace(line.lineIndex, line, string, graphemes_).first->second;
  }
};

} // namespace stu_label
