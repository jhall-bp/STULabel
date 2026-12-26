// Copyright 2026 Stephan Tolksdorf

#pragma once

#import "GlyphSpan.hpp"

#include <algorithm>

namespace stu_label {

// Map glyphs to source ranges without searching the entire CTRun per glyph.
// The caller supplies the end of the span, which may be clipped by truncation.
class GlyphStringRanges {
  StringIndicesArray indices_;
  TempArray<Int> sorted_;
  Int end_;
  bool rtl_;
  Range<Int> previous_{-1, -1};

public:
  GlyphStringRanges(const GlyphSpan &glyphs, Int end, CTRunStatus status)
  : indices_{glyphs.stringIndicesArray()}, end_{end}, rtl_{bool(status & kCTRunStatusRightToLeft)}
  {
    if (status & kCTRunStatusNonMonotonic) {
      sorted_ = TempArray<Int>{uninitialized, Count{indices_.count()}, sorted_.allocator()};
      array_utils::copyConstructArray(indices_, sorted_.begin());
      sorted_.sort([](Int a, Int b) { return a < b; });
    }
  }

  // Return a contiguous visual range only when neither endpoint cuts through a glyph.
  // Repeated indices (several glyphs for one character) stay together in both directions.
  Optional<Range<Int>> wholeGlyphsForStringRange(Range<Int> range) const {
    // On tiny runs a linear walk costs less than finding two pairs of boundaries.
    if (indices_.count() <= 8 || !sorted_.isEmpty()) return none;
    if (range.isEmpty()) return Range<Int>{};
    const Int count = indices_.count();
    const auto boundary = [&](Int index) -> Int {
      if (index >= end_) return rtl_ ? 0 : count;
      if (index <= indices_[rtl_ ? count - 1 : 0]) return rtl_ ? count : 0;
      const Int i = std::partition_point(indices_.begin(), indices_.end(), [&](Int x) {
        return rtl_ ? x >= index : x < index;
      }) - indices_.begin();
      if (i == (rtl_ ? 0 : count) || indices_[rtl_ ? i - 1 : i] != index) return -1;
      return i;
    };
    const Int start = boundary(range.start);
    const Int end = boundary(range.end);
    if (start < 0 || end < 0) return none;
    return rtl_ ? Range{end, start} : Range{start, end};
  }

  Range<Int> operator[](Int i) {
    const Int start = indices_[i];
    if (start == previous_.start)
      return previous_;
    // A source character can own several consecutive glyphs. Visit each group
    // once, looking toward the next greater string index in either direction.
    Int end = end_;
    if (STU_UNLIKELY(!sorted_.isEmpty())) {
      const auto next = std::upper_bound(sorted_.begin(), sorted_.end(), start);
      if (next != sorted_.end())
        end = *next;
    } else if (rtl_) {
      while (--i >= 0 && indices_[i] == start) {}
      if (i >= 0)
        end = indices_[i];
    } else {
      while (++i < indices_.count() && indices_[i] == start) {}
      if (i < indices_.count())
        end = indices_[i];
    }
    previous_ = {start, end};
    return previous_;
  }
};

} // namespace stu_label
