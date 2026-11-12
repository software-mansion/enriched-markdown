#pragma once

#include <TargetConditionals.h>
#if TARGET_OS_OSX

#import "ENRMSpoilerOverlayView.h"
#import "ENRMUIKit.h"

@class StyleConfig;

NS_ASSUME_NONNULL_BEGIN

@interface ENRMMacOSTableRowData : NSObject
@property (nonatomic, strong) NSArray<NSAttributedString *> *cellTexts;
/// Per cell, how far above its text rect the text is drawn to center it in its lines.
@property (nonatomic, strong) NSArray<NSNumber *> *cellTextShifts;
@property (nonatomic, strong) NSColor *backgroundColor;
@end

/// Flipped NSView that draws the entire table (backgrounds, borders, text) in a
/// single drawRect: pass. Avoids all NSView subview hierarchy and CALayer
/// compositing issues on macOS where child views of layer-backed RCTUIViews
/// frequently fail to composite correctly.
@interface ENRMTableGridView : NSView

@property (nonatomic, copy, nullable) NSMenu *_Nullable (^menuProvider)(void);

@property (nonatomic, strong, nullable) StyleConfig *spoilerConfig;
@property (nonatomic, assign) ENRMSpoilerOverlay spoilerOverlay;

- (void)updateWithRows:(NSArray<ENRMMacOSTableRowData *> *)rows
             columnWidths:(NSArray<NSNumber *> *)columnWidths
               rowHeights:(NSArray<NSNumber *> *)rowHeights
              borderColor:(NSColor *)borderColor
              borderWidth:(CGFloat)borderWidth
    horizontalCellPadding:(CGFloat)horizontalCellPadding
      verticalCellPadding:(CGFloat)verticalCellPadding
             cornerRadius:(CGFloat)cornerRadius;

@end

NS_ASSUME_NONNULL_END

#endif // TARGET_OS_OSX
