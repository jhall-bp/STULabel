// Copyright 2017–2018 Stephan Tolksdorf

#import "TextFrame.hpp"

#import "stu/BinarySearch.hpp"

#include "DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h"

namespace stu_label {

static STU_INLINE Int32 indexOfLine(const TextFrame &frame, auto startsAfterIndex)
{
  if (frame.lineCount == 1) return 0;
  const auto result = binarySearchFirstIndexWhere(frame.lineStringIndices(), startsAfterIndex);
  return narrow_cast<Int32>(result.indexOrArrayCount - 1);
}

TextFrameIndex TextFrame::index(IndexInOriginalString unsignedIndexInOriginalString,
                                Optional<IndexInTruncationToken> indexInTruncationToken) const
{
  const Range<UInt32> fullRangeInOriginalString = Range<UInt32>(rangeInOriginalString());
  if (unsignedIndexInOriginalString >= fullRangeInOriginalString.end) {
    return endIndex();
  }
  if (unsignedIndexInOriginalString <= fullRangeInOriginalString.start) {
    if (!indexInTruncationToken || indexInTruncationToken->value == 0) {
      return TextFrameIndex{};
    }
    unsignedIndexInOriginalString.value = fullRangeInOriginalString.start;
  }
  const Int32 indexInOriginalString = static_cast<Int32>(unsignedIndexInOriginalString.value);
  const Int32 lineIndex = indexOfLine(*this, [&](const StringStartIndices &line) {
    return line.startIndexInOriginalString > indexInOriginalString;
  });
  const Int32 paraIndex = lines()[lineIndex].paragraphIndex;
  const TextFrameParagraph &para = paragraphs()[paraIndex];
  Int32 index;
  if (indexInOriginalString < para.excisedRangeInOriginalString().start) {
    index = para.rangeInTruncatedString.start + (indexInOriginalString - para.rangeInOriginalString.start);
  } else {
    const auto &last = para.lastParagraphOfExcision();
    if (indexInOriginalString >= last.excisedRangeInOriginalString().end) {
      index = last.rangeInTruncatedString.end + (indexInOriginalString - last.rangeInOriginalString.end);
    } else {
      index = para.rangeOfTruncationTokenInTruncatedString().start;
      if (indexInTruncationToken) {
        index += narrow_cast<Int32>(min(indexInTruncationToken->value, sign_cast(para.truncationTokenLength)));
      } else if (indexInOriginalString > para.excisedRangeInOriginalString().start) {
        index += para.truncationTokenLength;
      }
    }
  }
  return STUTextFrameIndex{.indexInTruncatedString = sign_cast(index), .lineIndex = sign_cast(lineIndex)};
}

TextFrameIndex TextFrame::index(IndexInTruncatedString unsignedIndexInTruncatedString) const
{
  if (unsignedIndexInTruncatedString >= sign_cast(truncatedStringLength)) {
    return endIndex();
  }
  if (unsignedIndexInTruncatedString == 0u) {
    return TextFrameIndex{};
  }
  const Int32 indexInTruncatedString = static_cast<Int32>(unsignedIndexInTruncatedString.value);
  const Int32 lineIndex = indexOfLine(*this, [&](const StringStartIndices &line) {
    return line.startIndexInTruncatedString > indexInTruncatedString;
  });
  STU_DEBUG_ASSERT(0 <= lineIndex && lineIndex < lineCount);
  return STUTextFrameIndex{.indexInTruncatedString = sign_cast(indexInTruncatedString),
                           .lineIndex = sign_cast(lineIndex)};
}

Range<TextFrameIndex> TextFrame::range(RangeInOriginalString<NSRange> rangeInOriginalString) const
{
  const NSRange range = rangeInOriginalString.value;
  NSUInteger rangeEnd;
  if (__builtin_add_overflow(range.location, range.length, &rangeEnd)) {
    rangeEnd = NSUIntegerMax;
  }
  if (Range<UInt>(range.location, rangeEnd).contains(this->rangeInOriginalString())) {
    return STUTextFrameRange{TextFrameIndex{}, endIndex()};
  }
  const auto start = index(IndexInOriginalString{range.location}, IndexInTruncationToken{});
  const auto end = range.location == rangeEnd
                       ? start
                       : index(IndexInOriginalString{rangeEnd}, none);
  return TextFrameRange{start, end};
}

Range<TextFrameIndex> TextFrame::range(RangeInTruncatedString<NSRange> rangeInTruncatedString) const
{
  const NSRange range = rangeInTruncatedString.value;
  if (range.location == 0 && range.length >= sign_cast(truncatedStringLength)) {
    return TextFrameRange{TextFrameIndex{}, endIndex()};
  }
  const auto start = index(IndexInTruncatedString{range.location});
  TextFrameIndex end;
  if (range.length == 0) {
    end = start;
  } else {
    NSUInteger rangeEnd;
    if (__builtin_add_overflow(range.location, range.length, &rangeEnd)) {
      rangeEnd = NSUIntegerMax;
    }
    end = index(IndexInTruncatedString{rangeEnd});
  }
  return STUTextFrameRange{start, end};
}

Optional<TextFrameIndex> TextFrame::normalize(TextFrameIndex index) const
{
  const Int32 indexInTruncatedString = sign_cast(index.indexInTruncatedString);
  const UInt32 lineIndex = index.lineIndex;
  if (STU_LIKELY(lineIndex < sign_cast(lineCount))) {
    const StringStartIndices *const indices = this->lineStringIndices().begin();
    const Int32 start = indices[lineIndex].startIndexInTruncatedString;
    const Int32 end = indices[lineIndex + 1].startIndexInTruncatedString;
    if (start <= indexInTruncatedString) {
      if (indexInTruncatedString < end) {
        if (!index.isIndexOfInsertedHyphen ||
            (indexInTruncatedString == end - 1 && lines().begin()[lineIndex].hasInsertedHyphen)) {
          return index;
        }
      } else if (indexInTruncatedString == end) {
        return TextFrameIndex{.isIndexOfInsertedHyphen = index.isIndexOfInsertedHyphen,
                              .indexInTruncatedString = index.indexInTruncatedString,
                              .lineIndex = min(lineIndex + 1, sign_cast(lineCount) - 1)};
      }
    }
  } else if (lineCount == 0 && index == TextFrameIndex{}) {
    return index;
  }
  return none;
}

Range<Int32> TextFrame::rangeInOriginalString(STUTextFrameIndex index,
                                              Optional<Out<TruncationTokenIndex>> outTokenIndex) const
{
  if (const auto normalizedIndex = normalize(index)) {
    index = *normalizedIndex;
  } else {
    STU_CHECK_MSG(false, "Invalid STUTextFrameIndex");
  }
  const Int32 indexInTruncatedString = sign_cast(index.indexInTruncatedString);
  if (indexInTruncatedString == truncatedStringLength) {
    if (outTokenIndex) {
      *outTokenIndex = TruncationTokenIndex{};
    }
    return {rangeInOriginalString().end, Count{0}};
  }
  const UInt32 lineIndex = index.lineIndex;
  const TextFrameLine &line = lines().begin()[lineIndex];
  Int32 indexInOriginalString;
  if (!line.hasTruncationToken && indexInTruncatedString <= line.rangeInTruncatedString.end) {
    indexInOriginalString = line.rangeInOriginalString.start +
                            (indexInTruncatedString - line.rangeInTruncatedString.start) +
                            index.isIndexOfInsertedHyphen;
  } else {
    const TextFrameParagraph &para = paragraphs().begin()[line.paragraphIndex];
    const Range<Int32> tokenRange = para.rangeOfTruncationTokenInTruncatedString();
    if (indexInTruncatedString < tokenRange.start) {
      indexInOriginalString =
          para.rangeInOriginalString.start + (indexInTruncatedString - para.rangeInTruncatedString.start);
    } else if (indexInTruncatedString >= tokenRange.end) {
      // The first retained character can share the token's end offset.
      const auto &p = para.lastParagraphOfExcision();
      indexInOriginalString = p.rangeInOriginalString.end + (indexInTruncatedString - p.rangeInTruncatedString.end);
    } else {
      const Int32 start = para.excisedRangeInOriginalString().start;
      const Int32 end = para.lastParagraphOfExcision().excisedRangeInOriginalString().end;
      if (outTokenIndex) {
        *outTokenIndex = TruncationTokenIndex{.indexInToken = indexInTruncatedString - tokenRange.start,
                                              .tokenLength = para.truncationTokenLength,
                                              .truncationToken = para.truncationToken};
      }
      return {start, end};
    }
  }
  if (outTokenIndex) {
    *outTokenIndex = TruncationTokenIndex{};
  }
  return {indexInOriginalString, Count{0}};
}

Range<Int32> TextFrame::rangeInOriginalString(STUTextFrameRange range) const
{
  const Range<Int32> startRange = rangeInOriginalString(range.start);
  if (range.end <= range.start) {
    return {startRange.start, Count{0}};
  }
  TruncationTokenIndex tokenIndex;
  const Range<Int32> endRange = rangeInOriginalString(range.end, Out{tokenIndex});
  return {startRange.start, tokenIndex.indexInToken == 0 ? endRange.start : endRange.end};
}

} // namespace stu_label
