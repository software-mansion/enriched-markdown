#pragma once

#include <TargetConditionals.h>
#if !TARGET_OS_OSX

#import "ENRMSpoilerOverlayView.h"
#import <UIKit/UIKit.h>

@class StyleConfig;

NS_ASSUME_NONNULL_BEGIN

typedef void (^ENRMTableIOSLinkBlock)(NSString *url);

typedef NS_ENUM(NSInteger, ENRMTableIOSItemKind) {
  ENRMTableIOSItemKindLink,
  ENRMTableIOSItemKindImage,
};

/// An interactive item found under a point of the grid.
@interface ENRMTableIOSItemHit : NSObject
@property (nonatomic, assign) ENRMTableIOSItemKind kind;
@property (nonatomic, copy) NSString *url;
/// The link's visible label, or an image's alt text.
@property (nonatomic, copy, nullable) NSString *title;
/// The item's frame in grid coordinates.
@property (nonatomic, assign) CGRect frame;
@end

@interface ENRMTableIOSRowData : NSObject
@property (nonatomic, strong) NSArray<NSAttributedString *> *cellTexts;
/// Per cell, how far above its text rect the text is drawn to center it in its lines.
@property (nonatomic, strong) NSArray<NSNumber *> *cellTextShifts;
@property (nonatomic, strong) UIColor *backgroundColor;
@end

/// Draws the entire table grid in a single drawRect: pass, avoiding
/// per-cell UITextView allocation and the TextKit layout storms that
/// cause multi-second main-thread hangs on large tables.
@interface ENRMTableIOSGridView : UIView

@property (nonatomic, copy, nullable) ENRMTableIOSLinkBlock onLinkTap;
@property (nonatomic, copy, nullable) ENRMTableIOSLinkBlock onLinkLongTap;
@property (nonatomic, copy, nullable) void (^onImageTap)(NSString *url, NSString *altText);
/// Asked when a touch lands on a link: a link with a menu is left to the context-menu
/// interaction, so the long-press recognizer must not take that touch.
@property (nonatomic, copy, nullable) BOOL (^hasLinkContextMenu)(NSString *url);
- (nullable ENRMTableIOSItemHit *)linkAtPoint:(CGPoint)point;
/// The link or image under a point of the grid, if any.
- (nullable ENRMTableIOSItemHit *)itemAtPoint:(CGPoint)point;
/// Whether a tap at a point of the grid would reveal a spoiler.
- (BOOL)hasHiddenSpoilerAtPoint:(CGPoint)point;

@property (nonatomic, strong, nullable) StyleConfig *spoilerConfig;
@property (nonatomic, assign) ENRMSpoilerOverlay spoilerOverlay;

- (void)updateWithRows:(NSArray<ENRMTableIOSRowData *> *)rows
             columnWidths:(NSArray<NSNumber *> *)columnWidths
               rowHeights:(NSArray<NSNumber *> *)rowHeights
              borderColor:(UIColor *)borderColor
              borderWidth:(CGFloat)borderWidth
    horizontalCellPadding:(CGFloat)horizontalCellPadding
      verticalCellPadding:(CGFloat)verticalCellPadding
             cornerRadius:(CGFloat)cornerRadius;

- (void)fadeInRowsFrom:(NSUInteger)startRow duration:(NSTimeInterval)duration;
/// Shows rows that are still fading in at once.
- (void)finishRowFade;
/// The column widths to draw while they move to the laid-out ones; nil draws those. Text keeps its
/// laid-out width, cut at its cell.
- (void)setShownColumnWidths:(nullable NSArray<NSNumber *> *)widths;

@end

NS_ASSUME_NONNULL_END

#endif // !TARGET_OS_OSX
