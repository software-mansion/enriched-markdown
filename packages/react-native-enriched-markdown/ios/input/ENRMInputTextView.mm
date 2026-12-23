#import "ENRMInputTextView.h"
#import "ENRMInputLayoutManager.h"
#import "ENRMInputTableLayout.h"
#import "EnrichedMarkdownTextInput+Internal.h"
#import "EnrichedMarkdownTextInput.h"
#import "PasteboardUtils.h"
#if TARGET_OS_OSX
#import <objc/message.h>
#endif

NSString *const kENRMMarkdownPasteboardType = @"com.swmansion.enriched-markdown.markdown";

#if !TARGET_OS_OSX

// A tap on blank text moves the caret to the next word, which is in another cell.
@interface ENRMTableCellTokenizer : NSObject <UITextInputTokenizer>
@property (nonatomic, weak) UITextView *textView;
@property (nonatomic, strong) id<UITextInputTokenizer> textTokenizer;
@end

@implementation ENRMTableCellTokenizer

- (BOOL)isPosition:(UITextPosition *)position
        atBoundary:(UITextGranularity)granularity
       inDirection:(UITextDirection)direction
{
  if (granularity == UITextGranularityWord) {
    UITextView *textView = _textView;
    NSInteger index = [textView offsetFromPosition:textView.beginningOfDocument toPosition:position];
    if (ENRMIsTableCellBreakAtIndex(textView.textStorage, index) ||
        ENRMIsTableCellBreakAtIndex(textView.textStorage, index - 1)) {
      return YES;
    }
  }
  return [_textTokenizer isPosition:position atBoundary:granularity inDirection:direction];
}

- (UITextRange *)rangeEnclosingPosition:(UITextPosition *)position
                        withGranularity:(UITextGranularity)granularity
                            inDirection:(UITextDirection)direction
{
  return [_textTokenizer rangeEnclosingPosition:position withGranularity:granularity inDirection:direction];
}

- (UITextPosition *)positionFromPosition:(UITextPosition *)position
                              toBoundary:(UITextGranularity)granularity
                             inDirection:(UITextDirection)direction
{
  return [_textTokenizer positionFromPosition:position toBoundary:granularity inDirection:direction];
}

- (BOOL)isPosition:(UITextPosition *)position
    withinTextUnit:(UITextGranularity)granularity
       inDirection:(UITextDirection)direction
{
  return [_textTokenizer isPosition:position withinTextUnit:granularity inDirection:direction];
}

@end

@implementation ENRMInputTextView {
  CGFloat _lastLayoutWidth;
  CGSize _lastDrawnSize;
  BOOL _keepsScrollPosition;
  ENRMTableCellTokenizer *_tokenizer;
}

- (void)performKeepingScrollPosition:(NS_NOESCAPE void (^)(void))changes
{
  _keepsScrollPosition = YES;
  changes();
  [self layoutIfNeeded];
  _keepsScrollPosition = NO;
}

- (id<UITextInputTokenizer>)tokenizer
{
  id<UITextInputTokenizer> textTokenizer = super.tokenizer;
  if (textTokenizer == nil) {
    return nil;
  }
  if (_tokenizer == nil) {
    _tokenizer = [[ENRMTableCellTokenizer alloc] init];
    _tokenizer.textView = self;
  }
  _tokenizer.textTokenizer = textTokenizer;
  return _tokenizer;
}

- (void)copy:(id)sender
{
  NSRange selection = self.selectedRange;
  if (selection.length == 0) {
    return;
  }

  NSString *plainText = [self.markdownTextInput plainTextForSelectedRange] ?: [self.text substringWithRange:selection];
  NSString *markdown = [self.markdownTextInput markdownForSelectedRange];
  NSMutableDictionary *items = [NSMutableDictionary dictionary];
  items[kUTIPlainText] = plainText;
  if (markdown.length > 0) {
    items[kENRMMarkdownPasteboardType] = markdown;
  }
  copyItemsToPasteboard(items);
}

- (void)cut:(id)sender
{
  [self copy:sender];
  [self.markdownTextInput replaceSelectedTextWith:@"" formattingRanges:@[]];
}

