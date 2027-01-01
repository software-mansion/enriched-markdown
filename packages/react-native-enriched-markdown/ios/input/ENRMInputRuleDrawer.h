#pragma once

#import "ENRMInputDecorationDrawer.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

/// Draws each horizontal rule as a line across its line, between the line's margins.
@interface ENRMInputRuleDrawer : NSObject <ENRMInputDecorationDrawer>

@property (nonatomic, strong, nullable) ENRMInputFormatterStyle *style;

@end

NS_ASSUME_NONNULL_END
