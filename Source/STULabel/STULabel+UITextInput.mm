// Copyright 2026 Stephan Tolksdorf

#import "STULabel+UITextInput-Internal.h"

#import "STULabelLayer-Internal.hpp"
#import "STUTextAttachment.h"
#import "STUTextFrame.h"
#import "STUTextFrame-Unsafe.h"
#import "STUTextFrame-Internal.hpp"
#import "Internal/TextInputCarets.hpp"
#import "Internal/TextLineSpansPath.hpp"

using stu_label::lineEndExcludingTerminator;

// MARK: - Immutable UIKit values

@interface STULabelTextInputPosition : UITextPosition <NSCopying>
@property (nonatomic, readonly) NSUInteger index;
@property (nonatomic, readonly) UITextStorageDirection affinity;
- (instancetype)initWithIndex:(NSUInteger)index affinity:(UITextStorageDirection)affinity;
@end

@implementation STULabelTextInputPosition
- (instancetype)initWithIndex:(NSUInteger)index affinity:(UITextStorageDirection)affinity
{
  if ((self = [super init])) {
    _index = index;
    _affinity = affinity;
  }
  return self;
}
- (id)copyWithZone:(NSZone *__unused)zone
{
  return self;
}
- (BOOL)isEqual:(id)object
{
  return [object isKindOfClass:STULabelTextInputPosition.class] &&
         _index == ((STULabelTextInputPosition *)object)->_index &&
         _affinity == ((STULabelTextInputPosition *)object)->_affinity;
}
- (NSUInteger)hash
{
  return _index ^ ((NSUInteger)_affinity << 1);
}
@end

@interface STULabelTextInputRange : UITextRange <NSCopying>
@property (nonatomic, strong, readonly) STULabelTextInputPosition *start;
@property (nonatomic, strong, readonly) STULabelTextInputPosition *end;
- (instancetype)initWithStart:(STULabelTextInputPosition *)start end:(STULabelTextInputPosition *)end;
@end

@implementation STULabelTextInputRange
@synthesize start = _start, end = _end;

- (instancetype)initWithStart:(STULabelTextInputPosition *)start end:(STULabelTextInputPosition *)end
{
  if ((self = [super init])) {
    _end = end;
    // A collapsed range has one visual caret even when its endpoints arrive
    // with different affinities at a soft wrap or a bidirectional boundary.
    _start = start.index == end.index ? _end : start;
  }
  return self;
}
- (BOOL)isEmpty
{
  return _start == _end;
}
- (id)copyWithZone:(NSZone *__unused)zone
{
  return self;
}
- (BOOL)isEqual:(id)object
{
  return [object isKindOfClass:STULabelTextInputRange.class] &&
         [_start isEqual:((STULabelTextInputRange *)object)->_start] &&
         [_end isEqual:((STULabelTextInputRange *)object)->_end];
}
- (NSUInteger)hash
{
  return _start.hash ^ (_end.hash * 0x9e3779b9u);
}
@end

// MARK: - Displayed text

@interface STULabelDisplayedText () {
@public
  std::unique_ptr<stu_label::TextInputCaretCache> _carets;
}
@property (nonatomic, readonly) NSUInteger length;
@property (nonatomic, readonly) NSString *string;
@end

@implementation STULabelDisplayedText {
  NSString *_string;
  STUTextLinkArray *_links;
}

- (instancetype)initWithLabel:(STULabel *)label textFrame:(STUTextFrame *)textFrame
{
  if ((self = [super init])) {
    _textFrame = textFrame;
    _frameOrigin = label.textFrameOrigin;
    _displayScale = label.layer.contentsScale;
  }
  return self;
}

- (STUTextLinkArray *)linksForLayer:(STULabelLayer *)layer
{
  if (!_links)
    _links = [layer stu_linksForTextFrame:_textFrame origin:_frameOrigin displayScale:_displayScale];
  return _links;
}

- (void)moveToOrigin:(CGPoint)origin
{
  if (CGPointEqualToPoint(_frameOrigin, origin))
    return;
  _frameOrigin = origin;
  _links = nil;
}

- (NSUInteger)length
{
  return __STUTextFrameGetData(_textFrame)->truncatedStringLength;
}

// Reading the truncated attributed string can build it. A menu hit or an offset
// calculation only needs the frame's layout data.
- (NSString *)string
{
  if (!_string)
    _string = _textFrame.truncatedAttributedString.string;
  return _string;
}

@end

@interface STULabelTextInteraction ()
@property (nonatomic, strong, nullable) STULabelDisplayedText *stu_document;
@property (nonatomic, strong, nullable) STULabelTextInputRange *stu_selection;
@property (nonatomic, weak, nullable) id<UITextInputDelegate> stu_inputDelegate;
@property (nonatomic, strong, nullable) UITextInputStringTokenizer *stu_tokenizer;
@end

@interface STULabelTextSelectionRect : UITextSelectionRect <NSCopying> {
@private
  CGRect _rect;
  NSWritingDirection _writingDirection;
  BOOL _containsStart;
  BOOL _containsEnd;
}
- (instancetype)initWithRect:(CGRect)rect
            writingDirection:(NSWritingDirection)writingDirection
               containsStart:(BOOL)containsStart
                 containsEnd:(BOOL)containsEnd;
@end

@implementation STULabelTextSelectionRect
- (instancetype)initWithRect:(CGRect)rect
            writingDirection:(NSWritingDirection)writingDirection
               containsStart:(BOOL)containsStart
                 containsEnd:(BOOL)containsEnd
{
  if ((self = [super init])) {
    _rect = rect;
    _writingDirection = writingDirection;
    _containsStart = containsStart;
    _containsEnd = containsEnd;
  }
  return self;
}
- (CGRect)rect
{
  return _rect;
}
- (NSWritingDirection)writingDirection
{
  return _writingDirection;
}
- (BOOL)containsStart
{
  return _containsStart;
}
- (BOOL)containsEnd
{
  return _containsEnd;
}
- (BOOL)isVertical
{
  return NO;
}
- (CGAffineTransform)transform
{
  return CGAffineTransformIdentity;
}
- (id)copyWithZone:(NSZone *__unused)zone
{
  return self;
}
- (BOOL)isEqual:(id)object
{
  return [object isKindOfClass:STULabelTextSelectionRect.class] &&
         CGRectEqualToRect(_rect, ((STULabelTextSelectionRect *)object)->_rect) &&
         _writingDirection == ((STULabelTextSelectionRect *)object)->_writingDirection &&
         _containsStart == ((STULabelTextSelectionRect *)object)->_containsStart &&
         _containsEnd == ((STULabelTextSelectionRect *)object)->_containsEnd;
}
- (NSUInteger)hash
{
  NSUInteger hash = [NSValue valueWithCGRect:_rect].hash;
  hash ^= (NSUInteger)_writingDirection << 2;
  hash ^= (NSUInteger)_containsStart << 1;
  return hash ^ (NSUInteger)_containsEnd;
}
@end

