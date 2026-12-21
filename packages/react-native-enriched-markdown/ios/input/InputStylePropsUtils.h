#pragma once

#import "ENRMInputFormatter.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMSyntaxColorProps.h"
#import "ENRMUIKit.h"
#import "FontUtils.h"
#import "ParagraphStyleUtils.h"
#import <React/RCTConversions.h>

#if !TARGET_OS_OSX
static inline UITextAutocapitalizationType ENRMAutocapitalizationTypeFromString(NSString *value)
{
  if ([value isEqualToString:@"none"])
    return UITextAutocapitalizationTypeNone;
  if ([value isEqualToString:@"words"])
    return UITextAutocapitalizationTypeWords;
  if ([value isEqualToString:@"characters"])
    return UITextAutocapitalizationTypeAllCharacters;
  return UITextAutocapitalizationTypeSentences;
}
#endif

static inline NSMutableParagraphStyle *
ENRMInputParagraphStyleWithLineHeight(ENRMInputFormatterStyle *style, NSParagraphStyle *_Nullable existingParagraph)
{
  NSMutableParagraphStyle *paragraph =
      existingParagraph ? [existingParagraph mutableCopy] : [[NSMutableParagraphStyle alloc] init];
  ENRMApplyLineHeightToParagraphStyle(paragraph, style.baseLineHeight);
  return paragraph;
}

/// Headings h1..h6 share an identical struct shape (fontSize / fontWeight /
/// color) but are distinct codegen types, hence the template.
template <typename HeadingProps>
static BOOL applyHeadingLevelProps(ENRMInputFormatterStyle *style, NSInteger level, const HeadingProps &newHeading,
                                   const HeadingProps &oldHeading)
{
  BOOL changed = NO;

  if (newHeading.fontSize != oldHeading.fontSize) {
    [style setHeadingFontSize:newHeading.fontSize forLevel:level];
    changed = YES;
  }

  if (newHeading.fontWeight != oldHeading.fontWeight) {
    NSString *weight =
        newHeading.fontWeight.empty() ? nil : [NSString stringWithUTF8String:newHeading.fontWeight.c_str()];
    [style setHeadingFontWeight:weight forLevel:level];
    changed = YES;
  }

  if (newHeading.color != oldHeading.color) {
    RCTUIColor *color = isColorMeaningful(newHeading.color) ? RCTUIColorFromSharedColor(newHeading.color) : nil;
    [style setHeadingColor:color forLevel:level];
    changed = YES;
  }

  return changed;
}

template <typename AdmonitionProps>
static BOOL ENRMInputApplyAdmonitionProps(ENRMInputFormatterStyle *style, NSInteger kind,
                                          const AdmonitionProps &newAdmonition, const AdmonitionProps &oldAdmonition,
                                          const std::string &newTitle)
{
  BOOL changed = NO;

  if (newAdmonition.color != oldAdmonition.color) {
    RCTUIColor *color = isColorMeaningful(newAdmonition.color) ? RCTUIColorFromSharedColor(newAdmonition.color) : nil;
    [style setAdmonitionColor:color forKind:kind];
    changed = YES;
  }

  if (newAdmonition.backgroundColor != oldAdmonition.backgroundColor) {
    RCTUIColor *backgroundColor = RCTUIColorFromSharedColor(newAdmonition.backgroundColor);
    [style setAdmonitionBackgroundColor:CGColorGetAlpha(backgroundColor.CGColor) > 0 ? backgroundColor : nil
                                forKind:kind];
    changed = YES;
  }

  NSString *title = [NSString stringWithUTF8String:newTitle.c_str()] ?: @"";
  if (![title isEqualToString:[style admonitionTitleForKind:kind]]) {
    [style setAdmonitionTitle:title forKind:kind];
    changed = YES;
  }

  return changed;
}

