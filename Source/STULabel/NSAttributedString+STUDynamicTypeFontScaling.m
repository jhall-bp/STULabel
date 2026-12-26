// Copyright 2017–2018 Stephan Tolksdorf

#import "NSAttributedString+STUDynamicTypeFontScaling.h"

#import "UIFont+STUDynamicTypeFontScaling.h"
#import "Internal/DynamicTypeFontScaling.h"

typedef UIFont *(^FontAdjuster)(UIFont *);

typedef struct {
  UIFont *original;
  UIFont *adjusted;
} FontAdjustment;

static inline void setFont(NSAttributedString *source, NSMutableAttributedString *__strong *result,
                           CFRange range, UIFont *font)
{
  if (!*result) *result = [source mutableCopy];
  CFAttributedStringSetAttribute((__bridge CFMutableAttributedStringRef)*result, range,
                                 (__bridge CFStringRef)NSFontAttributeName, (__bridge CFTypeRef)font);
}

// A nil destination requests a copy, which is only needed after the first change.
static NSMutableAttributedString *adjustFontsInRange(NSAttributedString *source,
                                                     NSRange range,
                                                     NSMutableAttributedString *result,
                                                     NS_NOESCAPE FontAdjuster adjustFont) NS_RETURNS_RETAINED
{
  CFIndex start = (CFIndex)range.location;
  const CFIndex end = (CFIndex)NSMaxRange(range);
  if (start >= end) return result;
  const CFStringRef key = (__bridge CFStringRef)NSFontAttributeName;
  const CFAttributedStringRef string = (__bridge CFAttributedStringRef)source;
  CFRange run;
  UIFont *__unsafe_unretained font = (__bridge UIFont *)CFAttributedStringGetAttribute(string, start, key, &run);
  if (run.location + run.length >= end) {
    UIFont *const adjusted = font ? adjustFont(font) : nil;
    if (adjusted != font) setFont(source, &result, CFRangeMake(start, end - start), adjusted);
    return result;
  }

  // A few fonts commonly alternate across links and emphasis runs. Keep both
  // sides alive during in-place edits and match by identity.
  enum { capacity = 8 };
  FontAdjustment cache[capacity] = {};
  unsigned next = 0;
  for (;;) {
    const CFIndex stop = MIN(end, run.location + run.length);
    if (font) {
      unsigned i = 0;
      while (i < capacity && cache[i].original != font) ++i;
      if (i == capacity) {
        i = next;
        next = (next + 1) % capacity;
        cache[i].original = font;
        cache[i].adjusted = adjustFont(font);
      }
      if (font != cache[i].adjusted) {
        setFont(source, &result, CFRangeMake(start, stop - start), cache[i].adjusted);
      }
    }
    if (stop == end) return result;
    start = stop;
    font = (__bridge UIFont *)CFAttributedStringGetAttribute(string, start, key, &run);
  }
}

static NSAttributedString *copyWithAdjustedFonts(NSAttributedString *source, NS_NOESCAPE FontAdjuster adjustFont)
    NS_RETURNS_RETAINED
{
  NSMutableAttributedString *result = adjustFontsInRange(source, NSMakeRange(0, source.length), nil, adjustFont);
  return [(result ?: source) copy];
}

@implementation NSAttributedString (STUDynamicTypeScaling)

- (NSAttributedString *)stu_copyWithFontsAdjustedForContentSizeCategory:(UIContentSizeCategory)category
{
  return copyWithAdjustedFonts(self, ^UIFont *(UIFont *font) {
    return [font stu_fontAdjustedForContentSizeCategory:category];
  });
}
@end

@implementation NSAttributedString (STUDynamicTypeScalingInternal)

- (NSAttributedString *)stu_copyWithFontsAdjustedForTraitCollection:(UITraitCollection *)traits
{
  return copyWithAdjustedFonts(self, ^UIFont *(UIFont *font) {
    return [font stu_fontAdjustedForTraitCollection:traits];
  });
}
@end

@implementation NSMutableAttributedString (STUDynamicTypeScaling)

- (void)stu_adjustFontsInRange:(NSRange)range forContentSizeCategory:(UIContentSizeCategory)category
{
  adjustFontsInRange(self, range, self, ^UIFont *(UIFont *font) {
    return [font stu_fontAdjustedForContentSizeCategory:category];
  });
}
@end