static STU_INLINE STULabelTextInputPosition *
textPosition(NSUInteger index, UITextStorageDirection affinity = UITextStorageDirectionForward)
{
  return [[STULabelTextInputPosition alloc] initWithIndex:index affinity:affinity];
}

static STU_INLINE STULabelTextInputRange *textRange(NSRange range)
{
  return [[STULabelTextInputRange alloc] initWithStart:textPosition(range.location)
                                                   end:textPosition(NSMaxRange(range))];
}

static STU_INLINE NSRange stringRange(STULabelTextInputRange *range)
{
  const NSUInteger start = range.start.index;
  return NSMakeRange(start, range.end.index - start);
}

// Positions are values. A position from a previous frame remains valid only
// while its UTF-16 offset still fits the displayed document.
static STULabelTextInputPosition *validTextPosition(UITextPosition *position, STULabelDisplayedText *document)
{
  if (![position isKindOfClass:STULabelTextInputPosition.class])
    return nil;
  STULabelTextInputPosition *const p = (STULabelTextInputPosition *)position;
  return p.index <= document.length ? p : nil;
}

static STULabelTextInputRange *validTextRange(UITextRange *range, STULabelDisplayedText *document)
{
  if (![range isKindOfClass:STULabelTextInputRange.class])
    return nil;
  STULabelTextInputRange *const r = (STULabelTextInputRange *)range;
  return r.start.index <= r.end.index && r.end.index <= document.length ? r : nil;
}

static STU_INLINE STULabelTextInteraction *textInteraction(STULabel *self)
{
  return [self stu_textInteractionCreatingIfNeeded:true];
}

// A UITextRange is contiguous. Keep the first selectable run in the requested range.
static STULabelTextInputRange *selectableRange(STULabelTextInputRange *requested, STUTextFrame *textFrame)
{
  using namespace stu_label;
  constexpr auto flags = STUTextFrameIsTruncated | STUTextFrameHasLink;
  if (!requested || requested.empty)
    return requested;

  const TextFrame &frame = textFrameRef(textFrame);
  if ((frame.flags & flags) != flags)
    return requested;
  NSUInteger start = requested.start.index;
  const NSUInteger end = requested.end.index;
  const auto clippedRange = [&](NSUInteger clippedEnd) {
    // Retain the visual affinity of each endpoint that survives clipping.
    auto *const first = start == requested.start.index ? requested.start : textPosition(start);
    auto *const last = clippedEnd == end ? requested.end : textPosition(clippedEnd, UITextStorageDirectionBackward);
    return [[STULabelTextInputRange alloc] initWithStart:first end:last];
  };
  const auto &first = frame.paragraph(frame.index(IndexInTruncatedString{start}));
  for (auto p = &first; p != frame.paragraphs().end() && p->rangeInTruncatedString.start < (NSInteger)end;
       p = p->nextParagraphWithLines()) {
    if (!p->truncationTokenLength)
      continue;
    const NSRange token = NSRange(p->rangeOfTruncationTokenInTruncatedString());
    const NSRange overlap = NSIntersectionRange(token, NSMakeRange(start, end - start));
    if (!overlap.length)
      continue;

    for (NSUInteger i = overlap.location; i < NSMaxRange(overlap);) {
      NSRange run;
      id link = [p->truncationToken attribute:NSLinkAttributeName atIndex:i - token.location effectiveRange:&run];
      i = token.location + NSMaxRange(run);
      if (!link)
        continue;
      const NSUInteger linkStart = token.location + run.location;
      if (start < linkStart)
        return clippedRange(linkStart);
      start = i;
      if (start >= end)
        return nil;
    }
  }
  return start == requested.start.index ? requested : clippedRange(end);
}

static STULabelDisplayedText *textInputDocument(STULabel *self)
{
  STULabelTextInteraction *const interaction = [self stu_textInteractionCreatingIfNeeded:false];
  if (STULabelDisplayedText *const published = interaction.stu_document)
    return published;
  // A caller can query layout before first display.
  STULabelDisplayedText *const document = self.stu_displayedLinkDocument ?:
      [[STULabelDisplayedText alloc] initWithLabel:self textFrame:[self.layer stu_temporaryTextFrame]];
  if (self.isSelectable)
    interaction.stu_document = document;
  return document;
}

static STULabelTextInputRange *selectedTextRange(STULabel *self)
{
  return [self stu_textInteractionCreatingIfNeeded:false].stu_selection;
}

// MARK: - Text frame geometry

static CGFloat lineOffset(STULabelDisplayedText *document, const STUTextFrameLine *line, CGFloat x)
{
  return (x - document.frameOrigin.x) / __STUTextFrameGetData(document.textFrame)->textScaleFactor - line->originX;
}

static NSRange characterRangeAtPoint(STULabelDisplayedText *document, const STUTextFrameLine *line, CGFloat x)
{
  using namespace stu_label;
  if (!line || line->width == 0)
    return {};
  const CGFloat offset = lineOffset(document, line, x);
  // A lone character query shouldn't have to build a caret table. During a
  // selection drag UIKit usually already asked for the nearest insertion point.
  if (document->_carets && !line->hasInsertedHyphen) {
    if (const auto *carets = document->_carets->find(line->lineIndex)) {
      const NSRange range = carets->characterRangeAtX(offset);
      if (range.length)
        return range;
    }
  }
  ThreadLocalArenaAllocator::InitialBuffer<2048> buffer;
  ThreadLocalArenaAllocator allocator{Ref{buffer}};
  const TextFrame &frame = textFrameRef(document.textFrame);
  const auto cluster = frame.lines()[line->lineIndex].rangeOfGraphemeClusterAtXOffset(offset);
  return STUTextFrameRangeGetRangeInTruncatedString(static_cast<STUTextFrameGraphemeClusterRange>(cluster).range);
}

static const STUTextFrameLine *lineForPosition(STULabelDisplayedText *document, NSUInteger index,
                                               UITextStorageDirection affinity)
{
  const auto &frame = stu_label::textFrameRef(document.textFrame);
  if (frame.lineCount <= 1)
    return frame.lineCount ? frame.lines().begin() : nullptr;
  const auto lineIndex = frame.index(stu_label::IndexInTruncatedString{index}).lineIndex;
  const STUTextFrameLine *line = &frame.lines()[lineIndex];
  // A soft wrap shares an offset across lines. After a hard break both
  // affinities belong to the new line.
  if (affinity == UITextStorageDirectionBackward && line->lineIndex > 0
      && index == (NSUInteger)line->rangeInTruncatedString.start
      && index == lineEndExcludingTerminator(line - 1, document.string))
    --line;
  return line;
}

static const STUTextFrameLine *lineForPosition(STULabelDisplayedText *document, STULabelTextInputPosition *position)
{
  return lineForPosition(document, position.index, position.affinity);
}

static const stu_label::TextInputLineCarets &lineCarets(STULabelDisplayedText *document,
                                                       const STUTextFrameLine *line)
{
  if (!document->_carets)
    document->_carets = std::make_unique<stu_label::TextInputCaretCache>();
  const auto &frameLine = stu::down_cast<const stu_label::TextFrameLine &>(*line);
  return document->_carets->forLine(frameLine, document.string);
}

