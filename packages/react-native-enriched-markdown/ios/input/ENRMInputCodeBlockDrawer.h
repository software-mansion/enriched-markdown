#pragma once

#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

@interface ENRMInputCodeBlockDrawer : NSObject

@property (nonatomic, strong, nullable) ENRMInputFormatterStyle *style;
@property (nonatomic, assign) BOOL trailingCode;
@property (nonatomic, assign) BOOL trailingCodeStartsRun;
@property (nonatomic, readonly) CGFloat trailingLineTopInset;
@property (nonatomic, readonly) CGFloat trailingLineBottomInset;

- (void)drawBackgroundForGlyphRange:(NSRange)glyphRange
                      layoutManager:(NSLayoutManager *)layoutManager
                            atPoint:(CGPoint)origin;

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset layoutManager:(NSLayoutManager *)layoutManager;

#if !TARGET_OS_OSX
- (void)showTrailingCodeInTextView:(UITextView *)textView layoutManager:(NSLayoutManager *)layoutManager;
- (void)hideTrailingCode;
#endif

@end

NS_ASSUME_NONNULL_END