template <typename InputProps>
BOOL applyInputStyleProps(ENRMInputFormatterStyle *style, const InputProps &newProps, const InputProps &oldProps)
{
  BOOL changed = NO;

  if (newProps.fontSize != oldProps.fontSize) {
    CGFloat fontSize = newProps.fontSize > 0 ? newProps.fontSize : 16.0;
    style.baseFont = [style.baseFont fontWithSize:fontSize];
    changed = YES;
  }

  if (newProps.fontWeight != oldProps.fontWeight) {
    CGFloat fontSize = style.baseFont.pointSize;
    if (!newProps.fontWeight.empty()) {
      NSString *weightString = [NSString stringWithUTF8String:newProps.fontWeight.c_str()];
      UIFontWeight weight = ENRMFontWeightFromString(weightString);
      style.baseFont = [UIFont systemFontOfSize:fontSize weight:weight];
    } else {
      style.baseFont = [UIFont systemFontOfSize:fontSize];
    }
    changed = YES;
  }

  if (newProps.fontFamily != oldProps.fontFamily) {
    if (!newProps.fontFamily.empty()) {
      NSString *familyName = [NSString stringWithUTF8String:newProps.fontFamily.c_str()];
      UIFont *customFont = [UIFont fontWithName:familyName size:style.baseFont.pointSize];
      if (customFont) {
        style.baseFont = customFont;
      }
    } else {
      style.baseFont = [UIFont systemFontOfSize:style.baseFont.pointSize];
    }
    changed = YES;
  }

  if (newProps.color != oldProps.color) {
    if (isColorMeaningful(newProps.color)) {
      style.baseTextColor = RCTUIColorFromSharedColor(newProps.color);
    } else {
      style.baseTextColor = [RCTUIColor labelColor];
    }
    changed = YES;
  }

  if (newProps.lineHeight != oldProps.lineHeight) {
    style.baseLineHeight = newProps.lineHeight > 0 ? newProps.lineHeight : 0;
    changed = YES;
  }

  if (newProps.markdownStyle.strong.color != oldProps.markdownStyle.strong.color) {
    if (isColorMeaningful(newProps.markdownStyle.strong.color)) {
      style.boldColor = RCTUIColorFromSharedColor(newProps.markdownStyle.strong.color);
    } else {
      style.boldColor = nil;
    }
    changed = YES;
  }

  if (newProps.markdownStyle.em.color != oldProps.markdownStyle.em.color) {
    if (isColorMeaningful(newProps.markdownStyle.em.color)) {
      style.italicColor = RCTUIColorFromSharedColor(newProps.markdownStyle.em.color);
    } else {
      style.italicColor = nil;
    }
    changed = YES;
  }

  if (newProps.markdownStyle.link.color != oldProps.markdownStyle.link.color) {
    style.linkColor = RCTUIColorFromSharedColor(newProps.markdownStyle.link.color);
    changed = YES;
  }

  if (newProps.markdownStyle.link.underline != oldProps.markdownStyle.link.underline) {
    style.linkUnderline = newProps.markdownStyle.link.underline;
    changed = YES;
  }

  if (newProps.markdownStyle.link.backgroundColor != oldProps.markdownStyle.link.backgroundColor) {
    RCTUIColor *backgroundColor = RCTUIColorFromSharedColor(newProps.markdownStyle.link.backgroundColor);
    style.linkBackgroundColor = CGColorGetAlpha(backgroundColor.CGColor) > 0 ? backgroundColor : nil;
    changed = YES;
  }

  {
    BOOL linkVariantsChanged = newProps.markdownStyle.linkVariants.size() != oldProps.markdownStyle.linkVariants.size();
    if (!linkVariantsChanged) {
      for (size_t i = 0; i < newProps.markdownStyle.linkVariants.size(); i++) {
        const auto &newVariant = newProps.markdownStyle.linkVariants[i];
        const auto &oldVariant = oldProps.markdownStyle.linkVariants[i];
        if (newVariant.pattern != oldVariant.pattern || newVariant.color != oldVariant.color ||
            newVariant.underline != oldVariant.underline || newVariant.backgroundColor != oldVariant.backgroundColor) {
          linkVariantsChanged = YES;
          break;
        }
      }
    }

    if (linkVariantsChanged) {
      NSMutableArray<ENRMInputLinkVariantStyle *> *variants = [NSMutableArray array];
      for (const auto &entry : newProps.markdownStyle.linkVariants) {
        ENRMInputLinkVariantStyle *variant = [[ENRMInputLinkVariantStyle alloc] init];
        variant.pattern = [[NSString alloc] initWithUTF8String:entry.pattern.c_str()];
        variant.color = RCTUIColorFromSharedColor(entry.color);
        variant.underline = entry.underline;
        RCTUIColor *backgroundColor = RCTUIColorFromSharedColor(entry.backgroundColor);
        variant.backgroundColor = CGColorGetAlpha(backgroundColor.CGColor) > 0 ? backgroundColor : nil;
        variant.regex = [NSRegularExpression regularExpressionWithPattern:variant.pattern options:0 error:nil];
        if (variant.regex != nil) {
          [variants addObject:variant];
        }
      }
      style.linkVariants = variants;
      changed = YES;
    }
  }

  if (newProps.markdownStyle.spoiler.color != oldProps.markdownStyle.spoiler.color) {
    style.spoilerColor = RCTUIColorFromSharedColor(newProps.markdownStyle.spoiler.color);
    changed = YES;
  }

  if (newProps.markdownStyle.spoiler.backgroundColor != oldProps.markdownStyle.spoiler.backgroundColor) {
    style.spoilerBackgroundColor = RCTUIColorFromSharedColor(newProps.markdownStyle.spoiler.backgroundColor);
    changed = YES;
  }

  if (newProps.markdownStyle.list.itemSpacing != oldProps.markdownStyle.list.itemSpacing) {
    style.listItemSpacing = newProps.markdownStyle.list.itemSpacing;
    changed = YES;
  }

  const auto &newQuote = newProps.markdownStyle.blockquote;
  const auto &oldQuote = oldProps.markdownStyle.blockquote;
  if (newQuote.borderColor != oldQuote.borderColor) {
    style.blockquoteBorderColor = RCTUIColorFromSharedColor(newQuote.borderColor);
    changed = YES;
  }
  if (newQuote.borderWidth != oldQuote.borderWidth) {
    style.blockquoteBorderWidth = newQuote.borderWidth;
    changed = YES;
  }
  if (newQuote.gapWidth != oldQuote.gapWidth) {
    style.blockquoteGapWidth = newQuote.gapWidth;
    changed = YES;
  }
  if (newQuote.color != oldQuote.color) {
    style.blockquoteColor = RCTUIColorFromSharedColor(newQuote.color);
    changed = YES;
  }

  const auto &newTitles = newProps.admonitionTitles;
  changed |=
      ENRMInputApplyAdmonitionProps(style, 0, newQuote.admonitions.note, oldQuote.admonitions.note, newTitles.note);
  changed |= ENRMInputApplyAdmonitionProps(style, 1, newQuote.admonitions.tip, oldQuote.admonitions.tip, newTitles.tip);
  changed |= ENRMInputApplyAdmonitionProps(style, 2, newQuote.admonitions.important, oldQuote.admonitions.important,
                                           newTitles.important);
  changed |= ENRMInputApplyAdmonitionProps(style, 3, newQuote.admonitions.warning, oldQuote.admonitions.warning,
                                           newTitles.warning);
  changed |= ENRMInputApplyAdmonitionProps(style, 4, newQuote.admonitions.caution, oldQuote.admonitions.caution,
                                           newTitles.caution);

  const auto &newCode = newProps.markdownStyle.codeBlock;
  const auto &oldCode = oldProps.markdownStyle.codeBlock;
  if (newCode.color != oldCode.color) {
    style.codeBlockColor = RCTUIColorFromSharedColor(newCode.color);
    changed = YES;
  }
  if (newCode.backgroundColor != oldCode.backgroundColor) {
    style.codeBlockBackgroundColor = RCTUIColorFromSharedColor(newCode.backgroundColor);
    changed = YES;
  }
  if (newCode.borderColor != oldCode.borderColor) {
    style.codeBlockBorderColor = RCTUIColorFromSharedColor(newCode.borderColor);
    changed = YES;
  }
  if (newCode.borderWidth != oldCode.borderWidth) {
    style.codeBlockBorderWidth = newCode.borderWidth;
    changed = YES;
  }
  if (newCode.borderRadius != oldCode.borderRadius) {
    style.codeBlockBorderRadius = newCode.borderRadius;
    changed = YES;
  }
  if (newCode.padding != oldCode.padding) {
    style.codeBlockPadding = newCode.padding;
    changed = YES;
  }
  if (newCode.fontFamily != oldCode.fontFamily) {
    style.codeBlockFontFamily =
        newCode.fontFamily.empty() ? nil : [NSString stringWithUTF8String:newCode.fontFamily.c_str()];
    changed = YES;
  }
  if (newCode.fontSize != oldCode.fontSize) {
    style.codeBlockFontSize = newCode.fontSize;
    changed = YES;
  }

  changed = ENRMApplySyntaxColors(style, newCode.syntaxColors, oldCode.syntaxColors) || changed;

  const auto &newTask = newProps.markdownStyle.taskList;
  const auto &oldTask = oldProps.markdownStyle.taskList;
  if (newTask.checkedColor != oldTask.checkedColor) {
    style.taskListCheckedColor = RCTUIColorFromSharedColor(newTask.checkedColor);
    changed = YES;
  }
  if (newTask.borderColor != oldTask.borderColor) {
    style.taskListBorderColor = RCTUIColorFromSharedColor(newTask.borderColor);
    changed = YES;
  }
  if (newTask.checkmarkColor != oldTask.checkmarkColor) {
    style.taskListCheckmarkColor = RCTUIColorFromSharedColor(newTask.checkmarkColor);
    changed = YES;
  }
  if (newTask.checkboxSize != oldTask.checkboxSize) {
    style.taskListCheckboxSize = newTask.checkboxSize;
    changed = YES;
  }
  if (newTask.checkboxBorderRadius != oldTask.checkboxBorderRadius) {
    style.taskListCheckboxBorderRadius = newTask.checkboxBorderRadius;
    changed = YES;
  }
  if (newTask.checkedTextColor != oldTask.checkedTextColor) {
    style.taskListCheckedTextColor =
        isColorMeaningful(newTask.checkedTextColor) ? RCTUIColorFromSharedColor(newTask.checkedTextColor) : nil;
    changed = YES;
  }
  if (newTask.checkedStrikethrough != oldTask.checkedStrikethrough) {
    style.taskListCheckedStrikethrough = newTask.checkedStrikethrough;
    changed = YES;
  }

  const auto &newTable = newProps.markdownStyle.table;
  const auto &oldTable = oldProps.markdownStyle.table;
  if (newTable.borderColor != oldTable.borderColor) {
    style.tableBorderColor = RCTUIColorFromSharedColor(newTable.borderColor);
    changed = YES;
  }
  if (newTable.headerBackgroundColor != oldTable.headerBackgroundColor) {
    style.tableHeaderBackgroundColor = RCTUIColorFromSharedColor(newTable.headerBackgroundColor);
    changed = YES;
  }
  if (newTable.headerTextColor != oldTable.headerTextColor) {
    style.tableHeaderTextColor =
        isColorMeaningful(newTable.headerTextColor) ? RCTUIColorFromSharedColor(newTable.headerTextColor) : nil;
    changed = YES;
  }
  if (newTable.borderWidth != style.tableBorderWidth) {
    style.tableBorderWidth = newTable.borderWidth;
    changed = YES;
  }
  if (newTable.cellPaddingHorizontal != style.tableCellPaddingHorizontal) {
    style.tableCellPaddingHorizontal = newTable.cellPaddingHorizontal;
    changed = YES;
  }
  if (newTable.cellPaddingVertical != style.tableCellPaddingVertical) {
    style.tableCellPaddingVertical = newTable.cellPaddingVertical;
    changed = YES;
  }

  if (newProps.markdownStyle.inlineImage.size != oldProps.markdownStyle.inlineImage.size) {
    style.inlineImageSize = newProps.markdownStyle.inlineImage.size;
    changed = YES;
  }

  changed |= applyHeadingLevelProps(style, 1, newProps.markdownStyle.h1, oldProps.markdownStyle.h1);
  changed |= applyHeadingLevelProps(style, 2, newProps.markdownStyle.h2, oldProps.markdownStyle.h2);
  changed |= applyHeadingLevelProps(style, 3, newProps.markdownStyle.h3, oldProps.markdownStyle.h3);
  changed |= applyHeadingLevelProps(style, 4, newProps.markdownStyle.h4, oldProps.markdownStyle.h4);
  changed |= applyHeadingLevelProps(style, 5, newProps.markdownStyle.h5, oldProps.markdownStyle.h5);
  changed |= applyHeadingLevelProps(style, 6, newProps.markdownStyle.h6, oldProps.markdownStyle.h6);

  return changed;
}