static CGRect lineBounds(const stu_label::TextFrameLine &line, CGPoint origin,
                         const stu_label::TextFrameScaleAndDisplayScale &scales)
{
  using namespace stu_label;
  TextLineVerticalPosition vertical = textLineVerticalPosition(
      line, scales.displayScale, VerticalEdgeInsets{}, VerticalOffsets{.textFrameOriginY = origin.y / scales.textFrameScale});
  vertical.scale(scales.textFrameScale);
  return CGRectMake(origin.x + line.originX * scales.textFrameScale,
                    vertical.y().start, line.width * scales.textFrameScale, vertical.y().end - vertical.y().start);
}

static CGRect caretRect(STULabelDisplayedText *document, STULabelTextInputPosition *position)
{
  const STUTextFrameLine *const line = lineForPosition(document, position);
  if (!line)
    return CGRectZero;
  const auto &carets = lineCarets(document, line);
  const auto &caret = carets.visual[carets.visualIndex(position.index, position.affinity)];
  const auto &frame = stu_label::textFrameRef(document.textFrame);
  const CGFloat displayScale = document.displayScale;
  const stu_label::TextFrameScaleAndDisplayScale scales{frame, displayScale};
  const CGRect bounds = lineBounds(frame.lines()[line->lineIndex], document.frameOrigin, scales);
  const CGFloat width = 1 / (displayScale > 0 ? displayScale : 1);
  return CGRectMake(bounds.origin.x + caret.x * scales.textFrameScale - width / 2,
                    bounds.origin.y, width, bounds.size.height);
}

// UIKit attaches the two handles to edges of directional rectangles. Merging adjacent
// highlights across a bidi boundary would discard the visual edge of a logical endpoint.
template <typename Body>
static void forEachSelectionRect(STULabelDisplayedText *document, NSRange range,
                                 bool firstLineOnly, Body body)
{
  using namespace stu_label;
  ThreadLocalArenaAllocator::InitialBuffer<2048> buffer;
  ThreadLocalArenaAllocator allocator{Ref{buffer}};
  const TextFrame &frame = textFrameRef(document.textFrame);
  TextStyleOverride selection{frame, frame.range(RangeInTruncatedString{range}), none};
  const auto selected = selection.drawnRange.rangeInTruncatedString();
  const TextFrameScaleAndDisplayScale scales{frame, document.displayScale};
  const CGPoint origin = document.frameOrigin;
  NSString *const string = document.string;
  for (const auto &line : frame.lines()[selection.drawnLineRange]) {
    const CGRect bounds = lineBounds(line, origin, scales);
    Range<Int32> covered{};
    Range<Float64> horizontal{};
    bool rtl = false;
    const Range<Int32> lineRange = line.rangeInTruncatedString;
    bool needsStart = lineRange.contains(selected.start);
    bool needsEnd = lineRange.contains(selected.end - 1);
    const auto emit = [&](Range<Float64> x, bool rightToLeft, bool containsStart, bool containsEnd) {
      needsStart &= !containsStart;
      needsEnd &= !containsEnd;
      const CGRect rect = CGRectMake(bounds.origin.x + x.start * scales.textFrameScale, bounds.origin.y,
                                     (x.end - x.start) * scales.textFrameScale, bounds.size.height);
      body(rect, rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight,
           containsStart, containsEnd);
    };
    const auto emitCovered = [&] {
      if (!covered.isEmpty())
        emit(horizontal, rtl, covered.contains(selected.start), covered.contains(selected.end - 1));
    };
    const auto append = [&](Range<Int32> characters, Range<Float64> x, bool rightToLeft) {
      characters = characters.intersection(selected);
      if (characters.isEmpty())
        return;
      if (!covered.isEmpty() && rtl == rightToLeft && x.start <= horizontal.end &&
          (covered.overlaps(characters) || (rtl ? characters.end == covered.start : covered.end == characters.start))) {
        covered = covered.convexHull(characters);
        horizontal = horizontal.convexHull(x);
      } else {
        emitCovered();
        covered = characters;
        horizontal = {x.start, max(x.start, x.end)};
        rtl = rightToLeft;
      }
    };

    // Undrawn whitespace, including a newline on an empty line, has a zero-width
    // selection at the paragraph's trailing edge, just like its caret.
    const bool lineRTL = line.paragraphBaseWritingDirection == STUWritingDirectionRightToLeft;
    auto whitespace = line.rangeInTruncatedStringIncludingTrailingWhitespace();
    if (line.width > 0)
      whitespace.start = line.rangeInTruncatedString.end;
    if (lineRTL)
      append(whitespace, {0, 0}, true);
    if (line.width > 0) {
      const Int32 originalGlyphsEnd = line.rangeInTruncatedString.end - replacesSoftHyphen(line, string);
      line.forEachStyledGlyphSpan(&selection, [&](const StyledGlyphSpan &span, const TextStyle &, Range<Float64> x) {
        auto characters = span.rangeInTruncatedString();
        if (span.part == TextLinePart::insertedHyphen)
          --characters.start; // The rendered hyphen belongs to the preceding storage character.
        else
          characters.end = min(characters.end, originalGlyphsEnd);
        append(characters, x, span.writingDirection() == STUWritingDirectionRightToLeft);
      });
    }
    if (!lineRTL)
      append(whitespace, {line.width, line.width}, false);
    emitCovered();
    if (STU_UNLIKELY(needsStart || needsEnd)) {
      // Core Text may include a bidi control in a run's source range but omit it
      // from the glyph indices. A partial selection can then miss a handle.
      // Recover just that endpoint at the run's leading edge, without painting a glyph.
      line.forEachStyledGlyphSpan(none, [&](const StyledGlyphSpan &span, const TextStyle &, Range<Float64> x) {
        const auto characters = span.rangeInTruncatedString();
        const bool start = needsStart && characters.contains(selected.start);
        const bool end = needsEnd && characters.contains(selected.end - 1);
        if (start || end) {
          const bool rightToLeft = span.writingDirection() == STUWritingDirectionRightToLeft;
          const Float64 edge = rightToLeft ? x.end : x.start;
          emit({edge, edge}, rightToLeft, start, end);
        }
      });
    }
    if (firstLineOnly)
      break;
  }
}

