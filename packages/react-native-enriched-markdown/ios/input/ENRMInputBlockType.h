#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Block-level (paragraph-scoped) element types. A block covers whole lines,
/// unlike inline styles (ENRMInputStyleType) which cover character ranges.
///
/// Paragraph is the default: every line is a paragraph until a block handler
/// claims it. Concrete block types (headings, list items, etc.) are appended
/// here as their handlers are added — each new case must have a matching
/// id<ENRMBlockHandler> registered in ENRMInputFormatter.
typedef NS_ENUM(NSInteger, ENRMInputBlockType) {
  ENRMInputBlockTypeParagraph = 0,
  ENRMInputBlockTypeHeading1 = 1,
  ENRMInputBlockTypeHeading2 = 2,
  ENRMInputBlockTypeHeading3 = 3,
  ENRMInputBlockTypeHeading4 = 4,
  ENRMInputBlockTypeHeading5 = 5,
  ENRMInputBlockTypeHeading6 = 6,
  ENRMInputBlockTypeUnorderedListItem = 7,
  ENRMInputBlockTypeOrderedListItem = 8,
  ENRMInputBlockTypeBlockquote = 9,
  ENRMInputBlockTypeCodeBlock = 10,
  ENRMInputBlockTypeTaskListItem = 11,
  ENRMInputBlockTypeTableRow = 12,
  ENRMInputBlockTypeAdmonition = 13,
};

/// Whether the type is a list item (nesting depth rides in the range's level).
static inline BOOL ENRMBlockTypeIsListItem(ENRMInputBlockType type)
{
  return type == ENRMInputBlockTypeUnorderedListItem || type == ENRMInputBlockTypeOrderedListItem ||
         type == ENRMInputBlockTypeTaskListItem;
}

/// Whether the type is a quote or an admonition: a bar, a gap and the quote text color.
static inline BOOL ENRMInputBlockTypeIsQuoted(ENRMInputBlockType type)
{
  return type == ENRMInputBlockTypeBlockquote || type == ENRMInputBlockTypeAdmonition;
}

/// Whether the type indents its lines: list items, quotes, admonitions and code lines.
static inline BOOL ENRMBlockTypeIsIndented(ENRMInputBlockType type)
{
  return ENRMBlockTypeIsListItem(type) || ENRMInputBlockTypeIsQuoted(type) || type == ENRMInputBlockTypeCodeBlock;
}

/// An admonition's kind rides in the range's level: 0 note, 1 tip, 2 important, 3 warning, 4 caution.
static const NSInteger kENRMInputAdmonitionKindCount = 5;

/// The lowercase word of a kind. A kind out of range is a note.
static inline NSString *ENRMInputAdmonitionTypeName(NSInteger kind)
{
  switch (kind) {
    case 1:
      return @"tip";
    case 2:
      return @"important";
    case 3:
      return @"warning";
    case 4:
      return @"caution";
    default:
      return @"note";
  }
}

/// The kind of a lowercase word. An unknown word is a note.
static inline NSInteger ENRMInputAdmonitionKindForTypeName(NSString *_Nullable typeName)
{
  for (NSInteger kind = 1; kind < kENRMInputAdmonitionKindCount; kind++) {
    if ([typeName isEqualToString:ENRMInputAdmonitionTypeName(kind)]) {
      return kind;
    }
  }
  return 0;
}

/// Maximum bullet-list nesting depth (0-based). Depth is carried as the block's
/// level payload (ENRMBlockRange.level), clamped into [0, kENRMMaxListDepth].
static const NSInteger kENRMMaxListDepth = 5;

/// Bullet-list layout metrics (points). Shared by the list block handler (which
/// reserves the head-indent column via the paragraph style) and the layout
/// manager (which draws the marker glyph into that column). Text for a list item
/// at depth d starts at (d + 1) * kENRMListIndentPerDepth from the leading edge;
/// the marker is centered kENRMListBulletGap before the text.
static const CGFloat kENRMListIndentPerDepth = 18.0;
static const CGFloat kENRMListBulletGap = 9.0;
static const CGFloat kENRMListCheckboxGap = 4.0;

