// Copyright 2018 Stephan Tolksdorf

#include "stu/Vector.hpp"
#include "stu/UniquePtr.hpp"

#include "TestUtils.hpp"

#include "AllocatorUtils.hpp"
#include "TestValue.hpp"

#include <tuple>

#include <vector>

@import Foundation;

using namespace stu;

namespace {
  void countResourceRelease(int* count) noexcept { ++*count; }
  using ResourceOwner = UniquePtr<int, countResourceRelease>;
}

TEST_CASE_START(VectorTests)

TEST(Append)
{
  const auto test = [&](auto &vector) {
    for (int i = 1; i <= 16; ++i) {
      vector.append(i);
      CHECK_EQ(vector.count(), i);
      CHECK_EQ(vector.capacity(), i == 1 ? 2 : (int)roundUpToPowerOfTwo(unsigned(i)));
      for (int j = 0; j < i; ++j) {
        CHECK_EQ(vector[j], j + 1);
      }
    }
  };
  {
    Vector<int> vector;
    test(vector);
  }
  {
    ValidatingMalloc alloc;
    Vector<int, 0, Ref<ValidatingMalloc>> vector{Ref{alloc}};
    test(vector);
  }
  {
    Vector<int, 0, MoveOnlyAllocatorRefWithNonTrivialGet> vector{MoveOnlyAllocatorRefWithNonTrivialGet::create()};
    test(vector);
  }
}

template <typename Array>
using AppendToIntVector = decltype(declval<Vector<int>&>().append(declval<Array>()));

TEST(AppendArray)
{
  static_assert(canApply<AppendToIntVector, ArrayRef<const int>>);
  static_assert(!canApply<AppendToIntVector, ArrayRef<Byte>>);
  const auto test = [&](auto &vector) {
    vector.append(ArrayRef<int>());
    CHECK_EQ(vector.count(), 0);
    CHECK_EQ(vector.capacity(), 0);
    vector.append(arrayRef({1, 2, 3}));
    CHECK_EQ(vector.count(), 3);
    CHECK_EQ(vector.capacity(), 3);
#if STU_ASSERT_MAY_THROW
    {
      ArrayRef<const int> aliased = vector[{0, 1}];
      CHECK_FAILS_ASSERT(vector.append(aliased));
    }
#endif
    vector.append(arrayRef({4, 5}));
    CHECK_EQ(vector.count(), 5);
    CHECK_EQ(vector.capacity(), 6);
  };
  {
    Vector<int> vector;
    test(vector);
  }
  {
    ValidatingMalloc alloc;
    Vector<int, 0, Ref<ValidatingMalloc>> vector{Ref{alloc}};
    test(vector);
  }
  {
    Vector<int, 0, MoveOnlyAllocatorRefWithNonTrivialGet> vector{MoveOnlyAllocatorRefWithNonTrivialGet::create()};
    test(vector);
  }
}

struct ValueWithUninitializedConstructor
{
  int value;
  /* implicit */ ValueWithUninitializedConstructor(Uninitialized) : value{-123} {}
};

template <typename T>
using DecltypeAppendRepeatedUninitialized = decltype(declval<Vector<T>>().append(repeat(uninitialized, 1)));

TEST(AppendUninitialized)
{
  static_assert(canApply<DecltypeAppendRepeatedUninitialized, int>);
  static_assert(!canApply<DecltypeAppendRepeatedUninitialized, ValueWithUninitializedConstructor>);
  using Alloc = MoveOnlyAllocatorRef;
  {
    Vector<ValueWithUninitializedConstructor, 0, Alloc> vector(Alloc::create());
    // Check that the right method is called.
    vector.append(uninitialized);
    CHECK_EQ(vector[0].value, -123);
  };

  Vector<int, 0, Alloc> vector(Alloc::create());
  vector.append(uninitialized);
  CHECK_EQ(vector.count(), 1);
  CHECK_EQ(vector.capacity(), 2);
  vector.append(uninitialized);
  CHECK_EQ(vector.count(), 2);
  CHECK_EQ(vector.capacity(), 2);
  vector.append(repeat(uninitialized, 3));
  CHECK_EQ(vector.count(), 5);
  CHECK_EQ(vector.capacity(), 5);
  vector.append(repeat(uninitialized, 1));
  CHECK_EQ(vector.count(), 6);
  CHECK_EQ(vector.capacity(), 10);
  vector.append(repeat(uninitialized, 1));
  CHECK_EQ(vector.count(), 7);
  CHECK_EQ(vector.capacity(), 10);
}

