#pragma once

#import "ENRMInputStyledRange.h"
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

static const unichar kENRMImagePlaceholder = 0xFFFC;

@interface ENRMFormattingRange : NSObject <NSCopying>

@property (nonatomic, assign) ENRMInputStyleType type;
@property (nonatomic, assign) NSRange range;
@property (nonatomic, strong, nullable) NSString *url;
@property (nonatomic, strong, nullable) NSString *alt;

+ (instancetype)rangeWithType:(ENRMInputStyleType)type range:(NSRange)range;
+ (instancetype)rangeWithType:(ENRMInputStyleType)type range:(NSRange)range url:(nullable NSString *)url;
+ (instancetype)imageRangeAtLocation:(NSUInteger)location url:(NSString *)url alt:(NSString *)alt;

- (instancetype)rangeMovedTo:(NSRange)range;
- (BOOL)isImageOnPlaceholderInText:(NSString *)text;

@end

NS_ASSUME_NONNULL_END