// Hit testing first chooses an insertion line, including lines without glyphs.
static const STUTextFrameLine *lineClosestToY(STULabelDisplayedText *document, CGFloat y)
{
  using namespace stu_label;
  const TextFrame &frame = textFrameRef(document.textFrame);
  if (frame.lineCount <= 1)
    return frame.lineCount ? frame.lines().begin() : nullptr;
  const CGPoint origin = document.frameOrigin;
  const CGFloat displayScale = document.displayScale;
  const TextFrameScaleAndDisplayScale scales{frame, displayScale};
  const CGFloat localY = (y - origin.y) / scales.textFrameScale;
  const CGFloat epsilon = 1 / ((displayScale > 0 ? displayScale : 1) * scales.textFrameScale);
  auto range = frame.verticalSearchTable().indexRange(
      Range<Float32>{static_cast<Float32>(localY - epsilon), static_cast<Float32>(localY + epsilon)});
  if (range.isEmpty()) {
    range.start = MAX(0, range.start - 1);
    range.end = MIN(frame.lineCount, range.end + 1);
  }
  const STUTextFrameLine *closest = nullptr;
  CGFloat bestDistance = CGFLOAT_MAX;
  CGFloat bestCenterDistance = CGFLOAT_MAX;
  for (const auto &line : frame.lines()[range]) {
    const CGRect bounds = lineBounds(line, origin, scales);
    const CGFloat distance = MAX(0, MAX(CGRectGetMinY(bounds) - y, y - CGRectGetMaxY(bounds)));
    const CGFloat centerDistance = ABS(y - CGRectGetMidY(bounds));
    if (distance < bestDistance || (distance == bestDistance && centerDistance < bestCenterDistance)) {
      closest = &line;
      bestDistance = distance;
      bestCenterDistance = centerDistance;
    }
  }
  return closest;
}

static STULabelTextInputPosition *positionClosestToX(STULabelDisplayedText *document,
                                                      const STUTextFrameLine *line, CGFloat x)
{
  if (!line)
    return textPosition(0);
  if (line->width == 0)
    return textPosition(line->rangeInTruncatedString.start);
  x = std::clamp<CGFloat>(lineOffset(document, line, x), 0, line->width);
  const auto &caret = lineCarets(document, line).closestToX(x);
  return textPosition(caret.index, caret.affinityForMovement(caret.x >= x));
}

static NSUInteger characterIndexAtPosition(NSUInteger index, NSUInteger length, UITextStorageDirection direction)
{
  if (index > 0 && (direction == UITextStorageDirectionBackward || index == length))
    return index - 1;
  return index;
}

static NSWritingDirection
baseWritingDirectionAtPosition(STULabelDisplayedText *document, NSUInteger index, UITextStorageDirection direction)
{
  const auto &frame = stu_label::textFrameRef(document.textFrame);
  if (frame.lineCount == 0)
    return NSWritingDirectionNatural;
  index = characterIndexAtPosition(index, document.length, direction);
  const auto lineIndex = frame.index(stu_label::IndexInTruncatedString{index}).lineIndex;
  return (NSWritingDirection)frame.lines()[lineIndex].paragraphBaseWritingDirection;
}

static STULabelTextInputPosition *positionInVerticalDirection(STULabelDisplayedText *document,
                                                              STULabelTextInputPosition *position,
                                                              UITextLayoutDirection direction,
                                                              NSInteger offset)
{
  if (offset == 0)
    return position;
  const STUTextFrameLine *const line = lineForPosition(document, position);
  if (!line)
    return nil;
  const auto &frame = stu_label::textFrameRef(document.textFrame);
  const bool up = direction == UITextLayoutDirectionUp;
  if (offset > (up ? line->lineIndex : frame.lineCount - 1 - line->lineIndex))
    return nil;

  // Project the starting column directly onto the destination. Intermediate lines
  // may be shorter or empty and do not need a caret table.
  const auto &carets = lineCarets(document, line);
  const auto &caret = carets.visual[carets.visualIndex(position.index, position.affinity)];
  const CGFloat x = document.frameOrigin.x + (line->originX + caret.x) * frame.textScaleFactor;
  return positionClosestToX(document, line + (up ? -offset : offset), x);
}

static STULabelTextInputPosition *positionInHorizontalDirection(STULabelDisplayedText *document,
                                                                STULabelTextInputPosition *position,
                                                                UITextLayoutDirection direction,
                                                                NSUInteger offset)
{
  if (offset == 0)
    return position;
  const STUTextFrameLine *line = lineForPosition(document, position);
  if (!line)
    return nil;
  const STUTextFrameData *const data = __STUTextFrameGetData(document.textFrame);
  const STUTextFrameLine *const lines = STUTextFrameDataGetLines(data);
  const bool movingRight = direction == UITextLayoutDirectionRight;
  const auto navigationBounds = [](const STUTextFrameLine *line, const stu_label::TextInputLineCarets &carets) {
    size_t first = 0;
    size_t last = carets.visual.size() - 1;
    // A soft wrap after whitespace has a backward caret on this line. Crossing
    // the whitespace already enters the next line during arrow navigation.
    if (!line->isLastLine && line->trailingWhitespaceInTruncatedStringLength > 0 && first != last) {
      const NSUInteger end = line->rangeInTruncatedString.end + line->trailingWhitespaceInTruncatedStringLength;
      if (line->paragraphBaseWritingDirection == STUWritingDirectionLeftToRight)
        last -= carets.visual[last].index == end;
      else
        first += carets.visual[first].index == end;
    }
    return std::pair{first, last};
  };

  const auto *carets = &lineCarets(document, line);
  size_t index = carets->visualIndex(position.index, position.affinity);
  for (;;) {
    const auto [first, last] = navigationBounds(line, *carets);
    const size_t available = movingRight ? (index < last ? last - index : 0) : (index > first ? index - first : 0);
    if (offset <= available) {
      index = movingRight ? index + offset : index - offset;
      const auto &caret = carets->visual[index];
      return textPosition(caret.index, caret.affinityForMovement(movingRight));
    }
    offset -= available;
    const bool movingForward = movingRight == (line->paragraphBaseWritingDirection == STUWritingDirectionLeftToRight);
    const int32_t targetLineIndex = line->lineIndex + (movingForward ? 1 : -1);
    if (targetLineIndex < 0 || targetLineIndex >= data->lineCount)
      return nil;
    line = lines + targetLineIndex;
    carets = &lineCarets(document, line);
    const auto [targetFirst, targetLast] = navigationBounds(line, *carets);
    const bool targetLeft = movingForward == (line->paragraphBaseWritingDirection == STUWritingDirectionLeftToRight);
    index = targetLeft ? targetFirst : targetLast;
    if (--offset == 0) {
      const auto &caret = carets->visual[index];
      return textPosition(caret.index, caret.affinityForMovement(!targetLeft));
    }
  }
}

static NSRange characterRangeInDirection(STULabelDisplayedText *document,
                                         STULabelTextInputPosition *position,
                                         UITextLayoutDirection direction)
{
  // Like UITextView, this query extends in storage order: left looks backward,
  // and the other directions look forward. Visual neighbours can straddle a bidi run.
  NSString *const string = document.string;
  NSUInteger index = position.index;
  if (direction == UITextLayoutDirectionLeft) {
    if (index == 0)
      return NSMakeRange(0, 0);
    --index;
  } else if (index == string.length) {
    return NSMakeRange(index, 0);
  }
  return [string rangeOfComposedCharacterSequenceAtIndex:index];
}

