#pragma once

#import "ENRMInputBlockType.h"
#import "ENRMUIKit.h"
#import "ParagraphStyleUtils.h"
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ENRMInputLinkVariantStyle : NSObject

@property (nonatomic, copy) NSString *pattern;
@property (nonatomic, strong) RCTUIColor *color;
@property (nonatomic, assign) BOOL underline;
@property (nonatomic, strong, nullable) RCTUIColor *backgroundColor;
@property (nonatomic, strong, nullable) NSRegularExpression *regex;

@end

@interface ENRMInputFormatterStyle : NSObject <NSCopying>

/// Base text properties
@property (nonatomic, strong) UIFont *baseFont;
@property (nonatomic, strong) RCTUIColor *baseTextColor;
@property (nonatomic, assign) CGFloat baseLineHeight;

/// Bold — color override (nil = inherit baseTextColor)
@property (nonatomic, strong, nullable) RCTUIColor *boldColor;

/// Italic — color override (nil = inherit baseTextColor)
@property (nonatomic, strong, nullable) RCTUIColor *italicColor;

/// Link
@property (nonatomic, strong, nullable) RCTUIColor *linkColor;
@property (nonatomic, assign) BOOL linkUnderline;
@property (nonatomic, strong, nullable) RCTUIColor *linkBackgroundColor;
@property (nonatomic, copy) NSArray<ENRMInputLinkVariantStyle *> *linkVariants;

/// Spoiler
@property (nonatomic, strong, nullable) RCTUIColor *spoilerColor;
@property (nonatomic, strong, nullable) RCTUIColor *spoilerBackgroundColor;

/// Vertical spacing (points) added above each list item via the paragraph
/// style's paragraphSpacingBefore, so bullets read as separate rows. Configured
/// from the `markdownStyle.list.itemSpacing` prop; defaults to 0 (items pack tightly).
@property (nonatomic, assign) CGFloat listItemSpacing;

/// Quote: the bar at the line start, the gap before the text, and the text
/// color (nil = inherit baseTextColor). Configured from `markdownStyle.blockquote`.
@property (nonatomic, strong, nullable) RCTUIColor *blockquoteBorderColor;
@property (nonatomic, assign) CGFloat blockquoteBorderWidth;
@property (nonatomic, assign) CGFloat blockquoteGapWidth;
@property (nonatomic, strong, nullable) RCTUIColor *blockquoteColor;

@property (nonatomic, strong, nullable) RCTUIColor *codeBlockColor;
@property (nonatomic, strong, nullable) RCTUIColor *codeBlockBackgroundColor;
@property (nonatomic, strong, nullable) RCTUIColor *codeBlockBorderColor;
@property (nonatomic, assign) CGFloat codeBlockBorderWidth;
@property (nonatomic, assign) CGFloat codeBlockBorderRadius;
@property (nonatomic, assign) CGFloat codeBlockPadding;
@property (nonatomic, copy, nullable) NSString *codeBlockFontFamily;
@property (nonatomic, assign) CGFloat codeBlockFontSize;
- (nullable RCTUIColor *)codeBlockSyntaxColorForToken:(NSInteger)tokenType;
- (void)setCodeBlockSyntaxColor:(nullable RCTUIColor *)color forToken:(NSInteger)tokenType;
@property (nonatomic, readonly) UIFont *codeBlockFont;
@property (nonatomic, readonly) CGFloat codeBlockInset;

@property (nonatomic, strong, nullable) RCTUIColor *taskListCheckedColor;
@property (nonatomic, strong, nullable) RCTUIColor *taskListBorderColor;
@property (nonatomic, strong, nullable) RCTUIColor *taskListCheckmarkColor;
@property (nonatomic, assign) CGFloat taskListCheckboxSize;
@property (nonatomic, assign) CGFloat taskListCheckboxBorderRadius;
@property (nonatomic, strong, nullable) RCTUIColor *taskListCheckedTextColor;
@property (nonatomic, assign) BOOL taskListCheckedStrikethrough;
@property (nonatomic, readonly) CGFloat effectiveTaskListCheckboxSize;
- (CGFloat)listIndentForType:(ENRMInputBlockType)type depth:(NSInteger)depth;

@property (nonatomic, strong, nullable) RCTUIColor *tableBorderColor;
@property (nonatomic, assign) CGFloat tableBorderWidth;
@property (nonatomic, strong, nullable) RCTUIColor *tableHeaderBackgroundColor;
@property (nonatomic, strong, nullable) RCTUIColor *tableHeaderTextColor;
@property (nonatomic, assign) CGFloat tableCellPaddingHorizontal;
@property (nonatomic, assign) CGFloat tableCellPaddingVertical;

@property (nonatomic, assign) CGFloat inlineImageSize;

@property (nonatomic, assign) ENRMWritingDirectionMode writingDirectionMode;
@property (nonatomic, assign) NSWritingDirection layoutDirection;
@property (nonatomic, readonly) BOOL emptyLineIsRightToLeft;

/// Per-level heading config, indexed by level 1-6. A nil/0 entry means the level
/// uses a built-in default derived from the base font. Configured from the
/// `markdownStyle.h1..h6` props.
- (void)setHeadingFontSize:(CGFloat)fontSize forLevel:(NSInteger)level;
- (void)setHeadingFontWeight:(nullable NSString *)fontWeight forLevel:(NSInteger)level;
- (void)setHeadingColor:(nullable RCTUIColor *)color forLevel:(NSInteger)level;

/// Resolved foreground color for a heading level, or nil to inherit baseTextColor.
- (nullable RCTUIColor *)headingColorForLevel:(NSInteger)level;

/// Font for a heading level, built over the base font at the configured per-level
/// size and weight (from markdownStyle h1..h6). Does not carry inline traits —
/// those are merged on top in the formatter's font pass.
- (UIFont *)headingFontForLevel:(NSInteger)level;

/// Line height for a heading level: headingFontSize + (baseLineHeight - baseFontSize).
- (CGFloat)derivedLineHeightForHeadingLevel:(NSInteger)level;

- (UIFont *)fontForTraits:(UIFontDescriptorSymbolicTraits)traits;
- (void)invalidateFontCache;

@end

NS_ASSUME_NONNULL_END