TEST(Insert)
{
  using Alloc = MoveOnlyAllocatorRef;
  Vector<int, 0, Alloc> vector(Alloc::create());
#if STU_ASSERT_MAY_THROW
  CHECK_FAILS_ASSERT(vector.insert(-1, 0));
  CHECK_FAILS_ASSERT(vector.insert(1, 0));
#endif
  vector.insert(0, 1);
  CHECK_EQ(vector[0], 1);
  CHECK_EQ(vector.count(), 1);
  CHECK_EQ(vector.capacity(), 2);
  vector.insert(1, 3);
  CHECK_EQ(vector.count(), 2);
  CHECK_EQ(vector.capacity(), 2);
  CHECK_EQ(vector[1], 3);
  vector.insert(1, 2);
  CHECK_EQ(vector.count(), 3);
  CHECK_EQ(vector.capacity(), 4);
  CHECK_EQ(vector[1], 2);
  vector.insert(0, -1);
  CHECK_EQ(vector.count(), 4);
  CHECK_EQ(vector.capacity(), 4);
  CHECK_EQ(vector[0], -1);
  vector.insert(1, 0);
  CHECK_EQ(vector.count(), 5);
  CHECK_EQ(vector.capacity(), 8);
  for (int i = 0; i < vector.count(); ++i) {
    CHECK_EQ(vector[i], i - 1);
  }
#if STU_ASSERT_MAY_THROW
  CHECK_FAILS_ASSERT(vector.insert(-1, 0));
  CHECK_FAILS_ASSERT(vector.insert(vector.count() + 1, 0));
#endif
}

struct TestValueWithDestructor
{
  Int value;

  TestValueWithDestructor(Int value) : value{value} {}
  ~TestValueWithDestructor() { value = -123; }
};

template <> struct stu::IsBitwiseMovable<TestValueWithDestructor> : stu::True
{
};

TEST(RemoveLast)
{
  using Alloc = MoveOnlyAllocatorRef;
  int releases[4]{};
  Vector<ResourceOwner, 0, Alloc> vector(Alloc::create());
#if STU_ASSERT_MAY_THROW
  CHECK_FAILS_ASSERT(vector.removeLast());
  CHECK_FAILS_ASSERT(vector.removeLast(1));
  CHECK_FAILS_ASSERT(vector.removeLast(maxValue<Int>));
#endif
  vector.removeLast(0);
  vector.removeLast(-1);
  vector.removeLast(minValue<Int>);
  vector.append(ResourceOwner{&releases[0]});
  vector.removeLast();
  CHECK_EQ(vector.count(), 0);
  CHECK_EQ(releases[0], 1);
#if STU_USE_ADDRESS_SANITIZER
  CHECK(__asan_address_is_poisoned(vector.begin()));
#endif
  vector.append(ResourceOwner{&releases[1]});
  vector.append(ResourceOwner{&releases[2]});
  vector.append(ResourceOwner{&releases[3]});
  vector.removeLast(0);
  CHECK_EQ(vector.count(), 3);
  CHECK_EQ(vector[2].get(), &releases[3]);
  vector.removeLast(2);
  CHECK_EQ(vector.count(), 1);
  CHECK_EQ(vector[0].get(), &releases[1]);
  CHECK_EQ(releases[1], 0);
  CHECK_EQ(releases[2], 1);
  CHECK_EQ(releases[3], 1);
#if STU_USE_ADDRESS_SANITIZER
  CHECK(__asan_address_is_poisoned(&vector.begin()[1]));
  CHECK(__asan_address_is_poisoned(&vector.begin()[2]));
#endif
}