/// Maps a heading level (1-6) to its ENRMInputBlockType. Levels outside 1-6 are
/// clamped into range. The contiguous Heading1..Heading6 enum values make this a
/// simple offset from the Heading1 base.
static inline ENRMInputBlockType ENRMBlockTypeForHeadingLevel(NSInteger level)
{
  if (level < 1) {
    level = 1;
  } else if (level > 6) {
    level = 6;
  }
  return (ENRMInputBlockType)(ENRMInputBlockTypeHeading1 + (level - 1));
}

/// The heading level (1-6) for a heading block type, or 0 if the type is not a
/// heading. Inverse of ENRMBlockTypeForHeadingLevel.
static inline NSInteger ENRMHeadingLevelForBlockType(ENRMInputBlockType type)
{
  if (type >= ENRMInputBlockTypeHeading1 && type <= ENRMInputBlockTypeHeading6) {
    return (NSInteger)(type - ENRMInputBlockTypeHeading1) + 1;
  }
  return 0;
}

static inline BOOL ENRMBlockTypeAnchorsOnLineBreak(ENRMInputBlockType type)
{
  return ENRMBlockTypeIsIndented(type) || type == ENRMInputBlockTypeTableRow;
}

/// Whether an emptied line of this type keeps a zero-length anchor (an emptied
/// heading stays a heading, an emptied bullet keeps its marker) instead of
/// reverting to a plain paragraph.
static inline BOOL ENRMBlockTypePersistsWhenEmpty(ENRMInputBlockType type)
{
  return (type >= ENRMInputBlockTypeHeading1 && type <= ENRMInputBlockTypeHeading6) ||
         ENRMBlockTypeAnchorsOnLineBreak(type);
}

/// NSAttributedString attribute carrying the ENRMInputBlockType (boxed NSNumber)
/// of the paragraph a character belongs to. Set by ENRMInputFormatter on the
/// paragraphs a block claims; the next block pass uses it to find and strip the
/// previous pass's styling before re-applying.
extern NSAttributedStringKey const ENRMBlockTypeAttributeName;

/// NSAttributedString attribute carrying the block's integer payload (boxed
/// NSNumber) — e.g. heading level or list depth. See ENRMBlockRange.level.
/// Applied and stripped alongside ENRMBlockTypeAttributeName.
extern NSAttributedStringKey const ENRMBlockLevelAttributeName;

/// NSAttributedString attribute carrying an ordered item's 1-based ordinal
/// (boxed NSNumber) so the layout manager can draw its number. Applied and
/// stripped alongside ENRMBlockTypeAttributeName.
extern NSAttributedStringKey const ENRMBlockOrdinalAttributeName;

extern NSAttributedStringKey const ENRMBlockCheckedAttributeName;

/// The admonition kind of the line the character at `index` sits on, or NSNotFound when it is not an admonition line.
static inline NSInteger ENRMInputAdmonitionKindAtIndex(NSAttributedString *text, NSUInteger index)
{
  if (index >= text.length) {
    return NSNotFound;
  }
  NSNumber *type = [text attribute:ENRMBlockTypeAttributeName atIndex:index effectiveRange:NULL];
  if (type == nil || type.integerValue != ENRMInputBlockTypeAdmonition) {
    return NSNotFound;
  }
  NSNumber *kind = [text attribute:ENRMBlockLevelAttributeName atIndex:index effectiveRange:NULL];
  return kind.integerValue;
}

/// Whether the character at `index` sits on a code line.
static inline BOOL ENRMIsCodeLineAtIndex(NSAttributedString *text, NSUInteger index)
{
  if (index >= text.length) {
    return NO;
  }
  NSNumber *type = [text attribute:ENRMBlockTypeAttributeName atIndex:index effectiveRange:NULL];
  return type != nil && type.integerValue == ENRMInputBlockTypeCodeBlock;
}

NS_ASSUME_NONNULL_END
