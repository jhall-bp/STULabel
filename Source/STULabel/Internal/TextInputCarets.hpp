// Copyright 2026 Stephan Tolksdorf

#pragma once

#import "GlyphStringRanges.hpp"
#import "TextFrame.hpp"
#import "NSStringRef.hpp"

#import <UIKit/UITextInput.h>

#include <algorithm>
#include <map>
#include <memory>
#include <numeric>
#include <span>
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
  CGFloat x;
  UInt32 index; // A frame's UTF-16 length fits in Int32.
  bool leading;
  bool hasBothAffinities = false;
  enum : uint8_t { leftSide = 1, rightSide = 2 };
  uint8_t glyphSides = 0;
  uint8_t runsOpposingParagraph = 0;

  UITextStorageDirection affinityForMovement(bool right) const {
    const bool forward = hasBothAffinities && !right ? !leading : leading;
    return forward ? UITextStorageDirectionForward : UITextStorageDirectionBackward;
  }

  bool supports(UITextStorageDirection affinity) const {
    return hasBothAffinities || leading == (affinity == UITextStorageDirectionForward);
  }
};

struct TextInputGraphemeCache {
  CFString *source = nullptr; // The document generation owns the source through its text frame.
  RegionalIndicatorRunCache regionalIndicators;
};

class TextInputLineCarets {
  // In an ordinary line, visual order already gives us a binary-searchable
  // index in one direction. Only reordered lines need an explicit permutation.
  std::vector<UInt32> logicalOrder_;
  bool rtl_;
  bool hasOverlappingClusters_ = false;

  size_t visualIndexInStorageOrder(size_t i) const {
    if (!logicalOrder_.empty())
      return logicalOrder_[i];
    return rtl_ ? visual.size() - 1 - i : i;
  }

  struct Cluster {
    Range<Int32> range;
    Range<Float64> x;
    bool leftToRight;
  };