TEST(RemoveRange)
{
  using Alloc = MoveOnlyAllocatorRef;
  int releases[5]{};
  Vector<ResourceOwner, 0, Alloc> vector(Alloc::create());
  vector.removeRange({0, 0});
  vector.removeRange({0, $});
  vector.removeRange({$, $});
#if STU_ASSERT_MAY_THROW
  CHECK_FAILS_ASSERT(vector.removeRange({0, -1}));
  CHECK_FAILS_ASSERT(vector.removeRange({0, 1}));
  CHECK_FAILS_ASSERT(vector.removeRange({-1, $}));
  CHECK_FAILS_ASSERT(vector.removeRange({$ - 1, $}));
#endif
  vector.append(ResourceOwner{&releases[0]});
  vector.removeRange({0, $});
  CHECK_EQ(vector.count(), 0);
  CHECK_EQ(releases[0], 1);
#if STU_USE_ADDRESS_SANITIZER
  CHECK(__asan_address_is_poisoned(&vector.begin()[0]));
#endif
  vector.append(ResourceOwner{&releases[1]});
  vector.append(ResourceOwner{&releases[2]});
  vector.append(ResourceOwner{&releases[3]});
  vector.append(ResourceOwner{&releases[4]});
  vector.removeRange({1, 3});
  CHECK_EQ(vector.count(), 2);
  CHECK_EQ(vector[0].get(), &releases[1]);
  CHECK_EQ(vector[1].get(), &releases[4]);
  CHECK_EQ(releases[1], 0);
  CHECK_EQ(releases[2], 1);
  CHECK_EQ(releases[3], 1);
  CHECK_EQ(releases[4], 0);
#if STU_USE_ADDRESS_SANITIZER
  CHECK(__asan_address_is_poisoned(&vector.begin()[2]));
  CHECK(__asan_address_is_poisoned(&vector.begin()[3]));
#endif
}

TEST(RemoveWhereReleasesEachOwnedResourceOnce)
{
  // Keep resources alive so an erroneous repeated release is observable without a double free.
  int releaseCounts[4]{};
  {
    Vector<ResourceOwner> vector;
    for (int& count : releaseCounts) {
      vector.append(ResourceOwner{&count});
    }
    vector.removeWhere([&](const ResourceOwner& owner) {
      return owner.get() == &releaseCounts[0] || owner.get() == &releaseCounts[2];
    });
    CHECK_EQ(vector.count(), 2);
    CHECK_EQ(vector[0].get(), &releaseCounts[1]);
    CHECK_EQ(vector[1].get(), &releaseCounts[3]);
#if STU_USE_ADDRESS_SANITIZER
    CHECK(__asan_address_is_poisoned(vector.begin() + 2));
    CHECK(__asan_address_is_poisoned(vector.begin() + 3));
#endif
    CHECK_EQ(releaseCounts[0], 1);
    CHECK_EQ(releaseCounts[1], 0);
    CHECK_EQ(releaseCounts[2], 1);
    CHECK_EQ(releaseCounts[3], 0);
    vector.removeWhere([](const ResourceOwner&) { return false; });
    CHECK_EQ(vector.count(), 2);
    vector.removeWhere([](const ResourceOwner&) { return true; });
    CHECK_EQ(vector.count(), 0);
  }
  for (int count : releaseCounts) {
    CHECK_EQ(count, 1);
  }
}

