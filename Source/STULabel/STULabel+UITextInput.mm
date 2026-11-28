// Copyright 2026 Stephan Tolksdorf

#import "STULabel+UITextInput-Internal.h"

#import "STULabelLayer.h"
#import "STUTextAttachment.h"
#import "STUTextFrame.h"
#import "STUTextFrame-Unsafe.h"
#import "STUTextFrame-Internal.hpp"
#import "Internal/TextInputCarets.hpp"
#import "Internal/TextLineSpansPath.hpp"

using stu_label::lineEndExcludingTerminator;

@interface STULabelTextInputPosition : UITextPosition <NSCopying> {
@private
  NSUInteger _index;
  UITextStorageDirection _affinity;
}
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
- (NSUInteger)index
{
  return _index;
}
- (UITextStorageDirection)affinity
{
  return _affinity;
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

@interface STULabelTextInputRange : UITextRange <NSCopying> {
@private
  STULabelTextInputPosition *_startPosition;
  STULabelTextInputPosition *_endPosition;
}
@property (nonatomic, readonly) STULabelTextInputPosition *startPosition;
@property (nonatomic, readonly) STULabelTextInputPosition *endPosition;
- (instancetype)initWithStart:(STULabelTextInputPosition *)start end:(STULabelTextInputPosition *)end;
@end

@implementation STULabelTextInputRange
- (instancetype)initWithStart:(STULabelTextInputPosition *)start end:(STULabelTextInputPosition *)end
{
  if ((self = [super init])) {
    _endPosition = [end copy];
    // A collapsed range has one visual caret even when its endpoints arrive
    // with different affinities at a soft wrap or a bidirectional boundary.
    _startPosition = start.index == end.index ? _endPosition : [start copy];
  }
  return self;
}
- (UITextPosition *)start
{
  return _startPosition;
}
- (UITextPosition *)end
{
  return _endPosition;
}
- (BOOL)isEmpty
{
  return _startPosition == _endPosition;
}
- (id)copyWithZone:(NSZone *__unused)zone
{
  return self;
}
- (STULabelTextInputPosition *)startPosition
{
  return _startPosition;
}
- (STULabelTextInputPosition *)endPosition
{
  return _endPosition;
}
- (BOOL)isEqual:(id)object
{
  return [object isKindOfClass:STULabelTextInputRange.class] &&
         [_startPosition isEqual:((STULabelTextInputRange *)object)->_startPosition] &&
         [_endPosition isEqual:((STULabelTextInputRange *)object)->_endPosition];
}
- (NSUInteger)hash
{
  return _startPosition.hash ^ (_endPosition.hash * 0x9e3779b9u);
}
@end

@interface STULabelTextInputDocument : NSObject {
@public
  std::shared_ptr<stu_label::TextInputCaretCache> _carets;
}

@property (nonatomic, strong, readonly) STUTextFrame *textFrame;
@property (nonatomic, copy, readonly) NSString *string;
@property (nonatomic, readonly) CGPoint frameOrigin;
@property (nonatomic, readonly) CGFloat displayScale;
@property (nonatomic, strong, readonly) STUTextLinkArray *links;
@property (nonatomic, strong, readonly, nullable) STULabelTextInputRange *selectedTextRange;

- (instancetype)initWithTextFrame:(STUTextFrame *)textFrame
                           string:(NSString *)string
                      frameOrigin:(CGPoint)frameOrigin
                     displayScale:(CGFloat)displayScale
                            links:(STUTextLinkArray *)links
                selectedTextRange:(nullable STULabelTextInputRange *)selectedTextRange;

- (STULabelTextInputDocument *)documentWithSelectedTextRange:(nullable STULabelTextInputRange *)selectedTextRange;

@end

@implementation STULabelTextInputDocument

- (instancetype)initWithTextFrame:(STUTextFrame *)textFrame
                           string:(NSString *)string
                      frameOrigin:(CGPoint)frameOrigin
                     displayScale:(CGFloat)displayScale
                            links:(STUTextLinkArray *)links
                selectedTextRange:(STULabelTextInputRange *)selectedTextRange
{
  if ((self = [super init])) {
    _textFrame = textFrame;
    _string = [string copy];
    _frameOrigin = frameOrigin;
    _displayScale = displayScale;
    _links = links;
    _selectedTextRange = selectedTextRange;
  }
  return self;
}

- (STULabelTextInputDocument *)documentWithSelectedTextRange:(STULabelTextInputRange *)selectedTextRange
{
  STULabelTextInputDocument *const document = [[STULabelTextInputDocument alloc] initWithTextFrame:_textFrame
                                                                                          string:_string
                                                                                     frameOrigin:_frameOrigin
                                                                                    displayScale:_displayScale
                                                                                           links:_links
                                                                               selectedTextRange:selectedTextRange];
  document->_carets = _carets;
  return document;
}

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

static STU_INLINE STULabelTextInputPosition *textPosition(NSUInteger index)
{
  return [[STULabelTextInputPosition alloc] initWithIndex:index affinity:UITextStorageDirectionForward];
}

static STU_INLINE STULabelTextInputPosition *textPosition(NSUInteger index, UITextStorageDirection affinity)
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
  const NSUInteger start = range.startPosition.index;
  return NSMakeRange(start, range.endPosition.index - start);
}

