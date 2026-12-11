#import "ENRMInputLayoutManager.h"
#import "ENRMInputBlockType.h"
#import "ENRMInputBlockquoteDrawer.h"
#import "ENRMInputCodeBlockDrawer.h"
#import "ENRMInputListMarkerDrawer.h"
#import "ENRMInputTableDrawer.h"

@implementation ENRMInputLayoutManager {
  NSRange _insetsParagraph;
}

- (instancetype)init
{
  if (self = [super init]) {
    _listMarkerDrawer = [[ENRMInputListMarkerDrawer alloc] init];
    _blockquoteDrawer = [[ENRMInputBlockquoteDrawer alloc] init];
    _codeBlockDrawer = [[ENRMInputCodeBlockDrawer alloc] init];
    _tableDrawer = [[ENRMInputTableDrawer alloc] init];
    _decorationDrawers = @[ _blockquoteDrawer, _listMarkerDrawer ];
    self.delegate = self;
  }
  return self;
}

#pragma mark - NSLayoutManager Overrides

- (void)processEditingForTextStorage:(NSTextStorage *)textStorage
                              edited:(NSTextStorageEditActions)editMask
                               range:(NSRange)newCharRange
                      changeInLength:(NSInteger)delta
                    invalidatedRange:(NSRange)invalidatedCharRange
{
  _insetsParagraph = NSMakeRange(0, 0);
  [super processEditingForTextStorage:textStorage
                               edited:editMask
                                range:newCharRange
                       changeInLength:delta
                     invalidatedRange:invalidatedCharRange];
}

- (void)drawBackgroundForGlyphRange:(NSRange)glyphsToShow atPoint:(CGPoint)origin
{
  [_codeBlockDrawer drawBackgroundForGlyphRange:glyphsToShow layoutManager:self atPoint:origin];
  [_tableDrawer drawBackgroundForGlyphRange:glyphsToShow layoutManager:self atPoint:origin];
  [super drawBackgroundForGlyphRange:glyphsToShow atPoint:origin];
}

- (void)setExtraLineFragmentRect:(CGRect)fragmentRect
                        usedRect:(CGRect)usedRect
                   textContainer:(NSTextContainer *)container
{
  if (container != nil && !CGRectIsEmpty(fragmentRect)) {
    CGFloat top = _codeBlockDrawer.trailingLineTopInset + _tableDrawer.trailingLineTopInset;
    CGFloat bottom = _codeBlockDrawer.trailingLineBottomInset + _tableDrawer.trailingLineBottomInset;
    fragmentRect.size.height += top + bottom;
    usedRect.origin.y += top;
  }
  [super setExtraLineFragmentRect:fragmentRect usedRect:usedRect textContainer:container];
}

- (void)drawGlyphsForGlyphRange:(NSRange)glyphsToShow atPoint:(CGPoint)origin
{
  [super drawGlyphsForGlyphRange:glyphsToShow atPoint:origin];

  for (id<ENRMInputDecorationDrawer> drawer in _decorationDrawers) {
    [drawer drawDecorationsForGlyphRange:glyphsToShow layoutManager:self atPoint:origin];
  }
}

#pragma mark - NSLayoutManagerDelegate