TEST(SetCapacity)
{
  Vector<int> vector;
#if STU_ASSERT_MAY_THROW
  CHECK_FAILS_ASSERT(vector.setCapacity(-1));
  CHECK_FAILS_ASSERT(vector.trimFreeCapacity(-1));
#endif

  vector.append(1);
  vector.append(2);
  vector.append(3);
  CHECK_EQ(vector.capacity(), 4);
  CHECK_EQ(vector.freeCapacity(), 1);
#if STU_ASSERT_MAY_THROW
  CHECK_FAILS_ASSERT(vector.setCapacity(2));
#endif
  vector.trimFreeCapacity();
  CHECK_EQ(vector.capacity(), 3);
  vector.setCapacity(5);
  for (int i = 0; i < 3; ++i) {
    CHECK_EQ(vector[i], i + 1);
  }
  CHECK_EQ(vector.count(), 3);
  CHECK_EQ(vector.capacity(), 5);
  const auto p = vector.begin();
  vector.setCapacity(5);
  CHECK_EQ(vector.capacity(), 5);
  CHECK_EQ(vector.begin(), p);
  vector.ensureFreeCapacity(2);
  CHECK_EQ(vector.capacity(), 5);
  CHECK_EQ(vector.begin(), p);
  vector.ensureFreeCapacity(3);
  CHECK_EQ(vector.capacity(), 10);
  for (int i = 0; i < 3; ++i) {
    CHECK_EQ(vector[i], i + 1);
  }
  const auto p2 = vector.begin();
  vector.trimFreeCapacity(7);
  CHECK_EQ(vector.capacity(), 10);
  CHECK_EQ(vector.begin(), p2);
  vector.trimFreeCapacity(5);
}

TEST(EmbeddedAndExternalStorage)
{
  const auto test = [&](auto &vector) {
    CHECK_EQ(vector.capacity(), 3);
    const auto *const p = vector.begin();
#if STU_USE_ADDRESS_SANITIZER
    CHECK(__asan_address_is_poisoned(&p[0]));
    CHECK(__asan_address_is_poisoned(&p[1]));
    CHECK(__asan_address_is_poisoned(&p[2]));
#endif

    vector.trimFreeCapacity(); // Should have no effect here.
    CHECK_EQ(vector.capacity(), 3);
    vector.setCapacity(1); // Should have no effect here.
    CHECK_EQ(vector.capacity(), 3);

    vector.append(1);
    vector.append(2);
    vector.append(3);
    CHECK_EQ(vector.capacity(), 3);
    CHECK_EQ(vector.begin(), p);
    for (int i = 0; i < 3; ++i) {
      CHECK_EQ(vector[i].value, i + 1);
    }
    vector.append(4);
    CHECK_EQ(vector.capacity(), 6);
#if STU_USE_ADDRESS_SANITIZER
    CHECK(__asan_address_is_poisoned(&p[0]));
    CHECK(__asan_address_is_poisoned(&p[1]));
    CHECK(__asan_address_is_poisoned(&p[2]));
#endif
    for (int i = 0; i < 4; ++i) {
      CHECK_EQ(vector[i].value, i + 1);
    }

    // Check that the capacity is rounded up to an even number.
    vector.setCapacity(5);
    CHECK_EQ(vector.capacity(), 6);
    vector.trimFreeCapacity(1);
    CHECK_EQ(vector.capacity(), 6);
    vector.removeLast();
    CHECK_EQ(vector.count(), 3);
    vector.trimFreeCapacity(1);
    CHECK_EQ(vector.capacity(), 4);
    for (int i = 0; i < 3; ++i) {
      CHECK_EQ(vector[i].value, i + 1);
    }

    vector.removeAll();
    vector.trimFreeCapacity();
    CHECK_EQ(vector.begin(), nullptr);
    CHECK_EQ(vector.capacity(), 0);
  };

  {
    using Alloc = MoveOnlyAllocatorRef;
    Vector<TestValueWithDestructor, 3, Alloc> vector{Alloc::create()};
    test(vector);
  }
  {
    VectorStorage<TestValueWithDestructor, 3> storage;
    Vector<TestValueWithDestructor, -1> vector{Ref{storage}};
    test(vector);
  }
  {
    using Alloc = MoveOnlyAllocatorRef;
    VectorStorage<TestValueWithDestructor, 3> storage;
    Vector<TestValueWithDestructor, -1, Alloc> vector{Ref{storage}, Alloc::create()};
    test(vector);
  }
}