STULabelTextInputRange *STULabelTextInputRangeForLink(STUTextLink *link)
{
  return textRange(link.rangeInTruncatedString);
}

static STULabelTextInputPosition *validTextPosition(UITextPosition *position, NSString *string)
{
  if (![position isKindOfClass:STULabelTextInputPosition.class])
    return nil;
  STULabelTextInputPosition *const p = (STULabelTextInputPosition *)position;
  if (p.index > string.length)
    return nil;
  return p;
}

static STULabelTextInputRange *validTextRange(UITextRange *range, NSString *string)
{
  if (![range isKindOfClass:STULabelTextInputRange.class])
    return nil;
  STULabelTextInputRange *const r = (STULabelTextInputRange *)range;
  STULabelTextInputPosition *const start = validTextPosition(r.startPosition, string);
  STULabelTextInputPosition *const end = validTextPosition(r.endPosition, string);
  if (!start || !end || start.index > end.index)
    return nil;
  return r;
}

static STU_INLINE STULabelTextInteraction *textInteraction(STULabel *self) { return [self stu_textInteraction]; }

static void updateVisibleDocument(STULabel *self, STULabelTextInteraction *interaction)
{
  if (interaction.stu_isPublishingDocument)
    return;

  STUTextFrame *const textFrame = self.textFrame;
  const CGPoint frameOrigin = self.textFrameOrigin;
  const CGFloat displayScale = self.layer.contentsScale;
  STULabelTextInputDocument *const oldDocument = interaction.stu_document;
  if (oldDocument && oldDocument.textFrame == textFrame && CGPointEqualToPoint(oldDocument.frameOrigin, frameOrigin) &&
      oldDocument.displayScale == displayScale) {
    return;
  }

  NSString *const string = textFrame.truncatedAttributedString.string;
  const bool textDidChange = oldDocument && ![oldDocument.string isEqualToString:string];
  STULabelTextInputRange *const selection = textDidChange ? nil : oldDocument.selectedTextRange;
  STULabelTextInputDocument *const newDocument = [[STULabelTextInputDocument alloc] initWithTextFrame:textFrame
                                                                                               string:string
                                                                                          frameOrigin:frameOrigin
                                                                                         displayScale:displayScale
                                                                                                links:self.links
                                                                                    selectedTextRange:selection];
  if (oldDocument && oldDocument.textFrame == textFrame)
    newDocument->_carets = oldDocument->_carets;
  if (!oldDocument || !textDidChange) {
    interaction.stu_document = newDocument;
    return;
  }

  interaction.stu_isPublishingDocument = true;
  const bool hadSelection = oldDocument.selectedTextRange != nil;
  id<UITextInputDelegate> const inputDelegate = interaction.stu_inputDelegate;
  [inputDelegate textWillChange:self];
  if (hadSelection)
    [inputDelegate selectionWillChange:self];
  interaction.stu_document = newDocument;
  [inputDelegate textDidChange:self];
  if (hadSelection)
    [inputDelegate selectionDidChange:self];
  interaction.stu_isPublishingDocument = false;
}