- (UIEdgeInsets)blockInsetsForLineWithCharacterRange:(NSRange)characters
{
  NSString *string = self.textStorage.string;
  if (characters.location >= string.length) {
    return UIEdgeInsetsZero;
  }
  if (!NSLocationInRange(characters.location, _insetsParagraph)) {
    _insetsParagraph = [string paragraphRangeForRange:NSMakeRange(characters.location, 0)];
  }
  NSRange paragraph = _insetsParagraph;
  ENRMInputTableRowLayout *row = [self.textStorage attribute:ENRMTableRowLayoutAttributeName
                                                     atIndex:paragraph.location
                                              effectiveRange:NULL];
  if (row != nil) {
    BOOL startsRow = characters.location == paragraph.location;
    BOOL endsRow = NSMaxRange(characters) >= NSMaxRange(paragraph);
    return UIEdgeInsetsMake(startsRow ? row.topInset : 0, 0, endsRow ? row.bottomInset : 0, 0);
  }

  CGFloat inset = _codeBlockDrawer.style.codeBlockInset;
  if (inset <= 0 || !ENRMIsCodeLineAtIndex(self.textStorage, paragraph.location)) {
    return UIEdgeInsetsZero;
  }

  BOOL startsRun = characters.location == paragraph.location;
  if (startsRun && paragraph.location > 0) {
    NSUInteger previous = [string paragraphRangeForRange:NSMakeRange(paragraph.location - 1, 0)].location;
    startsRun = !ENRMIsCodeLineAtIndex(self.textStorage, previous);
  }
  NSUInteger paragraphEnd = NSMaxRange(paragraph);
  BOOL endsRun = NSMaxRange(characters) >= paragraphEnd;
  if (endsRun && paragraphEnd < string.length) {
    endsRun = !ENRMIsCodeLineAtIndex(self.textStorage, paragraphEnd);
  } else if (endsRun && [string characterAtIndex:paragraphEnd - 1] == '\n') {
    endsRun = !_codeBlockDrawer.trailingCode;
  }
  return UIEdgeInsetsMake(startsRun ? inset : 0, 0, endsRun ? inset : 0, 0);
}

- (BOOL)isEmptyLastLineAtCharacterIndex:(NSUInteger)index
{
  NSString *string = self.textStorage.string;
  NSUInteger length = string.length;
  return index >= length && (length == 0 || [string characterAtIndex:length - 1] == '\n');
}

- (UIEdgeInsets)blockInsetsForLineAtCharacterIndex:(NSUInteger)index
{
  if ([self isEmptyLastLineAtCharacterIndex:index]) {
    return UIEdgeInsetsMake(_codeBlockDrawer.trailingLineTopInset + _tableDrawer.trailingLineTopInset, 0,
                            _codeBlockDrawer.trailingLineBottomInset + _tableDrawer.trailingLineBottomInset, 0);
  }
  NSRange glyphs = NSMakeRange(0, 0);
  NSUInteger glyphIndex = [self glyphIndexForCharacterAtIndex:MIN(index, self.textStorage.length - 1)];
  [self lineFragmentRectForGlyphAtIndex:glyphIndex effectiveRange:&glyphs];
  return [self blockInsetsForLineWithCharacterRange:[self characterRangeForGlyphRange:glyphs actualGlyphRange:NULL]];
}

- (BOOL)layoutManager:(NSLayoutManager *)layoutManager
    shouldSetLineFragmentRect:(inout CGRect *)lineFragmentRect
         lineFragmentUsedRect:(inout CGRect *)lineFragmentUsedRect
               baselineOffset:(inout CGFloat *)baselineOffset
              inTextContainer:(NSTextContainer *)textContainer
                forGlyphRange:(NSRange)glyphRange
{
  if (glyphRange.length == 0) {
    return NO;
  }
  NSRange characters = [self characterRangeForGlyphRange:glyphRange actualGlyphRange:NULL];
  UIEdgeInsets insets = [self blockInsetsForLineWithCharacterRange:characters];
  if (insets.top <= 0 && insets.bottom <= 0) {
    return NO;
  }
  lineFragmentRect->size.height += insets.top + insets.bottom;
  lineFragmentUsedRect->size.height += insets.top + insets.bottom;
  *baselineOffset += insets.top;
  return YES;
}

#pragma mark - Empty Editor

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset
{
  [_codeBlockDrawer drawEmptyEditorDecorationsWithInset:inset layoutManager:self];
  [_tableDrawer drawEmptyEditorDecorationsWithInset:inset layoutManager:self];
  for (id<ENRMInputDecorationDrawer> drawer in _decorationDrawers) {
    [drawer drawEmptyEditorDecorationsWithInset:inset layoutManager:self];
  }
}

@end