- (void)paste:(id)sender
{
  UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];

  NSString *markdown = nil;
  id markdownValue = [pasteboard valueForPasteboardType:kENRMMarkdownPasteboardType];
  if ([markdownValue isKindOfClass:[NSString class]]) {
    markdown = markdownValue;
  } else if ([markdownValue isKindOfClass:[NSData class]]) {
    markdown = [[NSString alloc] initWithData:markdownValue encoding:NSUTF8StringEncoding];
  }

  BOOL pastesIntoCode = [self.markdownTextInput selectionStartsOnCodeLine] && pasteboard.string.length > 0;
  if (markdown.length > 0 && self.markdownTextInput != nil && !pastesIntoCode) {
    [self.markdownTextInput pasteMarkdown:markdown];
    return;
  }

  // External plain text is treated as markdown so pasted syntax ("- ", "#",
  // "**") formats instead of landing literal; syntax-free text is unchanged.
  NSString *plainText = pasteboard.string;
  if (plainText.length > 0 && self.markdownTextInput != nil) {
    [self.markdownTextInput pasteMarkdown:plainText];
  } else if (plainText.length > 0) {
    [self replaceRange:self.selectedTextRange withText:plainText];
  }
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender
{
  if (action == @selector(paste:)) {
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    if (pasteboard.hasStrings || [pasteboard containsPasteboardTypes:@[ kENRMMarkdownPasteboardType ]]) {
      return YES;
    }
  }
  return [super canPerformAction:action withSender:sender];
}

/// Pins to the top while the text fits the height Yoga allows: the view is
/// about to grow to fit it, so UIKit scrolling to the caret now would cause
/// flickering as the text is bottom-aligned for a frame until the resize lands.
- (void)setContentOffset:(CGPoint)contentOffset
{
  if (!_keepsScrollPosition) {
    [super setContentOffset:[self pinnedContentOffset:contentOffset]];
  }
}

- (void)setContentOffset:(CGPoint)contentOffset animated:(BOOL)animated
{
  if (!_keepsScrollPosition) {
    [super setContentOffset:[self pinnedContentOffset:contentOffset] animated:animated];
  }
}

- (CGPoint)pinnedContentOffset:(CGPoint)contentOffset
{
  if (self.markdownTextInput == nil) {
    return contentOffset;
  }
  CGFloat textHeight = [self.layoutManager usedRectForTextContainer:self.textContainer].size.height +
                       self.textContainerInset.top + self.textContainerInset.bottom;
  // The textHeight is below the limits, so we undo the scroll to prevent flickering
  if (textHeight <= self.markdownTextInput.maxContentHeight) {
    contentOffset.y = -self.adjustedContentInset.top;
  }
  return contentOffset;
}

- (void)layoutSubviews
{
  [super layoutSubviews];
  CGSize size = self.bounds.size;
  if (!CGSizeEqualToSize(size, _lastDrawnSize)) {
    _lastDrawnSize = size;
    [self setNeedsDisplay];
  }
  CGFloat currentWidth = size.width;
  if (self.markdownTextInput != nil && fabs(currentWidth - _lastLayoutWidth) > 0.5) {
    _lastLayoutWidth = currentWidth;
    [self.markdownTextInput scheduleRelayoutIfNeeded];
  }
}