static STU_INLINE STULabelTextInputDocument *textInputDocument(STULabel *self)
{
  STULabelTextInteraction *const interaction = textInteraction(self);
  updateVisibleDocument(self, interaction);
  return interaction.stu_document;
}

static STULabelTextInputRange *selectedTextRange(STULabel *self)
{
  STULabelTextInteraction *const interaction = textInteraction(self);
  // Asking about a selection on an inactive label doesn't require a text frame.
  if (!interaction.stu_document)
    return nil;
  updateVisibleDocument(self, interaction);
  return interaction.stu_document.selectedTextRange;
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
  NSUInteger start = requested.startPosition.index;
  const NSUInteger end = requested.endPosition.index;
  const auto clippedRange = [&](NSUInteger clippedEnd) {
    // Retain the visual affinity of each endpoint that survives clipping.
    auto *const first = start == requested.startPosition.index ? requested.startPosition : textPosition(start);
    auto *const last = clippedEnd == end ? requested.endPosition : textPosition(clippedEnd, UITextStorageDirectionBackward);
    return [[STULabelTextInputRange alloc] initWithStart:first end:last];
  };
  const auto &first = frame.paragraph(frame.index(IndexInTruncatedString{start}));
  for (auto p = &first; p != frame.paragraphs().end() && p->rangeInTruncatedString.start < (NSInteger)end; ++p) {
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
  return start == requested.startPosition.index ? requested : clippedRange(end);
}

static STUTextFrameGraphemeClusterRange clusterAtX(STULabelTextInputDocument *document,
                                                   const STUTextFrameLine *line, CGFloat x)
{
  using namespace stu_label;
  if (!line)
    return {};
  ThreadLocalArenaAllocator::InitialBuffer<2048> buffer;
  ThreadLocalArenaAllocator allocator{Ref{buffer}};
  const TextFrame &frame = textFrameRef(document.textFrame);
  const CGFloat offset = (x - document.frameOrigin.x) / frame.textScaleFactor - line->originX;
  return static_cast<STUTextFrameGraphemeClusterRange>(
      frame.lines()[line->lineIndex].rangeOfGraphemeClusterAtXOffset(offset));
}

static const STUTextFrameLine *lineForPosition(STULabelTextInputDocument *document,
                                               STULabelTextInputPosition *position)
{
  STUTextFrame *const textFrame = document.textFrame;
  const STUTextFrameData *const data = __STUTextFrameGetData(textFrame);
  if (data->lineCount == 0)
    return nullptr;
  const NSUInteger index = position.index;
  const STUTextFrameRange range = [textFrame rangeForRangeInTruncatedString:NSMakeRange(index, 0)];
  const auto *line = STUTextFrameDataGetLines(data) + MIN((int32_t)range.start.lineIndex, data->lineCount - 1);
  // A soft wrap shares an offset across lines. After a hard break both
  // affinities belong to the new line.
  if (position.affinity == UITextStorageDirectionBackward && line->lineIndex > 0
      && index == (NSUInteger)line->rangeInTruncatedString.start
      && index == lineEndExcludingTerminator(line - 1, document.string))
    --line;
  return line;
}

static const stu_label::TextInputLineCarets &lineCarets(STULabelTextInputDocument *document,
                                                       const STUTextFrameLine *line)
{
  if (!document->_carets)
    document->_carets = std::make_shared<stu_label::TextInputCaretCache>();
  const auto &frameLine = stu_label::textFrameRef(document.textFrame).lines()[line->lineIndex];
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

static CGRect caretRect(STULabelTextInputDocument *document, STULabelTextInputPosition *position)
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
static void forEachSelectionRect(STULabelTextInputDocument *document, NSRange range,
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
    const auto emit = [&] {
      if (covered.isEmpty())
        return;
      const CGRect rect = CGRectMake(bounds.origin.x + horizontal.start * scales.textFrameScale, bounds.origin.y,
                                     (horizontal.end - horizontal.start) * scales.textFrameScale, bounds.size.height);
      body(rect, rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight,
           covered.contains(selected.start), covered.contains(selected.end - 1));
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
        emit();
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
    emit();
    if (firstLineOnly)
      break;
  }
}

// Hit testing first chooses an insertion line, including lines without glyphs.
static const STUTextFrameLine *lineClosestToY(STULabelTextInputDocument *document, CGFloat y)
{
  using namespace stu_label;
  const TextFrame &frame = textFrameRef(document.textFrame);
  if (frame.lineCount == 0)
    return nullptr;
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

static STULabelTextInputPosition *positionClosestToX(STULabelTextInputDocument *document,
                                                      const STUTextFrameLine *line, CGFloat x)
{
  if (!line)
    return textPosition(0);
  if (line->width == 0)
    return textPosition(line->rangeInTruncatedString.start);
  const auto &carets = lineCarets(document, line).visual;
  const CGFloat scale = __STUTextFrameGetData(document.textFrame)->textScaleFactor;
  x = std::clamp<CGFloat>((x - document.frameOrigin.x) / scale - line->originX, 0, line->width);
  auto right = std::lower_bound(carets.begin(), carets.end(), x,
                               [](const auto &caret, CGFloat x) { return caret.x < x; });
  const bool useRight = right != carets.end()
      && (right == carets.begin() || right->x - x <= x - (right - 1)->x);
  // At coincident bidi edges, choose the edge bordering the glyph under the point.
  const auto &caret = useRight ? *right : *(right - 1);
  return textPosition(caret.index, caret.affinityForMovement(useRight));
}

static STULabelTextInputPosition *positionClosestToPoint(STULabelTextInputDocument *document, CGPoint point)
{
  return positionClosestToX(document, lineClosestToY(document, point.y), point.x);
}

static NSUInteger characterIndexAtPosition(NSUInteger index, NSUInteger length, UITextStorageDirection direction)
{
  if (index > 0 && (direction == UITextStorageDirectionBackward || index == length))
    return index - 1;
  return index;
}

static NSWritingDirection
baseWritingDirectionAtPosition(STULabelTextInputDocument *document, NSUInteger index, UITextStorageDirection direction)
{
  STUTextFrame *const textFrame = document.textFrame;
  index = characterIndexAtPosition(index, document.string.length, direction);
  const STUTextFrameRange range = [textFrame rangeForRangeInTruncatedString:NSMakeRange(index, 0)];
  const STUTextFrameData *const data = __STUTextFrameGetData(textFrame);
  if (data->lineCount == 0 || data->paragraphCount == 0)
    return NSWritingDirectionNatural;
  const int32_t lineIndex = MIN((int32_t)range.start.lineIndex, data->lineCount - 1);
  const STUTextFrameLine *const line = STUTextFrameDataGetLines(data) + lineIndex;
  const STUTextFrameParagraph *const paragraph = STUTextFrameDataGetParagraphs(data) + line->paragraphIndex;
  return (NSWritingDirection)paragraph->baseWritingDirection;
}

static STULabelTextInputPosition *positionOnAdjacentLine(STULabelTextInputDocument *document,
                                                         STULabelTextInputPosition *position,
                                                         CGRect caret,
                                                         UITextLayoutDirection direction)
{
  STUTextFrame *const textFrame = document.textFrame;
  const STUTextFrameLine *const line = lineForPosition(document, position);
  if (!line)
    return position;
  const int32_t lineOffset = direction == UITextLayoutDirectionUp ? -1 : 1;
  const int32_t targetLineIndex = line->lineIndex + lineOffset;
  const STUTextFrameData *const data = __STUTextFrameGetData(textFrame);
  if (targetLineIndex < 0 || targetLineIndex >= data->lineCount)
    return position;

  const STUTextFrameLine *const targetLine = STUTextFrameDataGetLines(data) + targetLineIndex;
  return positionClosestToX(document, targetLine, CGRectGetMidX(caret));
}

static bool areEqualTextPositions(STULabelTextInputPosition *a, STULabelTextInputPosition *b)
{
  return a.index == b.index && a.affinity == b.affinity;
}

static STULabelTextInputPosition *positionInHorizontalDirection(STULabelTextInputDocument *document,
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

static NSRange characterRangeInDirection(STULabelTextInputDocument *document,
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

static STULabelTextInputPosition *positionFarthestInDirection(STULabelTextInputDocument *document,
                                                              STULabelTextInputRange *range,
                                                              UITextLayoutDirection direction)
{
  if (direction == UITextLayoutDirectionUp)
    return range.startPosition;
  if (direction == UITextLayoutDirectionDown)
    return range.endPosition;

  if (range.empty)
    return range.startPosition;

  const bool wantsLeft = direction == UITextLayoutDirectionLeft;
  const STUTextFrameLine *const first = lineForPosition(document, range.startPosition);
  const STUTextFrameLine *const last = lineForPosition(document, range.endPosition);
  const stu_label::TextInputCaret *best = nullptr;
  UITextStorageDirection bestAffinity = UITextStorageDirectionForward;
  CGFloat bestX = wantsLeft ? CGFLOAT_MAX : -CGFLOAT_MAX;
  for (const STUTextFrameLine *line = first; line && line <= last; ++line) {
    const auto &carets = lineCarets(document, line).visual;
    for (size_t i = 0; i < carets.size(); ++i) {
      const auto &caret = carets[wantsLeft ? i : carets.size() - 1 - i];
      if (caret.index < range.startPosition.index || caret.index > range.endPosition.index)
        continue;
      // At an endpoint, use the affinity facing into the selected text.
      const auto affinity = caret.index == range.startPosition.index ? UITextStorageDirectionForward
          : caret.index == range.endPosition.index ? UITextStorageDirectionBackward : caret.affinity;
      if (!caret.hasBothAffinities && caret.affinity != affinity)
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
  return best ? textPosition(best->index, bestAffinity) : range.startPosition;
}

static STULabelTextInputPosition *lineTokenBoundary(const STUTextFrameLine *line, NSString *string, bool end)
{
  const NSUInteger start = line->rangeInTruncatedString.start;
  const NSUInteger index = end ? lineEndExcludingTerminator(line, string) : start;
  return textPosition(index, index == start ? UITextStorageDirectionForward : UITextStorageDirectionBackward);
}

struct TextInputTokenizerQuery {
  STULabelTextInputDocument *document = nil;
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
    STULabelTextInputPosition *const p = validTextPosition(position, document.string);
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

@implementation STULabelTextInteraction {
  __weak STULabel *_label;
  UITextInteraction *_interaction;
}

@synthesize stu_interaction = _interaction;

- (instancetype)initWithLabel:(STULabel *)label
{
  if ((self = [super init])) {
    _label = label;
    _interaction = [UITextInteraction textInteractionForMode:UITextInteractionModeNonEditable];
    _interaction.delegate = self;
    _interaction.textInput = label;
  }
  return self;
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
  // A link context menu can own a selection even when ordinary selection is disabled.
  // Otherwise leave layout lazy, respecting the renderer's frame-release preferences.
  if (label.isSelectable || _stu_document.selectedTextRange) {
    updateVisibleDocument(label, self);
  }
  if (!label.isSelectable && !_stu_document.selectedTextRange) {
    _stu_document = nil;
  }
}

- (BOOL)interactionShouldBegin:(UITextInteraction *__unused)interaction atPoint:(CGPoint)point
{
  STULabel *const label = _label;
  return label.enabled && label.isSelectable && ![label.links linkClosestToPoint:point maxDistance:label.linkTouchAreaExtensionRadius];
}

@end

@implementation STULabel (UITextInput)

@dynamic textInteraction;

- (BOOL)hasText
{
  return textInputDocument(self).string.length != 0;
}

- (void)insertText:(NSString *__unused)text
{}
- (void)deleteBackward
{}

- (nullable NSString *)textInRange:(UITextRange *)range
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputRange *const r = validTextRange(range, string);
  if (!r)
    return nil;
  return [string substringWithRange:stringRange(r)];
}

- (void)replaceRange:(UITextRange *__unused)range withText:(NSString *__unused)text
{}

- (nullable UITextRange *)selectedTextRange
{
  return selectedTextRange(self);
}

- (void)setSelectedTextRange:(nullable UITextRange *)range
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInteraction *const interaction = textInteraction(self);
  STULabelTextInputRange *newRange = range ? validTextRange(range, string) : nil;
  if (range && !newRange)
    return;
  newRange = selectableRange(newRange, document.textFrame);
  STULabelTextInputRange *const oldRange = document.selectedTextRange;
  if (oldRange != newRange && ![oldRange isEqual:newRange]) {
    [interaction.stu_inputDelegate selectionWillChange:self];
    interaction.stu_document = [document documentWithSelectedTextRange:newRange];
    [interaction.stu_inputDelegate selectionDidChange:self];
  }
  if (!self.isSelectable && !interaction.stu_document.selectedTextRange)
    interaction.stu_document = nil;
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

- (UITextPosition *)beginningOfDocument
{
  textInputDocument(self);
  return textPosition(0);
}
- (UITextPosition *)endOfDocument
{
  return textPosition(textInputDocument(self).string.length);
}

- (nullable UITextRange *)textRangeFromPosition:(UITextPosition *)fromPosition toPosition:(UITextPosition *)toPosition
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputPosition *const from = validTextPosition(fromPosition, string);
  STULabelTextInputPosition *const to = validTextPosition(toPosition, string);
  if (!from || !to)
    return nil;
  // UIKit supplies the endpoints in either order while moving selection handles.
  STULabelTextInputPosition *const start = from.index <= to.index ? from : to;
  STULabelTextInputPosition *const end = from.index <= to.index ? to : from;
  return [[STULabelTextInputRange alloc] initWithStart:start end:end];
}

- (nullable UITextPosition *)positionFromPosition:(UITextPosition *)position offset:(NSInteger)offset
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
  if (!p)
    return nil;
  if (offset == 0)
    return p;
  NSUInteger index;
  if (offset >= 0) {
    const NSUInteger unsignedOffset = (NSUInteger)offset;
    if (unsignedOffset > string.length - p.index)
      return nil;
    index = p.index + unsignedOffset;
  } else {
    // Avoid negating NSIntegerMin.
    const NSUInteger unsignedOffset = (NSUInteger)(-(offset + 1)) + 1;
    if (unsignedOffset > p.index)
      return nil;
    index = p.index - unsignedOffset;
  }
  // UITextInput offsets count UTF-16 code units, not composed character sequences.
  return textPosition(index);
}

- (nullable UITextPosition *)positionFromPosition:(UITextPosition *)position
                                      inDirection:(UITextLayoutDirection)direction
                                           offset:(NSInteger)offset
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
  if (!p || offset < 0)
    return nil;
  if (direction == UITextLayoutDirectionLeft || direction == UITextLayoutDirectionRight)
    return positionInHorizontalDirection(document, p, direction, (NSUInteger)offset);
  STULabelTextInputPosition *currentPosition = p;
  while (offset-- > 0) {
    const CGRect rect = caretRect(document, currentPosition);
    if (CGRectIsEmpty(rect))
      return nil;
    STULabelTextInputPosition *const nextPosition = positionOnAdjacentLine(document, currentPosition, rect, direction);
    if (areEqualTextPositions(nextPosition, currentPosition))
      return nil;
    currentPosition = nextPosition;
  }
  return currentPosition;
}

- (NSComparisonResult)comparePosition:(UITextPosition *)position toPosition:(UITextPosition *)other
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
  STULabelTextInputPosition *const otherP = validTextPosition(other, string);
  if (!p || !otherP)
    return NSOrderedSame;
  return p.index < otherP.index ? NSOrderedAscending : p.index > otherP.index ? NSOrderedDescending : NSOrderedSame;
}

- (NSInteger)offsetFromPosition:(UITextPosition *)from toPosition:(UITextPosition *)to
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputPosition *const start = validTextPosition(from, string);
  STULabelTextInputPosition *const end = validTextPosition(to, string);
  if (!start || !end)
    return 0;
  return (NSInteger)end.index - (NSInteger)start.index;
}

- (nullable id<UITextInputDelegate>)inputDelegate
{
  return textInteraction(self).stu_inputDelegate;
}
- (void)setInputDelegate:(nullable id<UITextInputDelegate>)inputDelegate
{
  textInteraction(self).stu_inputDelegate = inputDelegate;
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
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputRange *const r = validTextRange(range, string);
  if (!r)
    return nil;
  return positionFarthestInDirection(document, r, direction);
}

- (nullable UITextRange *)characterRangeByExtendingPosition:(UITextPosition *)position
                                                inDirection:(UITextLayoutDirection)direction
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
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
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
  return p ? baseWritingDirectionAtPosition(document, p.index, direction) : NSWritingDirectionNatural;
}

- (void)setBaseWritingDirection:(NSWritingDirection __unused)writingDirection forRange:(UITextRange *__unused)range
{}

- (CGRect)firstRectForRange:(UITextRange *)range
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputRange *const r = validTextRange(range, string);
  if (!r)
    return CGRectZero;
  if (r.empty)
    return caretRect(document, r.startPosition);
  CGRect bounds = CGRectNull;
  forEachSelectionRect(document, stringRange(r), true, [&](CGRect rect, NSWritingDirection, bool, bool) {
    bounds = CGRectUnion(bounds, rect);
  });
  return CGRectIsNull(bounds) ? CGRectZero : bounds;
}

