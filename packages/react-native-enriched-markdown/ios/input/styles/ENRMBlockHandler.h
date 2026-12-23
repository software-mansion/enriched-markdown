#pragma once
#import "ENRMUIKit.h"

#import "ENRMBlockRange.h"
#import "ENRMInputFormatter.h"

NS_ASSUME_NONNULL_BEGIN

/// A block handler owns how its ENRMInputBlockType styles its paragraph. Mirrors
/// ENRMStyleHandler for the inline pipeline. Markdown import and export (block
/// recognition and the line markers) are not handler-driven: they live in the
/// shared input core (cpp/input). These signatures are designed to cover
/// headings AND list items.
@protocol ENRMBlockHandler <NSObject>

@property (nonatomic, readonly) ENRMInputBlockType blockType;

/// Contribute paragraph-level attributes for a block of this type. Called once
/// per block range during formatting. A heading raises the font size; a list
/// item sets head/tail indents and a marker. May be a no-op.
///
/// @param paragraphStyle Mutable paragraph style to adjust (indents, spacing).
/// @param attributes     Mutable character attributes to add (e.g. font) over
///                       the block range; NSParagraphStyleAttributeName is
///                       applied by the formatter from `paragraphStyle`.
/// @param blockRange     The block being styled (carries type, range, level).
/// @param style          Resolved formatter style (base font, colors).
- (void)applyAttributesToParagraphStyle:(NSMutableParagraphStyle *)paragraphStyle
                             attributes:(NSMutableDictionary<NSAttributedStringKey, id> *)attributes
                             blockRange:(ENRMBlockRange *)blockRange
                                  style:(ENRMInputFormatterStyle *)style;

@optional

/// Whether Return continues the block onto the next line (a list item) rather
/// than ending it (a heading). Defaults to NO when unimplemented.
@property (nonatomic, readonly) BOOL continuesOnNewline;

/// Runs after the block's attributes are applied over `range`.
- (void)applyToTextStorage:(NSTextStorage *)textStorage range:(NSRange)range style:(ENRMInputFormatterStyle *)style;

@end

static inline void ENRMRecolorBaseText(NSTextStorage *textStorage, NSRange range, RCTUIColor *_Nullable color,
                                       RCTUIColor *_Nullable baseColor)
{
  if (color == nil) {
    return;
  }
  [textStorage
      enumerateAttributesInRange:range
                         options:0
                      usingBlock:^(NSDictionary<NSAttributedStringKey, id> *attributes, NSRange run, BOOL *stop) {
                        RCTUIColor *current = attributes[NSForegroundColorAttributeName];
                        BOOL isBaseColor = current == nil || [current isEqual:baseColor];
                        if (isBaseColor && attributes[ENRMInlineColorAttributeName] == nil) {
                          [textStorage addAttribute:NSForegroundColorAttributeName value:color range:run];
                        }
                      }];
}

NS_ASSUME_NONNULL_END
