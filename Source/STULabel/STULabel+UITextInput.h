// Copyright 2026 Stephan Tolksdorf

#import "STULabel.h"

#import <UIKit/UITextInput.h>

STU_ASSUME_NONNULL_AND_STRONG_BEGIN

/// Enables native, non-editable text selection for @c STULabel.
///
/// The text exposed through @c UITextInput is the label's currently displayed, possibly
/// truncated string. Editing operations are not supported.
STU_EXPORT
@interface STULabel (UITextInput) <UITextInput>

/// The affinity of the selection's end position. At a soft wrap it determines
/// which line contains the caret. With no selection, the affinity is forward.
@property (nonatomic) UITextStorageDirection selectionAffinity;

/// The lazily created non-editable text interaction used by the label.
@property (nonatomic, readonly) UITextInteraction *textInteraction API_UNAVAILABLE(tvos);

@end

STU_ASSUME_NONNULL_AND_STRONG_END