- (CGRect)caretRectForPosition:(UITextPosition *)position
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  STULabelTextInputPosition *const p = validTextPosition(position, document.string);
  return p ? caretRect(document, p) : CGRectZero;
}

- (NSArray<UITextSelectionRect *> *)selectionRectsForRange:(UITextRange *)range
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputRange *const r = validTextRange(range, string);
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
  STULabelTextInputDocument *const document = textInputDocument(self);
  return positionClosestToPoint(document, point);
}

- (nullable UITextPosition *)closestPositionToPoint:(CGPoint)point withinRange:(UITextRange *)range
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputRange *const r = validTextRange(range, string);
  if (!r)
    return nil;
  if (r.empty)
    return r.startPosition;
  const STUTextFrameLine *const hitLine = lineClosestToY(document, point.y);
  STULabelTextInputPosition *const p = positionClosestToX(document, hitLine, point.x);
  const NSUInteger start = r.startPosition.index;
  const NSUInteger end = r.endPosition.index;
  if (start <= p.index && p.index <= end) {
    // A bidi boundary or soft wrap has two visual carets at one storage offset.
    const bool beforeStart = p.index == start && start > 0 && p.affinity == UITextStorageDirectionBackward;
    const bool afterEnd = p.index == end && end < string.length && p.affinity == UITextStorageDirectionForward;
    if (!beforeStart && !afterEnd)
      return p;
  }

  // Logical order is not visual order inside a bidirectional line. Restrict the
  // visual caret search instead of clamping an unrestricted hit's string index.
  const STUTextFrameLine *const first = lineForPosition(document, textPosition(start));
  const STUTextFrameLine *const last =
      lineForPosition(document, textPosition(end, UITextStorageDirectionBackward));
  if (!first || !last)
    return r.startPosition;
  const STUTextFrameLine *const line = std::clamp(hitLine, first, last);
  const CGFloat scale = __STUTextFrameGetData(document.textFrame)->textScaleFactor;
  const CGFloat x = (point.x - document.frameOrigin.x) / scale - line->originX;
  const stu_label::TextInputCaret *closest = nullptr;
  UITextStorageDirection affinity = UITextStorageDirectionForward;
  CGFloat distance = CGFLOAT_MAX;
  for (const auto &caret : lineCarets(document, line).visual) {
    if (caret.index < start || caret.index > end)
      continue;
    const auto candidateAffinity = caret.index == start ? UITextStorageDirectionForward
        : caret.index == end ? UITextStorageDirectionBackward : caret.affinityForMovement(caret.x >= x);
    if (!caret.hasBothAffinities && caret.affinity != candidateAffinity)
      continue;
    const CGFloat candidateDistance = ABS(caret.x - x);
    if (!closest || candidateDistance < distance ||
        (candidateDistance == distance && caret.x > closest->x)) {
      closest = &caret;
      affinity = candidateAffinity;
      distance = candidateDistance;
    }
  }
  if (closest)
    return textPosition(closest->index, affinity);
  // A permitted UTF-16 range can lie entirely inside a composed character.
  const CGRect startCaret = caretRect(document, r.startPosition);
  const CGRect endCaret = caretRect(document, r.endPosition);
  return ABS(CGRectGetMidX(startCaret) - point.x) <= ABS(CGRectGetMidX(endCaret) - point.x)
      ? r.startPosition : r.endPosition;
}