- (CGRect)caretRectForPosition:(UITextPosition *)position
{
  CGRect rect = [super caretRectForPosition:position];
  NSLayoutManager *layoutManager = self.layoutManager;
  if (![layoutManager isKindOfClass:[ENRMInputLayoutManager class]]) {
    return rect;
  }
  NSUInteger index = (NSUInteger)MAX([self offsetFromPosition:self.beginningOfDocument toPosition:position], 0);
  if (index > 0 && index < self.textStorage.length) {
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:index];
    CGFloat lineTop = CGRectGetMinY([layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL]);
    if (CGRectGetMidY(rect) < self.textContainerInset.top + lineTop) {
      index--;
    }
  }
  ENRMInputLayoutManager *inputLayoutManager = (ENRMInputLayoutManager *)layoutManager;
  UIEdgeInsets insets = [inputLayoutManager blockInsetsForLineAtCharacterIndex:index];
  CGFloat padding = insets.top + insets.bottom;
  if (padding <= 0) {
    return rect;
  }
  if ([inputLayoutManager isEmptyLastLineAtCharacterIndex:index]) {
    CGRect line = inputLayoutManager.extraLineFragmentRect;
    CGFloat lineHeight = line.size.height - padding;
    if (rect.size.height > lineHeight + padding / 2) {
      rect.size.height -= padding;
    }
    rect.origin.y =
        self.textContainerInset.top + CGRectGetMinY(line) + insets.top + (lineHeight - rect.size.height) / 2;
    return rect;
  }
  if (rect.size.height > padding) {
    rect.origin.y += insets.top;
    rect.size.height -= padding;
  }
  return rect;
}

- (void)deleteBackward
{
  // Backspace at the very start of the document doesn't fire the text-change
  // delegate (nothing precedes the caret), so leaving the first line's list
  // item or quote has to be handled here.
  if (self.markdownTextInput != nil && [self.markdownTextInput handleBackspaceAtDocumentStart]) {
    return;
  }
  [super deleteBackward];
}

- (void)setMarkedText:(NSString *)markedText selectedRange:(NSRange)selectedRange
{
  [self.markdownTextInput clearSelectedCellsForComposition];
  [super setMarkedText:markedText selectedRange:selectedRange];
}

/// Hardware-keyboard Tab / Shift+Tab move between table cells, or indent and
/// outdent the current list item.
/// UIKeyCommand only fires for an attached keyboard; on-screen Tab/Backspace go
/// through the text-change delegate (see handleBlockKeyForReplacementRange:).
- (NSArray<UIKeyCommand *> *)keyCommands
{
  return @[
    [UIKeyCommand keyCommandWithInput:@"\t" modifierFlags:0 action:@selector(enrmTab:)],
    [UIKeyCommand keyCommandWithInput:@"\t" modifierFlags:UIKeyModifierShift action:@selector(enrmBacktab:)],
  ];
}

- (void)enrmTab:(UIKeyCommand *)command
{
  if (![self.markdownTextInput moveInTableBackward:NO]) {
    [self.markdownTextInput indentList];
  }
}

- (void)enrmBacktab:(UIKeyCommand *)command
{
  if (![self.markdownTextInput moveInTableBackward:YES]) {
    [self.markdownTextInput outdentList];
  }
}

- (void)drawRect:(CGRect)rect
{
  [super drawRect:rect];
  // A wholly empty editor has no glyphs, so the layout manager's
  // drawGlyphsForGlyphRange: never runs — draw decorations here instead.
  if (self.text.length == 0) {
    NSLayoutManager *layoutManager = self.layoutManager;
    if ([layoutManager isKindOfClass:[ENRMInputLayoutManager class]]) {
      [(ENRMInputLayoutManager *)layoutManager drawEmptyEditorDecorationsWithInset:self.textContainerInset];
    }
  }
}

@end

#else // TARGET_OS_OSX

@implementation ENRMInputTextView {
  CGFloat _lastLayoutWidth;
}

- (void)copy:(id)sender
{
  NSRange selection = self.selectedRange;
  if (selection.length == 0) {
    return;
  }

  NSString *plainText =
      [self.markdownTextInput plainTextForSelectedRange] ?: [self.string substringWithRange:selection];
  NSString *markdown = [self.markdownTextInput markdownForSelectedRange];
  NSMutableDictionary *items = [NSMutableDictionary dictionary];
  items[kUTIPlainText] = plainText;
  if (markdown.length > 0) {
    items[kENRMMarkdownPasteboardType] = markdown;
  }
  copyItemsToPasteboard(items);
}

- (void)cut:(id)sender
{
  [self copy:sender];
  [self.markdownTextInput replaceSelectedTextWith:@"" formattingRanges:@[]];
}

