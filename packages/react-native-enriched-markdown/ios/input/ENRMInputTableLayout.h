#pragma once

#import "ENRMBlockRange.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

extern NSAttributedStringKey const ENRMTableRowLayoutAttributeName;

BOOL ENRMIsTableCellBreakAtIndex(NSAttributedString *text, NSInteger index);

CGFloat ENRMTableBorderWidth(ENRMInputFormatterStyle *style);

@interface ENRMInputTableRowLayout : NSObject

@property (nonatomic, copy, readonly) NSArray<NSNumber *> *columnEdges;
@property (nonatomic, readonly) CGFloat borderWidth;
@property (nonatomic, readonly) CGFloat topInset;
@property (nonatomic, readonly) CGFloat bottomInset;
@property (nonatomic, readonly) BOOL isHeader;
@property (nonatomic, readonly) BOOL isLastRow;
@property (nonatomic, readonly) BOOL wraps;
@property (nonatomic, readonly) CGFloat wrappedCellGap;
@property (nonatomic, readonly) BOOL rightToLeft;
@property (nonatomic, copy, readonly) NSArray<NSNumber *> *cellWidths;

- (instancetype)initWithColumnEdges:(NSArray<NSNumber *> *)columnEdges
                         cellWidths:(NSArray<NSNumber *> *)cellWidths
                              style:(ENRMInputFormatterStyle *)style
                           isHeader:(BOOL)isHeader
                          isLastRow:(BOOL)isLastRow
                              wraps:(BOOL)wraps
                        rightToLeft:(BOOL)rightToLeft;

@end

@interface ENRMInputTableLayout : NSObject

+ (void)applyToTextStorage:(NSTextStorage *)textStorage
               blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges
                     style:(ENRMInputFormatterStyle *)style
                     scope:(NSRange)scope
            availableWidth:(CGFloat)availableWidth;

+ (ENRMInputTableRowLayout *)layoutForEmptyLastRowBelow:(nullable ENRMInputTableRowLayout *)rowAbove
                                                  style:(ENRMInputFormatterStyle *)style;

+ (NSParagraphStyle *)paragraphStyleForEmptyRow:(ENRMInputTableRowLayout *)row style:(ENRMInputFormatterStyle *)style;

+ (CGFloat)verticalInsetsForRows:(NSUInteger)rows tables:(NSUInteger)tables style:(ENRMInputFormatterStyle *)style;

@end

NS_ASSUME_NONNULL_END