- (nullable UITextRange *)characterRangeAtPoint:(CGPoint)point
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  const STUTextFrameGraphemeClusterRange cluster = clusterAtX(document, lineClosestToY(document, point.y), point.x);
  const NSRange range = STUTextFrameRangeGetRangeInTruncatedString(cluster.range);
  if (range.length == 0)
    return nil;
  return textRange(range);
}

- (nullable NSDictionary<NSAttributedStringKey, id> *)textStylingAtPosition:(UITextPosition *)position
                                                                inDirection:(UITextStorageDirection)direction
{
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
  if (!p || string.length == 0)
    return nil;
  const NSUInteger index = characterIndexAtPosition(p.index, string.length, direction);
  return [document.textFrame attributesAtIndexInTruncatedString:index];
}

- (nullable UITextPosition *)positionWithinRange:(UITextRange *)range atCharacterOffset:(NSInteger)offset
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputRange *const r = validTextRange(range, string);
  if (!r || offset < 0)
    return nil;
  const NSUInteger unsignedOffset = (NSUInteger)offset;
  if (unsignedOffset > r.endPosition.index - r.startPosition.index)
    return nil;
  const NSUInteger index = r.startPosition.index + unsignedOffset;
  return textPosition(index);
}

- (NSInteger)characterOffsetOfPosition:(UITextPosition *)position withinRange:(UITextRange *)range
{
  NSString *const string = textInputDocument(self).string;
  STULabelTextInputPosition *const p = validTextPosition(position, string);
  STULabelTextInputRange *const r = validTextRange(range, string);
  if (!p || !r || p.index < r.startPosition.index || p.index > r.endPosition.index)
    return 0;
  return (NSInteger)p.index - (NSInteger)r.startPosition.index;
}

- (__kindof UIView *)textInputView
{
  return self;
}
- (UITextStorageDirection)selectionAffinity
{
  STULabelTextInputRange *const range = selectedTextRange(self);
  return range ? range.endPosition.affinity : UITextStorageDirectionForward;
}
- (void)setSelectionAffinity:(UITextStorageDirection)selectionAffinity
{
  STULabelTextInputRange *const range = selectedTextRange(self);
  if (!range || range.endPosition.affinity == selectionAffinity)
    return;
  STULabelTextInputPosition *const end = textPosition(range.endPosition.index, selectionAffinity);
  self.selectedTextRange = [[STULabelTextInputRange alloc] initWithStart:range.startPosition end:end];
}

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
  self.selectedTextRange = [self textRangeFromPosition:self.beginningOfDocument toPosition:self.endOfDocument];
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender
{
  if (action == @selector(copy:))
    return self.selectedTextRange && !self.selectedTextRange.empty;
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
  STULabelTextInputDocument *const document = textInputDocument(self);
  NSString *const string = document.string;
  STULabelTextInputRange *const r = validTextRange(range, string);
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
