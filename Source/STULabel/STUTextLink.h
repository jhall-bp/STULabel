// Copyright 2017–2018 Stephan Tolksdorf

#import "STUTextRectArray.h"

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

/// An immutable object containing a text link's attribute value, string location and
/// associated text rects.
///
/// This library detects links by finding the maximal contiguous `NSAttributedString` subranges
/// with the same non-null values for the `NSLinkAttributeName` (`.link`) key, with equality
/// determined by `isEqual`.
STU_EXPORT
@interface STUTextLink : STUTextRectArray

@property (readonly) id linkAttribute;

@property (readonly) NSRange rangeInTruncatedString;

@property (readonly) NSRange rangeInOriginalString;

- (instancetype)initWithLinkAttributeValue:(id)linkAttributeValue
                     rangeInOriginalString:(NSRange)rangeInOriginalString
                    rangeInTruncatedString:(NSRange)rangeInTruncatedString
                             textRectArray:(nullable STUTextRectArray *)rectArray
    NS_SWIFT_NAME(init(linkAttributeValue:rangeInOriginalString:rangeInTruncatedString:_:)) NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithTextRectArray:(nullable STUTextRectArray *)textRectArray NS_UNAVAILABLE;
@end

/// An immutable array of `STUTextLink` objects.
///
/// A text frame, label or label layer orders links by their start in the truncated string.
/// Each link has a nonempty range in both the original and the truncated string.
/// The ranges in the truncated string don't overlap.
///
/// Subclasses of this abstract class must implement `count`, `objectAtIndexedSubscript:`,
/// `linkClosestToPoint:maxDistance:` and
/// `linkMatchingAttributeValue:rangeInOriginalString:rangeInTruncatedString:`.
STU_EXPORT
@interface STUTextLinkArray : NSObject <NSCopying, NSFastEnumeration>

@property (readonly) size_t count;

- (STUTextLink *)objectAtIndexedSubscript:(size_t)index;

- (nullable STUTextLink *)linkClosestToPoint:(CGPoint)point
                                 maxDistance:(CGFloat)maxDistance NS_SWIFT_NAME(link(closestTo:maxDistance:));

/// Returns the first link with the specified attribute value whose `rangeInOriginalString`
/// overlaps with the specified `rangeInOriginalString` and whose `rangeInTruncatedString`
/// overlaps with the specified `rangeInTruncatedString`. If no link is found whose
/// `rangeInTruncatedString` overlaps with the specified `rangeInTruncatedString`, the first
/// link that satisfies the other two criteria is returned, or `nil`, if there is no such link.
- (nullable STUTextLink *)linkMatchingAttributeValue:(nullable id)attributeValue
                               rangeInOriginalString:(NSRange)rangeInOriginalString
                              rangeInTruncatedString:(NSRange)rangeInTruncatedString;

/// Returns the first link matching the attribute value and string ranges of the specified link.
///
/// Equivalent to
///
/// ```swift
///   link(matchingAttributeValue: link.linkAttribute,
///        rangeInOriginalString: link.rangeInOriginalString,
///        rangeInTruncatedString: link.rangeInTruncatedString)
/// ```
- (nullable STUTextLink *)linkMatchingLink:(nullable STUTextLink *)link;

@property (class, readonly) STUTextLinkArray *emptyArray;

@end

STU_ASSUME_NONNULL_AND_STRONG_END