TEST(MoveConstructor)
{
  static_assert(!isConstructible<Vector<Int, 3>, Vector<Int>&&>);
  static_assert(!isConstructible<Vector<Int, 3>, UninitializedArray<Int, Malloc>>);
  static_assert(!isAssignable<Vector<Int, 3>&, Vector<Int>&&>);

  using Alloc = MoveOnlyAllocatorRef;
  {
    Vector<Int, 0, Alloc> vector{Alloc::create()};
    vector.append(1);
    vector.append(2);
    vector.append(3);
    const auto p = vector.begin();
    Vector<Int, 0, Alloc> vector2{std::move(vector)};
    CHECK_EQ(vector.begin(), nullptr);
    CHECK_EQ(vector.count(), 0);
    CHECK_EQ(vector.capacity(), 0);
    CHECK_EQ(vector2.begin(), p);
    CHECK_EQ(vector2.count(), 3);
    CHECK_EQ(vector2.capacity(), 4);
  }
  {
    Vector<Int, 3, Alloc> vector{Alloc::create()};
    const auto p = vector.begin();
    vector.append(1);
    vector.append(2);
    vector.append(3);
    Vector<Int, 5, Alloc> vector2{std::move(vector)};
    CHECK_EQ(vector.begin(), p);
    CHECK_EQ(vector.count(), 0);
    CHECK_EQ(vector.capacity(), 3);
    CHECK_EQ(vector2.count(), 3);
    CHECK_EQ(vector2.capacity(), 5);
    for (int i = 0; i < 3; ++i) {
      CHECK_EQ(vector2[i], i + 1);
    }
    vector2.append(4);
    vector2.append(5);
    vector2.append(6);
    const auto p2 = vector2.begin();
    const auto capacity = vector2.capacity();
    Vector<Int, 5, Alloc> vector3{std::move(vector2)};
    CHECK_EQ(vector2.begin(), nullptr);
    CHECK_EQ(vector2.capacity(), 0);
    CHECK_EQ(vector3.begin(), p2);
    CHECK_EQ(vector3.capacity(), capacity);
    for (int i = 0; i < 6; ++i) {
      CHECK_EQ(vector3[i], i + 1);
    }
    Vector<Int, 5, Alloc> vector4{std::move(vector2)};
  }
  {
    VectorStorage<Int, 3> externalStorage;
    Vector<Int, -1, Alloc> vector{Ref{externalStorage}, Alloc::create()};
    vector.append(-1);
    vector.append(-2);
    const auto p = vector.begin();
    Vector<Int, 1, Alloc> vector2{std::move(vector)};
    CHECK_EQ(vector2.begin(), p);
    CHECK_EQ(vector2.count(), 2);
    CHECK_EQ(vector2.capacity(), 3);
    CHECK_EQ(vector2[0], -1);
    CHECK_EQ(vector2[1], -2);
  }
}

TEST(MoveToArray)
{
  auto test = []<int size, typename Alloc>(Int n, Vector<Int, size, Alloc>&& vector) {
#if STU_USE_ADDRESS_SANITIZER
    const auto *const p = vector.begin();
#endif
    for (Int i = 0; i < n; ++i) {
      vector.append(i + 1);
    }
    Array<Int, Alloc> array = std::move(vector);
    CHECK_EQ(array.count(), n);
    CHECK_EQ(vector.capacity(), 0);
    for (Int i = 0; i < n; ++i) {
      CHECK_EQ(array[i], i + 1);
    }
#if STU_USE_ADDRESS_SANITIZER
    for (Int i = 0; i < size; ++i) {
      CHECK(__asan_address_is_poisoned(&p[i]));
    }
#endif
    Array<Int, Alloc> array2 = std::move(vector);
    CHECK(array2.isEmpty());
  };

  using AllocRef = MoveOnlyAllocatorRef;
  for (Int n = 0; n < 7; ++n) {
    test(n, Vector<Int>{});
    test(n, Vector<Int, 3>{});
    test(n, Vector<Int, 0, AllocRef>{AllocRef::create()});
    test(n, Vector<Int, 3, AllocRef>{AllocRef::create()});
  }
}

TEST_CASE_END
