// Copyright 2017–2018 Stephan Tolksdorf

#import "STUPlaceholderObjects.h"

// Forward-declare the factory to avoid importing its C++ implementation header.

STU_EXTERN_C_BEGIN

STUShapedString *__nullable STUShapedStringCreate(STUShapedString *__nullable subclassInstance,
                                                  NSAttributedString *__nonnull,
                                                  STUWritingDirection,
                                                  const STUCancellationFlag *) NS_RETURNS_RETAINED;

STU_EXTERN_C_END

STU_DISABLE_CLANG_WARNING("-Wobjc-designated-initializers")

@implementation STUUninitializedShapedString

- (STUShapedString *)initWithAttributedString:(NSAttributedString *)attributedString
{
  return (id)STUShapedStringCreate(nil, attributedString, stu_defaultBaseWritingDirection(), nil);
}

- (STUShapedString *)initWithAttributedString:(NSAttributedString *)attributedString
                  defaultBaseWritingDirection:(STUWritingDirection)baseWritingDirection
{
  return (id)STUShapedStringCreate(nil, attributedString, baseWritingDirection, nil);
}

- (nullable STUShapedString *)initWithAttributedString:(NSAttributedString *)attributedString
                           defaultBaseWritingDirection:(STUWritingDirection)baseWritingDirection
                                      cancellationFlag:(nullable const STUCancellationFlag *)cancellationFlag
{
  return (id)STUShapedStringCreate(nil, attributedString, baseWritingDirection, cancellationFlag);
}

@end

STU_REENABLE_CLANG_WARNING
