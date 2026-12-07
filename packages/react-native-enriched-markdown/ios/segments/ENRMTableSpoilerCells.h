#pragma once

#import "ENRMSpoilerOverlayView.h"
#import "ENRMUIKit.h"

@class StyleConfig;

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

NSArray<NSNumber *> *ENRMTableOffsets(NSArray<NSNumber *> *sizes);

#ifdef __cplusplus
}
#endif

typedef CGRect (^ENRMTableCellTextRect)(NSUInteger row, NSUInteger column, CGRect *cellRect);

@interface ENRMTableSpoilerCells : NSObject

- (instancetype)initWithHost:(RCTUIView *)host;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, strong, nullable) StyleConfig *config;
@property (nonatomic, assign) ENRMSpoilerOverlay spoilerOverlay;

- (void)syncWithTexts:(NSArray<NSArray<NSAttributedString *> *> *)texts
          backgrounds:(NSArray<RCTUIColor *> *)backgrounds;

- (void)layoutWithTextRect:(ENRMTableCellTextRect)textRect;

- (void)setOpacityOfRows:(CGFloat (^)(NSUInteger row))opacityOfRow;

- (BOOL)revealAtPoint:(CGPoint)point;

- (BOOL)hasSpoilerAtPoint:(CGPoint)point;

/// Pauses the cells' spoiler overlays (ENRMSpoilerOverlayView.paused), also those added later, while
/// nobody sees them; they keep covering their text. iOS only: on macOS nothing pauses.
@property (nonatomic, assign) BOOL paused;

@end

NS_ASSUME_NONNULL_END