  void collectClusters(const TextFrameLine &line, NSString *string, TextInputGraphemeCache &graphemeCache,
                       TempVector<Cluster> &clusters) {
    const bool hasVisibleSoftHyphen = replacesSoftHyphen(line, string);
    const auto addCluster = [&](Range<Int32> range, Range<Float64> x, bool leftToRight) {
      if (!range.isEmpty())
        clusters.append(Cluster{range, x, leftToRight});
    };
    Int32 previousBoundary = rtl_ ? line.rangeInOriginalString.end : line.rangeInOriginalString.start;
    line.forEachStyledGlyphSpan(none, [&](const StyledGlyphSpan &span, const TextStyle &, Range<Float64> spanX) {
      if (span.part == TextLinePart::insertedHyphen) {
        const NSRange range = [string rangeOfComposedCharacterSequenceAtIndex:line.rangeInTruncatedString.end - 1];
        addCluster(Range<Int32>{range}, spanX, span.writingDirection() == STUWritingDirectionLeftToRight);
        return;
      }
      const GlyphSpan glyphs = span.glyphSpan;
      if (glyphs.isEmpty())
        return;
      const auto status = glyphs.run().status();
      const bool leftToRight = !(status & kCTRunStatusRightToLeft);
      needsVisualTokenizerLookup |= !isMonotonicInParagraphDirection(status, rtl_)
          || (rtl_ ? span.stringRange.end > previousBoundary : span.stringRange.start < previousBoundary);
      previousBoundary = rtl_ ? span.stringRange.start : span.stringRange.end;
      GlyphStringRanges glyphRanges{glyphs, span.stringRange.end, status};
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
      const Int32 offset = span.rangeInTruncatedString().start - span.stringRange.start;
      Float64 x = spanX.start;
      for (Int i = 0; i < glyphs.count(); ++i) {
        const Float64 nextX = i + 1 == glyphs.count() ? spanX.end
            : min(x + glyphs[{i, Count{1}}].typographicWidth(), spanX.end);
        const Range<Int> glyphRange = glyphRanges[i];
        if (glyphRange.isEmpty()) {
          x = nextX;
          continue;
        }
        Array<Range<Int>, Fixed, 16> ranges;
        const Int count = source.copyRangesOfGraphemeClustersSkippingTrailingIgnorables(
            glyphRange, ranges, &graphemeCache.regionalIndicators);
        Array<CGFloat, Fixed, 15> offsets;
        const bool split = count > 1 && count <= ranges.count()
            && glyphRange.contains(ranges[0]) && glyphRange.contains(ranges[count - 1])
            && glyphs.copyInnerCaretOffsetsForLigatureGlyphAtIndex(i, offsets[{0, count - 1}]);
        hasOverlappingClusters_ |= count > 1 && !split;
        const auto add = [&](Range<Int> range, Range<Float64> bounds) {
          addCluster(Range<Int32>{range.intersection(visibleRange)} + offset, bounds, leftToRight);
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
  }

  void append(NSUInteger index, CGFloat x, bool leading, uint8_t glyphSides = 0, bool opposite = false) {
    visual.push_back({.x = x, .index = static_cast<UInt32>(index), .leading = leading,
                      .glyphSides = glyphSides,
                      .runsOpposingParagraph = static_cast<uint8_t>(opposite ? glyphSides : 0)});
  }

  void appendClusters(TempVector<Cluster> &clusters) {
    // A grapheme can span several glyphs and even styles. Reordered marks
    // within a grapheme need no sort if the clusters themselves are ordered.
    const auto bySource = [this](const Cluster &a, const Cluster &b) {
      return rtl_ ? a.range.start > b.range.start : a.range.start < b.range.start;
    };
    if (needsVisualTokenizerLookup && !std::is_sorted(clusters.begin(), clusters.end(), bySource))
      std::stable_sort(clusters.begin(), clusters.end(), bySource);
    for (Int i = 0; i < clusters.count();) {
      Cluster c = clusters[i++];
      while (i < clusters.count() && clusters[i].range == c.range) {
        const Cluster &part = clusters[i++];
        // A zero-width joiner can land on the far side of a bidi run.
        // Only the visible glyphs determine the cluster's direction and edges.
        if (part.x.isEmpty())
          continue;
        if (c.x.isEmpty()) {
          c = part;
        } else {
          hasOverlappingClusters_ |= c.x.end < part.x.start;
          c.x = c.x.convexHull(part.x);
        }
      }
      const bool opposite = c.leftToRight == rtl_;
      append(c.leftToRight ? c.range.start : c.range.end, c.x.start, c.leftToRight,
             c.x.isEmpty() ? 0 : TextInputCaret::rightSide, opposite);
      append(c.leftToRight ? c.range.end : c.range.start, c.x.end, !c.leftToRight,
             c.x.isEmpty() ? 0 : TextInputCaret::leftSide, opposite);
    }
  }

  void appendWhitespace(const TextFrameLine &line, NSString *string) {
    // STULabel does not draw trailing whitespace. Its insertion positions belong
    // at the logical end of the line, rather than having no caret rectangle.
    const CGFloat x = rtl_ ? 0 : line.width;
    if (!line.trailingWhitespaceInTruncatedStringLength)
      return;
    const NSStringRef source{string};
    const Int end = line.rangeInTruncatedStringIncludingTrailingWhitespace().end;
    for (Int index = line.rangeInTruncatedString.end; index < end;) {
      const Int next = min(source.endIndexOfGraphemeClusterAt(index), end);
      append(index, x, true);
      // The position after a hard break belongs to the next line.
      if (next < end || line.isLastLine || sign_cast(next) == lineEndExcludingTerminator(&line, string))
        append(next, x, false);
      index = next;
    }
    if (rtl_)
      std::reverse(visual.begin(), visual.end());
  }

  void indexCarets() {
    // Preserve the two sides of bidi junctions and zero-width characters.
    const auto byX = [](const auto &a, const auto &b) { return a.x < b.x; };
    if (!std::is_sorted(visual.begin(), visual.end(), byX))
      std::stable_sort(visual.begin(), visual.end(), byX);
    size_t count = 0;
    for (const auto caret : visual) {
      if (count && visual[count - 1].index == caret.index && visual[count - 1].x == caret.x) {
        visual[count - 1].hasBothAffinities |= visual[count - 1].leading != caret.leading;
        visual[count - 1].glyphSides |= caret.glyphSides;
        visual[count - 1].runsOpposingParagraph |= caret.runsOpposingParagraph;
      } else {
        visual[count++] = caret;
      }
    }
    visual.resize(count);
    const auto outOfOrder = [this](const auto &a, const auto &b) {
      return rtl_ ? a.index <= b.index : a.index >= b.index;
    };
    if (std::adjacent_find(visual.begin(), visual.end(), outOfOrder) != visual.end()) {
      logicalOrder_.resize(count);
      std::iota(logicalOrder_.begin(), logicalOrder_.end(), 0u);
      std::sort(logicalOrder_.begin(), logicalOrder_.end(), [this](UInt32 a, UInt32 b) {
        return visual[a].index < visual[b].index;
      });
    }
  }

public:
  std::vector<TextInputCaret> visual;
  bool needsVisualTokenizerLookup;

  TextInputLineCarets(const TextFrameLine &line, NSString *string, TextInputGraphemeCache &graphemeCache)
  : rtl_{line.paragraphBaseWritingDirection == STUWritingDirectionRightToLeft},
    needsVisualTokenizerLookup{line._tokenCTLine != nullptr}
  {
    ThreadLocalArenaAllocator::InitialBuffer<2048> buffer;
    ThreadLocalArenaAllocator allocator{Ref{buffer}};
    TempVector<Cluster> clusters{MaxInitialCapacity{line.rangeInTruncatedString.end - line.rangeInTruncatedString.start}};
    collectClusters(line, string, graphemeCache, clusters);
    visual.reserve(2 * (clusters.count() + line.trailingWhitespaceInTruncatedStringLength));
    if (rtl_)
      appendWhitespace(line, string);
    appendClusters(clusters);
    if (!rtl_)
      appendWhitespace(line, string);
    if (visual.empty())
      append(line.rangeInTruncatedString.start, rtl_ ? 0 : line.width, true);
    indexCarets();
  }

  size_t lowerBound(NSUInteger index) const {
    size_t lo = 0, hi = visual.size();
    while (lo < hi) {
      const size_t mid = lo + (hi - lo) / 2;
      if (visual[visualIndexInStorageOrder(mid)].index < index)
        lo = mid + 1;
      else
        hi = mid;
    }
    return lo;
  }

  size_t visualIndex(NSUInteger index, UITextStorageDirection affinity) const {
    size_t lo = lowerBound(index);
    if (lo < visual.size() && visual[visualIndexInStorageOrder(lo)].index == index) {
      for (size_t i = lo; i < visual.size(); ++i) {
        const size_t j = visualIndexInStorageOrder(i);
        if (visual[j].index != index)
          break;
        if (visual[j].supports(affinity))
          return j;
      }
    } else if (lo && (affinity == UITextStorageDirectionForward || lo == visual.size())) {
      // A UTF-16 position inside a grapheme uses the enclosing cluster's edge.
      --lo;
    }
    return visualIndexInStorageOrder(lo);
  }

  const TextInputCaret &closestToX(CGFloat x) const {
    auto right = std::lower_bound(visual.begin(), visual.end(), x,
                                  [](const auto &caret, CGFloat x) { return caret.x < x; });
    // At coincident bidi edges choose the side bordering the glyph under the point.
    if (right == visual.begin() || (right != visual.end() && right->x - x <= x - (right - 1)->x))
      return *right;
    return *(right - 1);
  }

  // When storage order follows the line direction, two searches delimit
  // all possible visual stops. A bidi selection can have disjoint intervals.
  std::span<const TextInputCaret> visualCandidates(NSUInteger start, NSUInteger end) const {
    const std::span<const TextInputCaret> stops{visual};
    if (!logicalOrder_.empty() || stops.size() < 32) return stops;
    const size_t first = start <= visual[visualIndexInStorageOrder(0)].index ? 0 : lowerBound(start);
    const size_t limit = end >= visual[visualIndexInStorageOrder(stops.size() - 1)].index
                       ? stops.size() : lowerBound(end + 1);
    return stops.subspan(rtl_ ? stops.size() - limit : first, limit - first);
  }

  // For a hit outside a selection, search only its logical stops. The nearest
  // visual edge of a bidi selection need not be either of its storage endpoints.
  const TextInputCaret *closestInRange(CGFloat x, NSUInteger start, NSUInteger end) const {
    const auto accepts = [&](const TextInputCaret &caret) {
      return (caret.index != start || caret.supports(UITextStorageDirectionForward)) &&
             (caret.index != end || caret.supports(UITextStorageDirectionBackward));
    };
    const auto stops = visualCandidates(start, end);
    if (stops.empty()) return nullptr;
    if (stops.size() < visual.size()) {
      // Use an edge only when it is strictly closer than its neighbour.
      // Keep the storage-order search for ties and directional boundaries.
      const bool left = x <= stops.front().x;
      const auto &edge = left ? stops.front() : stops.back();
      if (accepts(edge) && (stops.size() == 1 ||
          std::abs(edge.x - x) < std::abs(stops[left ? 1 : stops.size() - 2].x - x))) return &edge;
    }
    const TextInputCaret *best = nullptr;
    CGFloat distance = CGFLOAT_MAX;
    for (size_t i = lowerBound(start); i < visual.size(); ++i) {
      const auto &caret = visual[visualIndexInStorageOrder(i)];
      if (caret.index > end)
        break;
      if (!accepts(caret))
        continue;
      const CGFloat d = std::abs(caret.x - x);
      if (!best || d < distance || (d == distance && caret.x > best->x)) {
        best = &caret;
        distance = d;
      }
    }
    return best;
  }

  // Adjacent edges facing the same glyph delimit its grapheme, even at a
  // directional boundary. Overlapping glyphs require the frame's full hit test.
  NSRange characterRangeAtX(CGFloat x) const {
    if (hasOverlappingClusters_)
      return {};
    const auto right = std::upper_bound(visual.begin(), visual.end(), x,
                                        [](CGFloat x, const auto &caret) { return x < caret.x; });
    if (right == visual.begin() || right == visual.end())
      return {};
    const auto &left = *(right - 1);
    if (!(left.glyphSides & TextInputCaret::rightSide) || !(right->glyphSides & TextInputCaret::leftSide))
      return {};
    const NSUInteger start = min(left.index, right->index);
    return NSMakeRange(start, max(left.index, right->index) - start);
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

// Each displayed frame builds tables only for lines queried on the main thread.
// Share the RI run context across lines so a long wrapped run is scanned only once.
class TextInputCaretCache {
  std::map<int32_t, TextInputLineCarets> lines_;
  TextInputGraphemeCache graphemes_;

public:
  const TextInputLineCarets *find(int32_t lineIndex) const {
    const auto it = lines_.find(lineIndex);
    return it == lines_.end() ? nullptr : &it->second;
  }

  const TextInputLineCarets &forLine(const TextFrameLine &line, NSString *string) {
    return lines_.try_emplace(line.lineIndex, line, string, graphemes_).first->second;
  }
};

} // namespace stu_label
