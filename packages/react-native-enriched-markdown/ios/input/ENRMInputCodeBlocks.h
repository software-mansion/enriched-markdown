#pragma once

#import "ENRMBlockRange.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// The code lines of `blockRanges` grouped into blocks: adjacent lines share one.
NSArray<NSArray<ENRMBlockRange *> *> *ENRMInputCodeBlocks(NSArray<ENRMBlockRange *> *blockRanges);

/// A code block has one language: the first one its lines carry, as the serializer writes it.
NSString *ENRMInputCodeBlockLanguage(NSArray<ENRMBlockRange *> *lines);

/// Colors the syntax tokens of the code blocks that touch `scope`. A block is highlighted as a whole, since an edit
/// on one line can recolor the others, but only the colors that differ are written.
void ENRMApplyCodeTokenColors(NSTextStorage *textStorage, NSArray<ENRMBlockRange *> *blockRanges,
                              ENRMInputFormatterStyle *style, NSRange scope);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