static STULabelTextInputPosition *positionFarthestInDirection(STULabelDisplayedText *document,
                                                              STULabelTextInputRange *range,
                                                              UITextLayoutDirection direction)
{
  if (direction == UITextLayoutDirectionUp)
    return range.start;
  if (direction == UITextLayoutDirectionDown)
    return range.end;

  if (range.empty)
    return range.start;

  const bool wantsLeft = direction == UITextLayoutDirectionLeft;
  const NSUInteger start = range.start.index, end = range.end.index;
  const STUTextFrameLine *const first = lineForPosition(document, start, UITextStorageDirectionForward);
  const STUTextFrameLine *const last = lineForPosition(document, end, UITextStorageDirectionBackward);
  const stu_label::TextInputCaret *best = nullptr;
  UITextStorageDirection bestAffinity = UITextStorageDirectionForward;
  CGFloat bestX = wantsLeft ? CGFLOAT_MAX : -CGFLOAT_MAX;
  for (const STUTextFrameLine *line = first; line && line <= last; ++line) {
    const auto carets = lineCarets(document, line).visualCandidates(start, end);
    for (size_t i = 0; i < carets.size(); ++i) {
      const auto &caret = carets[wantsLeft ? i : carets.size() - 1 - i];
      if (caret.index < start || caret.index > end)
        continue;
      // At an endpoint, use the affinity facing into the selected text.
      const auto affinity = caret.index == start ? UITextStorageDirectionForward
          : caret.index == end ? UITextStorageDirectionBackward : caret.affinityForMovement(true);
      if (!caret.supports(affinity))
        continue;
      const CGFloat x = line->originX + caret.x;
      if (!best || (wantsLeft ? x < bestX : x > bestX)) {
        best = &caret;
        bestAffinity = affinity;
        bestX = x;
      }
      break;
    }
  }
  return best ? textPosition(best->index, bestAffinity) : range.start;
}

static STULabelTextInputPosition *lineTokenBoundary(const STUTextFrameLine *line, NSString *string, bool end)
{
  const NSUInteger start = line->rangeInTruncatedString.start;
  const NSUInteger index = end ? lineEndExcludingTerminator(line, string) : start;
  return textPosition(index, index == start ? UITextStorageDirectionForward : UITextStorageDirectionBackward);
}

// MARK: - Tokenization

struct TextInputTokenizerQuery {
  STULabelDisplayedText *document = nil;
  const STUTextFrameLine *line = nullptr;
  NSUInteger index = 0;
  UITextPosition *origin;
  UITextDirection direction;

  TextInputTokenizerQuery(STULabel *label, UITextPosition *position, UITextGranularity granularity, UITextDirection dir)
  : origin{position}, direction{dir}
  {
    const bool horizontal = dir == UITextLayoutDirectionLeft || dir == UITextLayoutDirectionRight;
    if (granularity == UITextGranularityLine && (dir == UITextLayoutDirectionUp || dir == UITextLayoutDirectionDown))
      direction = dir == UITextLayoutDirectionUp ? UITextStorageDirectionBackward : UITextStorageDirectionForward;
    if (!label || (granularity != UITextGranularityLine && !horizontal))
      return;
    document = textInputDocument(label);
    STULabelTextInputPosition *const p = validTextPosition(position, document);
    if (!p)
      return;
    line = lineForPosition(document, p);
    index = p.index;
    if (!line || !horizontal)
      return;
    const bool right = dir == UITextLayoutDirectionRight;
    const bool paragraphRTL = line->paragraphBaseWritingDirection == STUWritingDirectionRightToLeft;
    const bool towardEnd = right != paragraphRTL;
    const auto storage = towardEnd ? UITextStorageDirectionForward : UITextStorageDirectionBackward;
    direction = storage;
    if (granularity == UITextGranularityLine || line->width <= 0)
      return;

    using namespace stu_label;
    if (!line->_tokenCTLine && line->_ctLine) {
      // A single monotonic run following the paragraph reads in storage order.
      // UIKit can tokenize it without constructing a caret for each grapheme.
      const auto runs = glyphRuns(line->_ctLine);
      if (runs.count() == 1 && isMonotonicInParagraphDirection(GlyphRunRef{runs[0]}.status(), paragraphRTL))
        return;
    }
    const auto &carets = lineCarets(document, line);
    if (!carets.needsVisualTokenizerLookup)
      return;
    const auto side = right ? TextInputCaret::rightSide : TextInputCaret::leftSide;
    const size_t i = carets.visualIndex(index, p.affinity);
    const auto &caret = carets.caretBorderingGlyph(i, side);
    const bool glyphTowardEnd = towardEnd != bool(caret.runsOpposingParagraph & side);
    const auto glyphDirection = glyphTowardEnd ? UITextStorageDirectionForward : UITextStorageDirectionBackward;
    direction = glyphDirection;
    if (&caret != &carets.visual[i]) {
      origin = textPosition(caret.index, glyphDirection);
    } else if (caret.runsOpposingParagraph && caret.x == (right ? carets.visual.back().x : carets.visual.front().x)) {
      // Looking out of the line from an embedded run can otherwise re-enter
      // the same word. Continue in storage from the paragraph-side boundary.
      const NSUInteger edge = towardEnd ? line->rangeInTruncatedString.end : line->rangeInTruncatedString.start;
      if (index != edge)
        origin = textPosition(edge, storage);
    }
  }

  bool forward() const { return direction == UITextStorageDirectionForward; }

  const STUTextFrameLine *enclosingLine() const {
    if (!line)
      return nullptr;
    const STUTextFrameLine *unit = line;
    // At a shared offset, UIKit asks which unit is on the specified side of the boundary.
    if (forward() && !line->isLastLine && index == (NSUInteger)(line + 1)->rangeInTruncatedString.start)
      ++unit;
    else if (!forward() && line->lineIndex > 0 && index == (NSUInteger)line->rangeInTruncatedString.start)
      --unit;
    const NSUInteger start = unit->rangeInTruncatedString.start;
    const NSUInteger end = lineEndExcludingTerminator(unit, document.string);
    return (forward() ? start <= index && index < end : start < index && index <= end) ? unit : nullptr;
  }
};

@interface STULabelTextInputTokenizer : UITextInputStringTokenizer
- (instancetype)initWithLabel:(STULabel *)label;
@end