- (void)paste:(id)sender
{
  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];

  NSString *markdown = [pasteboard stringForType:kENRMMarkdownPasteboardType];
  BOOL pastesIntoCode = [self.markdownTextInput selectionStartsOnCodeLine] &&
                        [pasteboard stringForType:NSPasteboardTypeString].length > 0;
  if (markdown.length > 0 && self.markdownTextInput != nil && !pastesIntoCode) {
    [self.markdownTextInput pasteMarkdown:markdown];
    return;
  }

  // External plain text is treated as markdown so pasted syntax ("- ", "#",
  // "**") formats instead of landing literal; syntax-free text is unchanged.
  NSString *plainText = [pasteboard stringForType:NSPasteboardTypeString];
  if (plainText.length > 0 && self.markdownTextInput != nil) {
    [self.markdownTextInput pasteMarkdown:plainText];
  } else if (plainText.length > 0) {
    [self insertText:plainText replacementRange:self.selectedRange];
  }
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem
{
  if (menuItem.action == @selector(paste:)) {
    NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
    return ([pasteboard stringForType:NSPasteboardTypeString] != nil ||
            [pasteboard stringForType:kENRMMarkdownPasteboardType] != nil);
  }
  return [super validateMenuItem:menuItem];
}

- (BOOL)acceptsFirstResponder
{
  NSEvent *event = NSApp.currentEvent;
  if (event.type == NSEventTypeLeftMouseDown && event.window == self.window) {
    CGPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if ([self.markdownTextInput taskItemWithCheckboxAtPoint:point] != nil) {
      return NO;
    }
  }
  return self.isEditable;
}

- (void)mouseDown:(NSEvent *)event
{
  if ([self.markdownTextInput toggleTaskItemCheckboxAtPoint:[self convertPoint:event.locationInWindow fromView:nil]]) {
    return;
  }
  if (self.window != nil) {
    [self.window makeFirstResponder:self];
  }
  [super mouseDown:event];
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  NSMenu *menu = [super menuForEvent:event];
  if (self.markdownTextInput != nil) {
    return [self.markdownTextInput enrichedMenuForEvent:event defaultMenu:menu textView:self];
  }
  return menu;
}

- (void)insertBacktab:(id)sender
{
  if (![self.markdownTextInput moveInTableBackward:YES]) {
    [super insertBacktab:sender];
  }
}

- (void)setMarkedText:(id)string selectedRange:(NSRange)selectedRange replacementRange:(NSRange)replacementRange
{
  NSRange selection = self.selectedRange;
  if ([self.markdownTextInput clearSelectedCellsForComposition] && NSEqualRanges(replacementRange, selection)) {
    replacementRange = self.selectedRange;
  }
  [super setMarkedText:string selectedRange:selectedRange replacementRange:replacementRange];
}

- (void)setTypingAttributes:(NSDictionary *)typingAttributes
{
  // RCTUITextView's override discards the value and always resets to
  // defaultTextAttributes.  We need the actual value (e.g. list paragraph
  // indent) to reach NSTextView so the caret positions correctly.
  struct objc_super superSuper = {self, [NSTextView class]};
  ((void (*)(struct objc_super *, SEL, NSDictionary *))objc_msgSendSuper)(&superSuper, _cmd, typingAttributes);
}

- (void)layout
{
  [super layout];
  CGFloat currentWidth = self.bounds.size.width;
  if (self.markdownTextInput != nil && fabs(currentWidth - _lastLayoutWidth) > 0.5) {
    _lastLayoutWidth = currentWidth;
    [self.markdownTextInput scheduleRelayoutIfNeeded];
  }
}

- (void)drawRect:(NSRect)rect
{
  [super drawRect:rect];
  if (self.string.length == 0) {
    NSLayoutManager *lm = self.layoutManager;
    if ([lm isKindOfClass:[ENRMInputLayoutManager class]]) {
      NSEdgeInsets insets = self.textContainerInsets;
      insets.left += self.textContainer.lineFragmentPadding;
      [(ENRMInputLayoutManager *)lm drawEmptyEditorDecorationsWithInset:insets];
    }
  }
}

@end

#endif
