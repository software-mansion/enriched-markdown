#pragma once

#import "ENRMInputDecorationDrawer.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

@class ENRMInputBlockquoteDrawer;
@class ENRMInputCodeBlockDrawer;
@class ENRMInputListMarkerDrawer;

/// Thin orchestrator that iterates registered decoration drawers during the draw pass.
@interface ENRMInputLayoutManager : NSLayoutManager <NSLayoutManagerDelegate>

@property (nonatomic, strong, readonly) ENRMInputListMarkerDrawer *listMarkerDrawer;
@property (nonatomic, strong, readonly) ENRMInputBlockquoteDrawer *blockquoteDrawer;
@property (nonatomic, strong, readonly) ENRMInputCodeBlockDrawer *codeBlockDrawer;
@property (nonatomic, copy) NSArray<id<ENRMInputDecorationDrawer>> *decorationDrawers;

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset;
- (UIEdgeInsets)codeBlockInsetsForLineAtCharacterIndex:(NSUInteger)index;
- (BOOL)isEmptyLastLineAtCharacterIndex:(NSUInteger)index;

@end

NS_ASSUME_NONNULL_END
