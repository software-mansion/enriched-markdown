#pragma once

#import "ENRMImageAttachment.h"

NS_ASSUME_NONNULL_BEGIN

@interface ENRMInputImageAttachment : ENRMImageAttachment

+ (instancetype)attachmentForURL:(NSString *)url size:(CGFloat)size tintColor:(RCTUIColor *)tintColor;

- (BOOL)showsURL:(NSString *)url size:(CGFloat)size tintColor:(RCTUIColor *)tintColor;

@end

NS_ASSUME_NONNULL_END