@implementation STULabelTextInputTokenizer {
  __weak STULabel *_label;
}
- (instancetype)initWithLabel:(STULabel *)label
{
  if ((self = [super initWithTextInput:label]))
    _label = label;
  return self;
}
- (nullable UITextRange *)rangeEnclosingPosition:(UITextPosition *)position
                                 withGranularity:(UITextGranularity)granularity
                                     inDirection:(UITextDirection)direction
{
  const TextInputTokenizerQuery q{_label, position, granularity, direction};
  if (granularity != UITextGranularityLine)
    return [super rangeEnclosingPosition:q.origin withGranularity:granularity inDirection:q.direction];
  const auto *line = q.enclosingLine();
  return line ? [[STULabelTextInputRange alloc] initWithStart:lineTokenBoundary(line, q.document.string, false)
                                                         end:lineTokenBoundary(line, q.document.string, true)] : nil;
}
- (BOOL)isPosition:(UITextPosition *)position withinTextUnit:(UITextGranularity)granularity
       inDirection:(UITextDirection)direction
{
  const TextInputTokenizerQuery q{_label, position, granularity, direction};
  return granularity == UITextGranularityLine ? q.enclosingLine() != nullptr
         : [super isPosition:q.origin withinTextUnit:granularity inDirection:q.direction];
}
- (BOOL)isPosition:(UITextPosition *)position atBoundary:(UITextGranularity)granularity
       inDirection:(UITextDirection)direction
{
  const TextInputTokenizerQuery q{_label, position, granularity, direction};
  if (granularity != UITextGranularityLine)
    return [super isPosition:q.origin atBoundary:granularity inDirection:q.direction];
  return q.line && q.index == (q.forward() ? lineEndExcludingTerminator(q.line, q.document.string)
                                           : (NSUInteger)q.line->rangeInTruncatedString.start);
}
- (nullable UITextPosition *)positionFromPosition:(UITextPosition *)position toBoundary:(UITextGranularity)granularity
                                      inDirection:(UITextDirection)direction
{
  const TextInputTokenizerQuery q{_label, position, granularity, direction};
  if (granularity != UITextGranularityLine)
    return [super positionFromPosition:q.origin toBoundary:granularity inDirection:q.direction];
  if (!q.line)
    return nil;
  const auto *line = q.line;
  NSString *const string = q.document.string;
  const NSUInteger end = lineEndExcludingTerminator(line, string);
  if (q.forward()) {
    if (q.index < end)
      return lineTokenBoundary(line, string, true);
    if (line->isLastLine)
      return nil;
    ++line;
    // At a soft wrap the next line starts at exactly this index. Advance to its
    // far boundary so repeated traversal always progresses in storage.
    return lineTokenBoundary(line, string, q.index == (NSUInteger)line->rangeInTruncatedString.start);
  }
  if (q.index > end)
    return lineTokenBoundary(line, string, true); // In or immediately after a hard break.
  if (q.index > (NSUInteger)line->rangeInTruncatedString.start)
    return lineTokenBoundary(line, string, false);
  if (line->lineIndex == 0)
    return nil;
  --line;
  return lineTokenBoundary(line, string, q.index != lineEndExcludingTerminator(line, string));
}
@end

// MARK: - Interaction and selection lifetime

@implementation STULabelTextInteraction {
  __weak STULabel *_label;
  UITextInteraction *_interaction;
  __weak UIContextMenuConfiguration *_selectionMenu;
  STULabelDisplayedText *_pendingDocument;
}

- (instancetype)initWithLabel:(STULabel *)label
{
  if ((self = [super init]))
    _label = label;
  return self;
}

- (UITextInteraction *)stu_interaction
{
  if (!_interaction) {
    _interaction = [UITextInteraction textInteractionForMode:UITextInteractionModeNonEditable];
    _interaction.delegate = self;
    _interaction.textInput = _label;
  }
  return _interaction;
}

- (void)stu_invalidate
{
  _interaction.delegate = nil;
  _interaction.textInput = nil;
  _label = nil;
}

- (void)stu_textDidDisplay
{
  STULabel *const label = _label;
  if (!label)
    return;
  if (!_stu_selection && !label.isSelectable) {
    _stu_document = nil;
    return;
  }

  STULabelDisplayedText *const old = _pendingDocument ?: _stu_document;
  STULabelDisplayedText *const linked = label.stu_displayedLinkDocument;
  STUTextFrame *const frame = linked.textFrame ?: [label.layer stu_temporaryTextFrame];
  if (old.textFrame == frame && old.displayScale == label.layer.contentsScale && (!linked || linked == old)) {
    [old moveToOrigin:label.textFrameOrigin];
    return;
  }

  STULabelDisplayedText *const next = linked ?: [[STULabelDisplayedText alloc] initWithLabel:label textFrame:frame];
  // A delegate may redraw synchronously and then prepare yet another layout. Keep the
  // latest actual display until the current pair of callbacks has finished.
  if (_pendingDocument) {
    _pendingDocument = next;
    return;
  }
  [self stu_publishDocument:next];
}

- (void)stu_publishDocument:(STULabelDisplayedText *)next
{
  STULabelDisplayedText *const old = _stu_document;
  STUTextFrame *const frame = next.textFrame;
  if (old.textFrame == frame) {
    // Caret coordinates are relative to each line and survive view placement changes.
    next->_carets = std::move(old->_carets);
    _stu_document = next;
    return;
  }

  const bool textChanged = old && (_stu_inputDelegate || _stu_selection) &&
      (old.length != next.length || ![old.string isEqualToString:next.string]);
  STULabelTextInputRange *const selection = textChanged ? nil : selectableRange(_stu_selection, frame);
  // Clipping a temporary selection still leaves it owned by the same menu.
  [self stu_commitDocument:next selection:selection menu:_selectionMenu textChanged:textChanged];
}

- (void)stu_commitDocument:(STULabelDisplayedText *)document
                 selection:(STULabelTextInputRange *)selection
                      menu:(UIContextMenuConfiguration *)menu
               textChanged:(bool)textChanged
{
  STULabel *const label = _label;
  const bool selectionChanged = _stu_selection != selection && ![_stu_selection isEqual:selection];
  id<UITextInputDelegate> const delegate = textChanged || selectionChanged ? _stu_inputDelegate : nil;
  const bool outermost = !_pendingDocument;
  if (outermost)
    _pendingDocument = document;

  // Queries in will-change callbacks must see the complete old presentation.
  if (textChanged)
    [delegate textWillChange:label];
  if (selectionChanged)
    [delegate selectionWillChange:label];
  _stu_document = selection || label.isSelectable ? document : nil;
  _stu_selection = selection;
  _selectionMenu = selection ? menu : nil;
  if (textChanged)
    [delegate textDidChange:label];
  if (selectionChanged)
    [delegate selectionDidChange:label];
  if (outermost) {
    while (_pendingDocument != document && (_stu_selection || label.isSelectable)) {
      document = _pendingDocument;
      [self stu_publishDocument:document];
    }
    _pendingDocument = nil;
  }
}

- (void)stu_setSelection:(STULabelTextInputRange *)selection
             inDocument:(STULabelDisplayedText *)document
                   menu:(UIContextMenuConfiguration *)menu
{
  selection = selectableRange(selection, document.textFrame);
  [self stu_commitDocument:document selection:selection menu:menu textChanged:false];
}

- (void)stu_selectLink:(STUTextLink *)link
            inDocument:(STULabelDisplayedText *)document
               forMenu:(UIContextMenuConfiguration *)configuration
{
  // Leave a user's selection alone. A new menu may replace a temporary menu selection.
  if (_stu_selection && !_selectionMenu)
    return;
  STULabelTextInputRange *const range = validTextRange(textRange(link.rangeInTruncatedString), document);
  if (range)
    [self stu_setSelection:range inDocument:document menu:configuration];
}

