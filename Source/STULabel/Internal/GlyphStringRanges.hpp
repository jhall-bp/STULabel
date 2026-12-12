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
