#pragma once

#import "ENRMInputDecorationDrawer.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

@class ENRMInputBlockquoteDrawer;
@class ENRMInputCodeBlockDrawer;
@class ENRMInputListMarkerDrawer;
@class ENRMInputRuleDrawer;

/// Thin orchestrator that iterates registered decoration drawers during the draw pass.
@interface ENRMInputLayoutManager : NSLayoutManager <NSLayoutManagerDelegate>

@property (nonatomic, strong, readonly) ENRMInputListMarkerDrawer *listMarkerDrawer;
@property (nonatomic, strong, readonly) ENRMInputBlockquoteDrawer *blockquoteDrawer;
@property (nonatomic, strong, readonly) ENRMInputCodeBlockDrawer *codeBlockDrawer;
@property (nonatomic, strong, readonly) ENRMInputRuleDrawer *ruleDrawer;
@property (nonatomic, copy) NSArray<id<ENRMInputDecorationDrawer>> *decorationDrawers;
@property (nonatomic, strong, nullable) ENRMInputFormatterStyle *style;

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset;
/// Space a line gets above and below its text: code block padding and rule margins.
- (UIEdgeInsets)lineInsetsForLineAtCharacterIndex:(NSUInteger)index;
- (BOOL)isEmptyLastLineAtCharacterIndex:(NSUInteger)index;

@end

NS_ASSUME_NONNULL_END