- (void)stu_endMenu:(UIContextMenuConfiguration *)configuration
{
  if (_selectionMenu == configuration)
    [self stu_setSelection:nil inDocument:_stu_document menu:nil];
}

- (BOOL)interactionShouldBegin:(UITextInteraction *__unused)interaction atPoint:(CGPoint)point
{
  STULabel *const label = _label;
  return label.enabled && label.isSelectable && ![label stu_interactiveLinkAtPoint:point];
}

@end

@implementation STULabel (UITextInput)

@dynamic textInteraction;

// MARK: - Text and selection

- (BOOL)hasText
{
  return textInputDocument(self).length != 0;
}

- (void)insertText:(NSString *__unused)text
{}
- (void)deleteBackward
{}

- (nullable NSString *)textInRange:(UITextRange *)range
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r)
    return nil;
  return [document.string substringWithRange:stringRange(r)];
}

- (void)replaceRange:(UITextRange *__unused)range withText:(NSString *__unused)text
{}

- (nullable UITextRange *)selectedTextRange
{
  return selectedTextRange(self);
}

- (void)setSelectedTextRange:(nullable UITextRange *)range
{
  STULabelTextInteraction *const interaction = [self stu_textInteractionCreatingIfNeeded:range != nil];
  STULabelDisplayedText *const document = range ? textInputDocument(self) : interaction.stu_document;
  STULabelTextInputRange *const selection = validTextRange(range, document);
  if (!range || selection)
    [interaction stu_setSelection:selection inDocument:document menu:nil];
}

- (nullable UITextRange *)markedTextRange
{
  return nil;
}
- (nullable NSDictionary<NSAttributedStringKey, id> *)markedTextStyle
{
  return nil;
}
- (void)setMarkedTextStyle:(NSDictionary<NSAttributedStringKey, id> *__unused)markedTextStyle
{}
- (void)setMarkedText:(NSString *__unused)markedText selectedRange:(NSRange __unused)selectedRange
{}
- (void)unmarkText
{}

// MARK: - Positions and ranges

- (UITextPosition *)beginningOfDocument
{
  return textPosition(0);
}
- (UITextPosition *)endOfDocument
{
  return textPosition(textInputDocument(self).length);
}

- (nullable UITextRange *)textRangeFromPosition:(UITextPosition *)fromPosition toPosition:(UITextPosition *)toPosition
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const from = validTextPosition(fromPosition, document);
  STULabelTextInputPosition *const to = validTextPosition(toPosition, document);
  if (!from || !to)
    return nil;
  // UIKit supplies the endpoints in either order while moving selection handles.
  STULabelTextInputPosition *const start = from.index <= to.index ? from : to;
  STULabelTextInputPosition *const end = from.index <= to.index ? to : from;
  return [[STULabelTextInputRange alloc] initWithStart:start end:end];
}

- (nullable UITextPosition *)positionFromPosition:(UITextPosition *)position offset:(NSInteger)offset
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  if (!p)
    return nil;
  if (offset == 0)
    return p;
  // Validate the signed delta before adding it, including NSIntegerMin.
  const NSInteger index = (NSInteger)p.index;
  if (offset < -index || offset > (NSInteger)document.length - index)
    return nil;
  return textPosition(index + offset);
}

- (nullable UITextPosition *)positionFromPosition:(UITextPosition *)position
                                      inDirection:(UITextLayoutDirection)direction
                                           offset:(NSInteger)offset
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  if (!p || offset < 0)
    return nil;
  if (direction == UITextLayoutDirectionLeft || direction == UITextLayoutDirectionRight)
    return positionInHorizontalDirection(document, p, direction, (NSUInteger)offset);
  return positionInVerticalDirection(document, p, direction, offset);
}

- (NSComparisonResult)comparePosition:(UITextPosition *)position toPosition:(UITextPosition *)other
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  STULabelTextInputPosition *const otherP = validTextPosition(other, document);
  if (!p || !otherP)
    return NSOrderedSame;
  return p.index < otherP.index ? NSOrderedAscending : p.index > otherP.index ? NSOrderedDescending : NSOrderedSame;
}

- (NSInteger)offsetFromPosition:(UITextPosition *)from toPosition:(UITextPosition *)to
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const start = validTextPosition(from, document);
  STULabelTextInputPosition *const end = validTextPosition(to, document);
  if (!start || !end)
    return 0;
  return (NSInteger)end.index - (NSInteger)start.index;
}

- (nullable id<UITextInputDelegate>)inputDelegate
{
  return [self stu_textInteractionCreatingIfNeeded:false].stu_inputDelegate;
}
- (void)setInputDelegate:(nullable id<UITextInputDelegate>)inputDelegate
{
  [self stu_textInteractionCreatingIfNeeded:inputDelegate != nil].stu_inputDelegate = inputDelegate;
}

- (id<UITextInputTokenizer>)tokenizer
{
  STULabelTextInteraction *const interaction = textInteraction(self);
  if (!interaction.stu_tokenizer) {
    interaction.stu_tokenizer = [[STULabelTextInputTokenizer alloc] initWithLabel:self];
  }
  return interaction.stu_tokenizer;
}

- (nullable UITextPosition *)positionWithinRange:(UITextRange *)range
                             farthestInDirection:(UITextLayoutDirection)direction
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r)
    return nil;
  return positionFarthestInDirection(document, r, direction);
}

- (nullable UITextRange *)characterRangeByExtendingPosition:(UITextPosition *)position
                                                inDirection:(UITextLayoutDirection)direction
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  if (!p)
    return nil;
  const NSRange range = characterRangeInDirection(document, p, direction);
  if (range.length == 0)
    return nil;
  return textRange(range);
}

- (NSWritingDirection)baseWritingDirectionForPosition:(UITextPosition *)position
                                          inDirection:(UITextStorageDirection)direction
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  return p ? baseWritingDirectionAtPosition(document, p.index, direction) : NSWritingDirectionNatural;
}

- (void)setBaseWritingDirection:(NSWritingDirection __unused)writingDirection forRange:(UITextRange *__unused)range
{}

// MARK: - Geometry and hit testing

- (CGRect)firstRectForRange:(UITextRange *)range
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r)
    return CGRectZero;
  if (r.empty)
    return caretRect(document, r.start);
  CGRect bounds = CGRectNull;
  forEachSelectionRect(document, stringRange(r), true, [&](CGRect rect, NSWritingDirection, bool, bool) {
    bounds = CGRectUnion(bounds, rect);
  });
  return CGRectIsNull(bounds) ? CGRectZero : bounds;
}

- (CGRect)caretRectForPosition:(UITextPosition *)position
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  return p ? caretRect(document, p) : CGRectZero;
}

