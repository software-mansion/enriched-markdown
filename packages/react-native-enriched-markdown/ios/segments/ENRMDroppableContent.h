#pragma once
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

/// A view in a block segment that draws its own bitmap (drawRect:). EnrichedMarkdown drops the bitmap
/// while the block is far off screen and draws it again when it comes near.
@protocol ENRMDroppableContent <NSObject>
@optional
/// The bitmap was dropped (YES) or is drawn again (NO): what else the view animates can stop with it.
/// Called again with the same value (a capture's redraw, the drop after a commit): keep it idempotent.
- (void)setContentDropped:(BOOL)dropped;
@end

NS_ASSUME_NONNULL_END
