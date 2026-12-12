// Copyright 2026 Stephan Tolksdorf

#import "STULabel+UITextInput.h"

#import <UIKit/UITextInteraction.h>

NS_ASSUME_NONNULL_BEGIN

/// Geometry currently on screen. A layout query can already refer to the next frame.
@interface STULabelDisplayedText : NSObject

@property (nonatomic, strong, readonly) STUTextFrame *textFrame;
@property (nonatomic, readonly) CGPoint frameOrigin;
@property (nonatomic, readonly) CGFloat displayScale;

- (instancetype)initWithLabel:(STULabel *)label textFrame:(STUTextFrame *)textFrame;
- (STUTextLinkArray *)linksForLayer:(STULabelLayer *)layer;
- (void)moveToOrigin:(CGPoint)origin;

@end

/// Shares displayed text between selection and link menus. Only selection needs UIKit's
/// gesture recognizers, so the non-editable interaction is created on first access.
@interface STULabelTextInteraction : NSObject <UITextInteractionDelegate>

@property (nonatomic, readonly) UITextInteraction *stu_interaction;
@property (nonatomic, readonly, nullable) STULabelDisplayedText *stu_document;

- (instancetype)initWithLabel:(STULabel *)label;
- (void)stu_invalidate;
- (void)stu_textDidDisplay;
- (void)stu_selectLink:(STUTextLink *)link
            inDocument:(STULabelDisplayedText *)document
               forMenu:(UIContextMenuConfiguration *)configuration;
- (void)stu_endMenu:(UIContextMenuConfiguration *)configuration;

@end

@interface STULabel (UITextInput_Internal)

@property (nonatomic, readonly, nullable) STULabelDisplayedText *stu_displayedLinkDocument;
- (nullable STUTextLink *)stu_interactiveLinkAtPoint:(CGPoint)point;
- (nullable STULabelTextInteraction *)stu_textInteractionCreatingIfNeeded:(bool)create;

@end

NS_ASSUME_NONNULL_END
