// Copyright 2018 Stephan Tolksdorf

#include "stu/NSFoundationSupport.hpp"

#include "Equal.hpp"
#include "NSArrayRef.hpp"

#include "TestUtils.hpp"

@import STULabel;
@import STULabel.Unsafe;
@import STULabel.DynamicTypeFontScaling;
@import STULabel.ImageUtils;
@import STULabel.MainScreenProperties;
@import STULabel.Mutex;
@import STULabel.ObjCRuntimeWrappers;
@import STULabel.SwiftExtensions;

using namespace stu;

TEST_CASE_START(NSFoundationSupportTests)

TEST(TypeTraits)
{
  static_assert(isBridgableToId<CFStringRef>);
  static_assert(!isBridgableToId<NSString *>);
  static_assert(isConvertible<NSString *, id>);
  static_assert(isBlock<void (^)()>);
  static_assert(isConvertible<void (^)(), id>);
}

TEST(RefCountTraits)
{
  static_assert(isRefCountable<RemovePointer<CFArrayRef>>);
  static_assert(isRefCountable<NSArray>);
  const CFArrayRef obj = CFArrayCreateMutable(nullptr, 1, nullptr);
  XCTAssertEqual(CFGetRetainCount(obj), 1);
  incrementRefCount(obj);
  XCTAssertEqual(CFGetRetainCount(obj), 2);
  decrementRefCount(obj);
  XCTAssertEqual(CFGetRetainCount(obj), 1);
  incrementRefCount((__bridge NSArray *)obj);
  XCTAssertEqual(CFGetRetainCount(obj), 2);
  decrementRefCount((__bridge NSArray *)obj);
  XCTAssertEqual(CFGetRetainCount(obj), 1);
  decrementRefCount(obj);
}

TEST(ConvertingRefCountedPointers)
{
  using MutableArray = RemovePointer<CFMutableArrayRef>;
  using Array = RemovePointer<CFArrayRef>;
  RC<MutableArray> source{CFArrayCreateMutable(nullptr, 0, nullptr), ShouldIncrementRefCount{false}};
  const auto pointer = source.get();
  RC<Array> copy{source};
  CHECK_EQ(CFGetRetainCount(pointer), 2);
  RC<Array> moved{std::move(source)};
  CHECK(!source && moved.get() == pointer);
  CHECK_EQ(CFGetRetainCount(pointer), 2);
  RC<MutableArray> replacement{pointer};
  copy = std::move(replacement);
  CHECK(!replacement && copy.get() == pointer);
  CHECK_EQ(CFGetRetainCount(pointer), 2);
}

TEST(RangeConversion)
{
  using stu::UInt;
  XCTAssertEqual(Range<UInt>(NSRange{.location = 1, .length = 2}), Range<UInt>(1, 3));
  {
    const auto range = NSRange(Range<UInt>(1, 3));
    XCTAssertEqual(range.location, 1);
    XCTAssertEqual(range.length, 2);
  }
  XCTAssertEqual(Range<UInt>(CFRange{.location = 1, .length = 2}), Range<UInt>(1, 3));
  {
    const auto range = CFRange(Range<Int>(1, 3));
    XCTAssertEqual(range.location, 1);
    XCTAssertEqual(range.length, 2);
  }
}

TEST(NSArraySubspan)
{
  NSArray<NSString*>* array = @[@"first", @"second", @"third"];
  const stu_label::NSArrayRef<NSString*> ref{array};
  const stu_label::NSArraySpan<NSString*> slice{ref.begin() + 1, 2};
  CHECK(ref.nsArray().unretained == array);
  CHECK(slice.nsArray().unretained == array);
  CHECK_EQ(slice.count(), 2);
  CHECK(slice[0].unretained == array[1]);
}

TEST_CASE_END
