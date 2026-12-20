// Copyright 2017–2018 Stephan Tolksdorf

#import "Hash.hpp"
#import "TextFlags.hpp"
#import "Unretained.hpp"

#import <objc/message.h>

#include "DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h"

namespace stu_label {

struct RGBA {
  CGFloat red, green, blue, alpha;

  explicit STU_INLINE
  RGBA(Uninitialized) {}

  static Optional<RGBA> of(UIColor* __nullable color) {
    Optional<RGBA> result{inPlace, uninitialized};
    RGBA& rgba = *result;
    if (![color getRed:&rgba.red green:&rgba.green blue:&rgba.blue alpha:&rgba.alpha]) {
      result = none;
    }
    return result;
  }
};

enum class ColorFlags : uint8_t {
  isNotGray  = 1 << 0,
  isExtended = 1 << 1,
  isClear    = 1 << 2,
  isOpaque   = 1 << 3,
  isBlack    = 1 << 4
};
constexpr int ColorFlagsBitSize = 5;

ColorFlags colorFlags(const RGBA& color);
  
ColorFlags colorFlags(UIColor* __nullable color);

ColorFlags colorFlags(CGColor* __nullable color);

} // namespace stu_label

template <> struct stu::IsOptionsEnum<stu_label::ColorFlags> : True {};

namespace stu_label {

UIColor* _Nullable colorByBlendingForegroundColor(UIColor * _Nonnull foregroundColor, UIColor * _Nonnull backgroundColor, CGFloat alpha);

/// color.CGColor without the mandatory autorelease of the color object in ARC code (triggered by
/// the NS_RETURNS_INNER_POINTER annotation of the CGColor getter).
STU_INLINE CGColor* cgColor(UIColor* __unsafe_unretained color) {
  using Getter = CGColor* (*)(id, SEL);
  return reinterpret_cast<Getter>(objc_msgSend)(color, @selector(CGColor));
}

// For our purposes it's quite convenient to use nullable color types.

class ColorRef;

class ColorBase {
protected:
  ColorBase() = default;

#if TARGET_OS_MACCATALYST
  // A Catalyst UIColor can be a tagged pointer, e.g. the default NSShadow color.
  // No address bits are available to store the two flags.
  struct Storage {
    UIColor* __unsafe_unretained __nullable color;
    ColorFlags flags;

    explicit operator bool() const { return color != nil; }
    bool operator==(const Storage&) const = default;
  };
  Storage storage_{};

  STU_INLINE
  ColorBase(UIColor* color, ColorFlags flags)
  : storage_{color, flags & (ColorFlags::isNotGray | ColorFlags::isExtended)} {}

public:
  STU_INLINE ColorFlags colorFlags() const { return storage_.flags; }
  STU_INLINE UIColor* __nullable uiColor() const { return storage_.color; }
#else
  UInt storage_{};

  STU_INLINE
  ColorBase(UIColor* color, ColorFlags flags)
  : storage_{reinterpret_cast<UInt>(color) | (static_cast<UInt>(flags) & 3)}
  {
    static_assert(static_cast<Int>(ColorFlags::isNotGray) == 1);
    static_assert(static_cast<Int>(ColorFlags::isExtended) == 2);
    STU_DEBUG_ASSERT((reinterpret_cast<UInt>(color) & 3) == 0);
  }

public:
  STU_INLINE
  ColorFlags colorFlags() const {
    return static_cast<ColorFlags>(storage_ & 3);
  }

  STU_INLINE
  UIColor* __nullable uiColor() const {
    return (__bridge UIColor*)reinterpret_cast<void*>(storage_ & ~UInt(3));
  }
#endif

  STU_INLINE_T
  explicit operator bool() const { return bool(storage_); }

  STU_INLINE
  const TextFlags textFlags() const {
    static_assert(static_cast<Int>(TextFlags::mayNotBeGrayscale) == (1 << 8));
    static_assert(static_cast<Int>(TextFlags::usesExtendedColor) == (1 << 9));
    return static_cast<TextFlags>(static_cast<UInt>(colorFlags()) << 8);
  }

  STU_INLINE
  const TextFlags resolvedTextFlags() const {
    const ColorFlags flags = uiColor() ? stu_label::colorFlags(uiColor()) : ColorFlags::isClear;
    return static_cast<TextFlags>(
        static_cast<UInt>(flags & (ColorFlags::isNotGray | ColorFlags::isExtended)) << 8);
  }

  STU_INLINE bool isNotGray() const { return bool(colorFlags() & ColorFlags::isNotGray); }
  STU_INLINE bool isExtended() const { return bool(colorFlags() & ColorFlags::isExtended); }

  STU_INLINE
  CGColor* __nullable cgColor() const {
    UIColor* const color = uiColor();
    return color ? stu_label::cgColor(color) : nil;
  }

  STU_INLINE
  bool operator==(const ColorBase& other) const {
    return storage_ == other.storage_
        || [uiColor() isEqual:other.uiColor()];
  }

  STU_INLINE
  bool operator!=(const ColorBase& other) const { return !(*this == other); }
};

/// A non-owning and nullable reference to a color.
class ColorRef : public ColorBase {
  using ColorBase::storage_;

  friend class Color;
  friend OptionalValueStorage<ColorRef>;

public:
  STU_CONSTEXPR
  ColorRef() = default;

  /* implicit */ STU_CONSTEXPR
  ColorRef(std::nullptr_t)
  : ColorBase{} {}

  STU_INLINE
  ColorRef(UIColor* color, ColorFlags flags)
  : ColorBase{color, flags}
  {}
};

/// A nullable color.
class Color : public ColorBase {
  using ColorBase::storage_;

  friend OptionalValueStorage<Color>;
public:
  STU_CONSTEXPR
  Color() = default;

  /* implicit */ STU_CONSTEXPR
  Color(std::nullptr_t)
  : ColorBase{} {}

  /* implicit */ STU_INLINE
  Color(ColorRef color)
  : ColorBase{color}
  {
    if (storage_) {
      incrementRefCount(uiColor());
    }
  }

  explicit STU_INLINE
  Color(UIColor* __unsafe_unretained color) {
    if (color) {
      *this = Color{color, stu_label::colorFlags(color)};
    }
  }

  STU_INLINE
  Color(UIColor* __unsafe_unretained color, ColorFlags flags)
  : ColorBase{color, flags}
  {
    if (color) {
      incrementRefCount(color);
    }
  }

  STU_INLINE
  Color(const Color& other)
  : ColorBase{other}
  {
    if (storage_) {
      incrementRefCount(uiColor());
    }
  }
  
  STU_INLINE
  Color& operator=(const Color& other) {
    if (other.storage_) {
      incrementRefCount(other.uiColor());
    }
    if (storage_) {
      decrementRefCount(uiColor());
    }
    storage_ = other.storage_;
    return *this;
  }

  STU_INLINE
  Color(Color&& other)
  : ColorBase{other}
  {
    other.storage_ = {};
  }

  STU_INLINE
  Color& operator=(Color&& other) {
    if (this != &other) {
      if (storage_) {
        decrementRefCount(uiColor());
      }
      storage_ = std::exchange(other.storage_, {});
    }
    return *this;
  }

  STU_INLINE
  ~Color() {
    if (storage_) {
      decrementRefCount(uiColor());
    }
  }

  /* implicit */ STU_INLINE
  operator ColorRef() const {
    ColorRef r;
    r.storage_ = storage_;
    return r;
  }
};

} // namespace stu_label

#include "UndefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h"
