// Copyright 2026 Stephan Tolksdorf

#import "STULabel+UITextInput.h"

#import <UIKit/UITextInteraction.h>

UITextRange *__nonnull STULabelTextInputRangeForLink(STUTextLink *__nonnull link);

/// Owns a label's UIKit text interaction and the mutable state required by its UITextInput
/// conformance. UITextInteraction's public factory always returns UIKit's concrete class, so
/// this object is its delegate and controller rather than an unsupported subclass.
@interface STULabelTextInteraction : NSObject <UITextInteractionDelegate>

@property (nonatomic, readonly) UITextInteraction *stu_interaction;
@property (nonatomic, readonly, nullable) STUTextLinkArray *stu_displayedLinks;

- (instancetype)initWithLabel:(STULabel *)label;
- (void)stu_invalidate;
- (void)stu_textDidDisplay;

@end

@interface STULabel (UITextInput_Internal)

- (nullable STUTextLink *)stu_interactiveLinkAtPoint:(CGPoint)point;
- (nullable STULabelTextInteraction *)stu_textInteractionCreatingIfNeeded:(bool)create;

@end
