#pragma once

#import "ENRMInputDecorationDrawer.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

@class ENRMInputAdmonitionDrawer;
@class ENRMInputBlockquoteDrawer;
@class ENRMInputCodeBlockDrawer;
@class ENRMInputListMarkerDrawer;
@class ENRMInputTableDrawer;

/// Thin orchestrator that iterates registered decoration drawers during the draw pass.
@interface ENRMInputLayoutManager : NSLayoutManager <NSLayoutManagerDelegate>

@property (nonatomic, strong, readonly) ENRMInputListMarkerDrawer *listMarkerDrawer;
@property (nonatomic, strong, readonly) ENRMInputBlockquoteDrawer *blockquoteDrawer;
@property (nonatomic, strong, readonly) ENRMInputAdmonitionDrawer *admonitionDrawer;
@property (nonatomic, strong, readonly) ENRMInputCodeBlockDrawer *codeBlockDrawer;
@property (nonatomic, strong, readonly) ENRMInputTableDrawer *tableDrawer;
@property (nonatomic, copy) NSArray<id<ENRMInputDecorationDrawer>> *decorationDrawers;

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset;
- (UIEdgeInsets)blockInsetsForLineAtCharacterIndex:(NSUInteger)index;
- (BOOL)isEmptyLastLineAtCharacterIndex:(NSUInteger)index;

@end

NS_ASSUME_NONNULL_END
