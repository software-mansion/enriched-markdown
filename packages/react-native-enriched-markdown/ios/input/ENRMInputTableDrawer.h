#pragma once

#import "ENRMInputFormatterStyle.h"
#import "ENRMInputTableLayout.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

@interface ENRMInputTableDrawer : NSObject

@property (nonatomic, strong, nullable) ENRMInputFormatterStyle *style;
@property (nonatomic, strong, nullable) ENRMInputTableRowLayout *trailingRow;
@property (nonatomic, readonly) CGFloat trailingLineTopInset;
@property (nonatomic, readonly) CGFloat trailingLineBottomInset;

- (void)drawHeaderBackgroundForGlyphRange:(NSRange)glyphRange
                            layoutManager:(NSLayoutManager *)layoutManager
                                  atPoint:(CGPoint)origin;

- (void)drawGridForGlyphRange:(NSRange)glyphRange
                layoutManager:(NSLayoutManager *)layoutManager
                      atPoint:(CGPoint)origin;

- (CGFloat)centerOfCellBreakAtIndex:(NSUInteger)index
                              ofRow:(ENRMInputTableRowLayout *)row
                      layoutManager:(NSLayoutManager *)layoutManager;

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset layoutManager:(NSLayoutManager *)layoutManager;

#if !TARGET_OS_OSX
- (void)showTrailingRowInTextView:(UITextView *)textView layoutManager:(NSLayoutManager *)layoutManager;
- (void)hideTrailingRow;
#endif

@end

NS_ASSUME_NONNULL_END