- (NSArray<UITextSelectionRect *> *)selectionRectsForRange:(UITextRange *)range
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r || r.empty)
    return @[];
  NSMutableArray<UITextSelectionRect *> *const result = [NSMutableArray array];
  forEachSelectionRect(document, stringRange(r), false, [&](CGRect rect, NSWritingDirection direction,
                                                             bool containsStart, bool containsEnd) {
    [result addObject:[[STULabelTextSelectionRect alloc] initWithRect:rect writingDirection:direction
                                                       containsStart:containsStart containsEnd:containsEnd]];
  });
  return result;
}

- (nullable UITextPosition *)closestPositionToPoint:(CGPoint)point
{
  STULabelDisplayedText *const document = textInputDocument(self);
  return positionClosestToX(document, lineClosestToY(document, point.y), point.x);
}

- (nullable UITextPosition *)closestPositionToPoint:(CGPoint)point withinRange:(UITextRange *)range
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r)
    return nil;
  if (r.empty)
    return r.start;
  const STUTextFrameLine *const hitLine = lineClosestToY(document, point.y);
  STULabelTextInputPosition *const p = positionClosestToX(document, hitLine, point.x);
  const NSUInteger start = r.start.index;
  const NSUInteger end = r.end.index;
  if (start <= p.index && p.index <= end) {
    // A bidi boundary or soft wrap has two visual carets at one storage offset.
    const bool beforeStart = p.index == start && start > 0 && p.affinity == UITextStorageDirectionBackward;
    const bool afterEnd = p.index == end && end < document.length && p.affinity == UITextStorageDirectionForward;
    if (!beforeStart && !afterEnd)
      return p;
  }

  const auto *first = lineForPosition(document, start, UITextStorageDirectionForward);
  const auto *last = lineForPosition(document, end, UITextStorageDirectionBackward);
  if (!first || !last)
    return r.start;
  const auto *line = std::clamp(hitLine, first, last);
  const CGFloat x = lineOffset(document, line, point.x);
  if (const auto *caret = lineCarets(document, line).closestInRange(x, start, end)) {
    const auto affinity = caret->index == start ? UITextStorageDirectionForward
        : caret->index == end ? UITextStorageDirectionBackward : caret->affinityForMovement(caret->x >= x);
    return textPosition(caret->index, affinity);
  }
  // A permitted UTF-16 range can lie entirely inside a composed character.
  const CGRect startCaret = caretRect(document, r.start);
  const CGRect endCaret = caretRect(document, r.end);
  return ABS(CGRectGetMidX(startCaret) - point.x) <= ABS(CGRectGetMidX(endCaret) - point.x)
      ? r.start : r.end;
}

- (nullable UITextRange *)characterRangeAtPoint:(CGPoint)point
{
  STULabelDisplayedText *const document = textInputDocument(self);
  const NSRange range = characterRangeAtPoint(document, lineClosestToY(document, point.y), point.x);
  if (range.length == 0)
    return nil;
  return textRange(range);
}

- (nullable NSDictionary<NSAttributedStringKey, id> *)textStylingAtPosition:(UITextPosition *)position
                                                                inDirection:(UITextStorageDirection)direction
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  if (!p || document.length == 0)
    return nil;
  const NSUInteger index = characterIndexAtPosition(p.index, document.length, direction);
  return [document.textFrame attributesAtIndexInTruncatedString:index];
}

- (nullable UITextPosition *)positionWithinRange:(UITextRange *)range atCharacterOffset:(NSInteger)offset
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r || offset < 0)
    return nil;
  const NSUInteger unsignedOffset = (NSUInteger)offset;
  if (unsignedOffset > r.end.index - r.start.index)
    return nil;
  if (unsignedOffset == 0)
    return r.start;
  const NSUInteger index = r.start.index + unsignedOffset;
  return index == r.end.index ? r.end : textPosition(index);
}

- (NSInteger)characterOffsetOfPosition:(UITextPosition *)position withinRange:(UITextRange *)range
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!p || !r || p.index < r.start.index || p.index > r.end.index)
    return 0;
  return (NSInteger)p.index - (NSInteger)r.start.index;
}

- (__kindof UIView *)textInputView
{
  return self;
}
- (UITextStorageDirection)selectionAffinity
{
  STULabelTextInputRange *const range = selectedTextRange(self);
  return range ? range.end.affinity : UITextStorageDirectionForward;
}
- (void)setSelectionAffinity:(UITextStorageDirection)selectionAffinity
{
  STULabelTextInputRange *const range = selectedTextRange(self);
  if (!range || range.end.affinity == selectionAffinity)
    return;
  STULabelTextInputPosition *const end = textPosition(range.end.index, selectionAffinity);
  self.selectedTextRange = [[STULabelTextInputRange alloc] initWithStart:range.start end:end];
}

// MARK: - Responder actions

- (void)copy:(id __unused)sender
{
  UITextRange *const range = self.selectedTextRange;
  if (!range || range.empty)
    return;
  STUTextFrame *const frame = textInteraction(self).stu_document.textFrame;
  NSString *string;
  if (frame && (__STUTextFrameGetData(frame)->flags & STUTextFrameHasTextAttachment)) {
    NSAttributedString *const selection = [self attributedTextInRange:range];
    string = [selection stu_attributedStringByReplacingSTUAttachmentsWithStringRepresentations].string;
  } else {
    string = [self textInRange:range];
  }
  if (string.length != 0)
    UIPasteboard.generalPasteboard.string = string;
}

- (void)cut:(id __unused)sender
{}
- (void)paste:(id __unused)sender
{}
- (void)delete:(id __unused)sender
{}

- (void)selectAll:(id __unused)sender
{
  self.selectedTextRange = textRange(NSMakeRange(0, textInputDocument(self).length));
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender
{
  if (action == @selector(copy:)) {
    UITextRange *const range = self.selectedTextRange;
    return range && !range.empty;
  }
  if (action == @selector(selectAll:))
    return self.hasText;
  if (action == @selector(cut:) || action == @selector(paste:) || action == @selector(delete:)) {
    return NO;
  }
  // UIKit provides services such as Look Up, Translate, Search Web and Share through
  // responder actions. Let the responder chain validate those system-owned actions.
  return [super canPerformAction:action withSender:sender];
}

- (BOOL)shouldChangeTextInRange:(UITextRange *__unused)range replacementText:(NSString *__unused)text
{
  return NO;
}

- (NSAttributedString *)attributedTextInRange:(UITextRange *)range
{
  STULabelDisplayedText *const document = textInputDocument(self);
  STULabelTextInputRange *const r = validTextRange(range, document);
  if (!r)
    return [[NSAttributedString alloc] initWithString:@""];
  return [document.textFrame.truncatedAttributedString attributedSubstringFromRange:stringRange(r)];
}

- (void)insertAttributedText:(NSAttributedString *__unused)string
{}
- (void)replaceRange:(UITextRange *__unused)range withAttributedText:(NSAttributedString *__unused)attributedText
{}
- (void)setAttributedMarkedText:(NSAttributedString *__unused)markedText
                  selectedRange:(NSRange __unused)selectedRange API_UNAVAILABLE(watchos)
{}

- (BOOL)isEditable
{
  return NO;
}

@end
