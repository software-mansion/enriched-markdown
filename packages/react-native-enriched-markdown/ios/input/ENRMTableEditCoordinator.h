#pragma once

#import "ENRMTableCells.h"
#import <Foundation/Foundation.h>

@class ENRMBlockRange;
@class ENRMBlockStore;

NS_ASSUME_NONNULL_BEGIN

@protocol ENRMTableEditHost <NSObject>

- (NSString *)plainText;
- (void)replaceTableTextInRange:(NSRange)range withText:(NSString *)text;

@end

@interface ENRMTablePosition : NSObject

@property (nonatomic, copy, readonly) NSArray<NSValue *> *rows;
@property (nonatomic, readonly) NSUInteger rowIndex;
@property (nonatomic, readonly) ENRMTableCell cell;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, copy, readonly) NSString *alignments;

- (NSRange)rowAtIndex:(NSUInteger)index;

@end

typedef struct {
  BOOL handled;
  BOOL changed;
  BOOL textChanged;
  NSUInteger caret;
} ENRMTableStep;

@interface ENRMTableReplacement : NSObject

@property (nonatomic, readonly) BOOL staysInRow;
@property (nonatomic, copy, readonly) NSString *insertedText;
@property (nonatomic, copy, readonly) NSString *textAfter;
@property (nonatomic, readonly) NSUInteger insertionStart;

@end

@interface ENRMTableEditCoordinator : NSObject

- (instancetype)initWithBlockStore:(ENRMBlockStore *)blockStore host:(id<ENRMTableEditHost>)host;

- (nullable ENRMTablePosition *)tableAtPosition:(NSUInteger)position;
- (BOOL)cell:(ENRMTableCell *)cell atPosition:(NSUInteger)position;
- (BOOL)isRowAtPosition:(NSUInteger)position;
- (BOOL)touchesOnlyRowsInRange:(NSRange)range;
- (BOOL)staysOutOfTableAtCaret:(NSUInteger)caret direction:(NSInteger)direction;
- (NSRange)rangeForDeletingRange:(NSRange)range fromCaret:(NSUInteger)caret;
- (NSUInteger)rowCount;
- (NSUInteger)tableCount;

- (ENRMTableStep)moveFromPosition:(NSUInteger)position
                        direction:(NSInteger)direction
                   endsOnEmptyRow:(BOOL)endsOnEmptyRow;
- (ENRMTableStep)leaveCellBackwardAtPosition:(NSUInteger)position;

- (nullable ENRMTableReplacement *)replacementForRange:(NSRange)range
                                                  text:(NSString *)text
                                           blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges;
- (ENRMTableStep)performReplacement:(ENRMTableReplacement *)replacement;

- (ENRMTableStep)insertTableWithRows:(NSInteger)rows columns:(NSInteger)columns atPosition:(NSUInteger)position;
- (ENRMTableStep)insertRowAtPosition:(NSUInteger)position;
- (ENRMTableStep)insertColumnAtPosition:(NSUInteger)position;
- (ENRMTableStep)removeRowAtPosition:(NSUInteger)position;
- (ENRMTableStep)removeColumnAtPosition:(NSUInteger)position;
- (ENRMTableStep)setColumnAlignment:(NSString *)alignment atPosition:(NSUInteger)position;

@end

NS_ASSUME_NONNULL_END
