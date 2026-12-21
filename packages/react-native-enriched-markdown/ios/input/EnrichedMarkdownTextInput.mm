#import "EnrichedMarkdownTextInput.h"
#import "ContextMenuUtils.h"
#import "ENRMAutoLinkDetector.h"
#import "ENRMBlockEditCoordinator.h"
#import "ENRMBlockHandler.h"
#import "ENRMBlockStore.h"
#import "ENRMClipboardCoordinator.h"
#import "ENRMDetectorPipeline.h"
#import "ENRMEditPipeline.h"
#import "ENRMEditSession.h"
#import "ENRMFormattingRange.h"
#import "ENRMFormattingStore.h"
#import "ENRMInputAdmonitionDrawer.h"
#import "ENRMInputBlockquoteDrawer.h"
#import "ENRMInputCodeBlockDrawer.h"
#import "ENRMInputEventEmitter.h"
#import "ENRMInputFormatter.h"
#import "ENRMInputLayoutManager.h"
#import "ENRMInputLinkPrompt.h"
#import "ENRMInputListMarkerDrawer.h"
#import "ENRMInputParser.h"
#import "ENRMInputTableDrawer.h"
#import "ENRMInputTableLayout.h"
#import "ENRMInputTextView.h"
#import "ENRMInputTypingAttributesController.h"
#import "ENRMLinkCoordinator.h"
#import "ENRMLinkRegexConfig.h"
#import "ENRMMarkdownShortcutMatcher.h"
#import "ENRMMentionCoordinator.h"
#import "ENRMStyleHandler.h"
#import "ENRMStyleMergingConfig.h"
#import "ENRMTableEditCoordinator.h"
#import "ENRMUIKit.h"
#import "ENRMViewFreeMeasurement.h"
#import "EnrichedMarkdownTextInput+Internal.h"
#import "InputStylePropsUtils.h"
#import "ParagraphStyleUtils.h"
#import "PasteboardUtils.h"
#import "RuntimeKeys.h"
#import "SelectionColorUtils.h"
#import "StyleConfig.h"
#import <QuartzCore/CABase.h>
#import <objc/runtime.h>
#if TARGET_OS_OSX
#import <React/RCTBackedTextInputDelegate.h>
#else
#import <UIKit/UIGestureRecognizerSubclass.h>
#endif

#import "EnrichedMarkdownTextInputComponentDescriptor.h"
#import <react/renderer/components/EnrichedMarkdownTextSpec/EventEmitters.h>
#import <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>
#import <react/renderer/components/EnrichedMarkdownTextSpec/RCTComponentViewHelpers.h>

#import "EnrichedMarkdownTextInputShadowNode.h"
#import "HeightUpdateUtils.h"
#import <React/RCTConversions.h>
#import <React/RCTFabricComponentsPlugins.h>

using namespace facebook::react;

#if !TARGET_OS_OSX
@interface EnrichedMarkdownTextInput () <
    RCTEnrichedMarkdownTextInputViewProtocol, UITextViewDelegate, UIGestureRecognizerDelegate, ENRMEditPipelineHost,
    ENRMInputEventEmitterDataSource, ENRMInputTypingAttributesDataSource, ENRMTableEditHost>
#else
@interface EnrichedMarkdownTextInput () <RCTEnrichedMarkdownTextInputViewProtocol, RCTBackedTextInputDelegate,
                                         ENRMEditPipelineHost, ENRMInputEventEmitterDataSource,
                                         ENRMInputTypingAttributesDataSource, ENRMTableEditHost>
#endif
- (void)setupTextView;
- (void)applyFormatting;
- (void)applyFormattingScopedToEditAtLocation:(NSUInteger)editLocation insertedLength:(NSUInteger)insertedLength;
- (void)applyFormattingScopedFromParagraphAtLocation:(NSUInteger)editLocation;
- (void)toggleInlineStyle:(ENRMInputStyleType)styleType;
- (void)resetBaseTypingAttributes;
@end

static const NSTimeInterval kENRMAtomicSnapPollInterval = 0.1;
#if !TARGET_OS_OSX
// Near the caret, UIKit's long press recognizes after 0.07s instead of 0.5s.
static const NSTimeInterval kENRMCaretGrabMaxDelay = 0.2;
static const CGFloat kENRMCheckboxTapMaxMovement = 10.0;
static const NSTimeInterval kENRMCheckboxTapMaxDuration = 0.5;

@interface ENRMCheckboxTapGestureRecognizer : UITapGestureRecognizer
@end

@implementation ENRMCheckboxTapGestureRecognizer {
  CGPoint _start;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  [super touchesBegan:touches withEvent:event];
  _start = [touches.anyObject locationInView:nil];
  [self performSelector:@selector(failHeldTap) withObject:nil afterDelay:kENRMCheckboxTapMaxDuration];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
  [super touchesMoved:touches withEvent:event];
  CGPoint point = [touches.anyObject locationInView:nil];
  if (hypot(point.x - _start.x, point.y - _start.y) > kENRMCheckboxTapMaxMovement) {
    self.state = UIGestureRecognizerStateFailed;
  }
}

- (void)failHeldTap
{
  self.state = UIGestureRecognizerStateFailed;
}

- (void)reset
{
  [super reset];
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(failHeldTap) object:nil];
}

@end
#endif

@implementation EnrichedMarkdownTextInput {
  ENRMPlatformTextView *_textView;
  ENRMInputLayoutManager *_layoutManager;
  EnrichedMarkdownTextInputShadowNode::ConcreteState::Shared _state;
  int _heightUpdateCounter;
  ENRMInputFormatter *_formatter;
  ENRMInputFormatterStyle *_formatterStyle;
  ENRMFormattingStore *_formattingStore;
  ENRMBlockStore *_blockStore;
  ENRMInputTypingAttributesController *_typingController;
  ENRMInputEventEmitter *_inputEventEmitter;
  ENRMEditSession *_editSession;
  // How Yoga last sized the input; see -maxContentHeight.
  CGFloat _measureMaxHeight;
  CGFloat _measuredHeight;
  CGFloat _laidOutHeight;    // NAN while the committed layout matches the last measure
  CGFloat _tableLayoutWidth; // NAN unless every table is laid out for this width

  ENRMPlaceholderLabel *_placeholderLabel;
  NSString *_placeholderText;

  NSUInteger _lastTextLength;
  NSRange _lastSelectedRange;
  NSRange _preEditSelectedRange;
  BOOL _atomicSnapScheduled;

  // Block type/level of the line being edited, captured before a text change so
  // a Return that continues a list (or an autocorrect/paste that replaces the
  // line) can restore the right block on the resulting line(s).
  ENRMInputBlockType _preEditBlockType;
  NSInteger _preEditBlockLevel;
  // Whether the replaced range contained a line break, captured before the edit
  // applies (the deleted characters are gone afterwards). Drives the full-vs-
  // scoped reformat decision in handleTextChanged.
  BOOL _preEditReplacedNewline;

#if TARGET_OS_OSX
  NSScrollView *_scrollView;
#else
  UITextAutocapitalizationType _proseAutocapitalizationType;
  BOOL _keyboardOnCodeLine;
#endif

  NSArray<NSString *> *_contextMenuItemTexts;
  NSArray<NSString *> *_contextMenuItemIcons;
  ENRMAutoLinkDetector *_autoLinkDetector;
  ENRMDetectorPipeline *_detectorPipeline;
  ENRMEditPipeline *_editPipeline;
  ENRMBlockEditCoordinator *_blockCoordinator;
  ENRMTableEditCoordinator *_tableCoordinator;
  ENRMMentionCoordinator *_mentionCoordinator;
  ENRMLinkCoordinator *_linkCoordinator;
  ENRMClipboardCoordinator *_clipboardCoordinator;

  ENRMMarkdownShortcutsConfig _markdownShortcutsConfig;

  ENRMInputSelectionMenuConfig _inputSelectionMenuConfig;
  ENRMFormatMenuConfig _formatMenuConfig;

  // Strong owners for the strings the two config structs above reference via
  // `__unsafe_unretained` pointers.
  NSString *_inputSelectionMenuFormatLabel;
  NSString *_inputSelectionMenuCopyAsMarkdownLabel;
  NSString *_formatMenuBoldLabel;
  NSString *_formatMenuItalicLabel;
  NSString *_formatMenuUnderlineLabel;
  NSString *_formatMenuStrikethroughLabel;
  NSString *_formatMenuSpoilerLabel;
  NSString *_formatMenuLinkLabel;
}

@synthesize editSession = _editSession;

#pragma mark - Fabric lifecycle

+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<EnrichedMarkdownTextInputComponentDescriptor>();
}

+ (BOOL)shouldBeRecycled
{
  return NO;
}

- (instancetype)initWithFrame:(CGRect)frame
{
  if (self = [super initWithFrame:frame]) {
    static const auto defaultProps = std::make_shared<const EnrichedMarkdownTextInputProps>();
    _props = defaultProps;

    self.backgroundColor = [RCTUIColor clearColor];
    _heightUpdateCounter = 0;
    _formatter = [[ENRMInputFormatter alloc] init];
    _formatterStyle = [[ENRMInputFormatterStyle alloc] init];
    _formattingStore = [[ENRMFormattingStore alloc] init];
    _blockStore = [[ENRMBlockStore alloc] init];
    _lastTextLength = 0;
    _lastSelectedRange = NSMakeRange(0, 0);
    _mentionCoordinator = [[ENRMMentionCoordinator alloc] initWithFormattingStore:_formattingStore];

    _inputSelectionMenuConfig = (ENRMInputSelectionMenuConfig){.format = YES, .copyAsMarkdown = YES};
    _formatMenuConfig = (ENRMFormatMenuConfig){
        .bold = YES, .italic = YES, .underline = YES, .strikethrough = YES, .spoiler = YES, .link = YES};

    _laidOutHeight = NAN;
    _tableLayoutWidth = NAN;
    [self setupTextView];
    _layoutManager.blockquoteDrawer.style = _formatterStyle;
    _layoutManager.admonitionDrawer.style = _formatterStyle;
    _layoutManager.codeBlockDrawer.style = _formatterStyle;
    _layoutManager.listMarkerDrawer.style = _formatterStyle;
    _layoutManager.tableDrawer.style = _formatterStyle;
    _editSession = [[ENRMEditSession alloc] initWithTextView:_textView];
    _typingController = [[ENRMInputTypingAttributesController alloc] initWithTextView:_textView
                                                                       formatterStyle:_formatterStyle
                                                                           dataSource:self
                                                                          editSession:_editSession];
    _inputEventEmitter = [[ENRMInputEventEmitter alloc] initWithDataSource:self];

    [self setupDetectorPipeline];

    _editPipeline = [[ENRMEditPipeline alloc] initWithFormattingStore:_formattingStore
                                                           blockStore:_blockStore
                                                            formatter:_formatter
                                                     detectorPipeline:_detectorPipeline
                                                                 host:self];
    _blockCoordinator = [[ENRMBlockEditCoordinator alloc] initWithBlockStore:_blockStore];
    _tableCoordinator = [[ENRMTableEditCoordinator alloc] initWithBlockStore:_blockStore host:self];
    _linkCoordinator = [[ENRMLinkCoordinator alloc] initWithFormattingStore:_formattingStore
                                                           autoLinkDetector:_autoLinkDetector];
    _clipboardCoordinator = [[ENRMClipboardCoordinator alloc] initWithFormattingStore:_formattingStore
                                                                           blockStore:_blockStore
                                                               transientRangeProvider:_detectorPipeline];
  }
  return self;
}

- (void)setupDetectorPipeline
{
  _autoLinkDetector = [[ENRMAutoLinkDetector alloc] initWithTextStorage:_textView.textStorage
                                                        formattingStore:_formattingStore
                                                                  style:_formatterStyle];

  __weak EnrichedMarkdownTextInput *weakSelf = self;
  _autoLinkDetector.onLinkDetected = ^(NSString *text, NSString *url, NSRange range) {
    EnrichedMarkdownTextInput *strongSelf = weakSelf;
    if (strongSelf == nil) {
      return;
    }
    [strongSelf->_inputEventEmitter emitOnLinkDetectedWithText:text url:url range:range];
  };

  _detectorPipeline = [[ENRMDetectorPipeline alloc] init];
  [_detectorPipeline addDetector:_autoLinkDetector];
}

- (void)setupTextView
{
#if !TARGET_OS_OSX
  _layoutManager = [[ENRMInputLayoutManager alloc] init];
  _layoutManager.usesFontLeading = ENRMLayoutManagerUsesFontLeading;
  NSTextContainer *textContainer = [[NSTextContainer alloc] initWithSize:CGSizeMake(0, CGFLOAT_MAX)];
  textContainer.widthTracksTextView = YES;
  [_layoutManager addTextContainer:textContainer];

  NSTextStorage *textStorage = [[NSTextStorage alloc] init];
  [textStorage addLayoutManager:_layoutManager];

  ENRMInputTextView *inputTextView = [[ENRMInputTextView alloc] initWithFrame:CGRectZero textContainer:textContainer];
#else
  ENRMInputTextView *inputTextView = [[ENRMInputTextView alloc] initWithFrame:CGRectZero];
  _layoutManager = [[ENRMInputLayoutManager alloc] init];
  _layoutManager.usesFontLeading = ENRMLayoutManagerUsesFontLeading;
  [inputTextView.textContainer replaceLayoutManager:_layoutManager];
#endif
  inputTextView.markdownTextInput = self;
  _textView = inputTextView;
  objc_setAssociatedObject(_textView.textContainer, kTextViewKey, _textView, OBJC_ASSOCIATION_ASSIGN);
  ENRMConfigureMarkdownTextInputTextView(_textView);
#if !TARGET_OS_OSX
  _textView.adjustsFontForContentSizeCategory = YES;
  _textView.delegate = self;
  _proseAutocapitalizationType = _textView.autocapitalizationType;
  UITapGestureRecognizer *checkboxTap =
      [[ENRMCheckboxTapGestureRecognizer alloc] initWithTarget:self action:@selector(handleCheckboxTap:)];
  checkboxTap.delegate = self;
  [_textView addGestureRecognizer:checkboxTap];
#else
  _textView.textInputDelegate = self;
#endif

#if !TARGET_OS_OSX
  self.contentView = _textView;
#else
  _textView.selectable = YES;

  _scrollView = [[NSScrollView alloc] initWithFrame:CGRectZero];
  _scrollView.backgroundColor = [RCTUIColor clearColor];
  _scrollView.drawsBackground = NO;
  _scrollView.borderType = NSNoBorder;
  _scrollView.hasHorizontalRuler = NO;
  _scrollView.hasVerticalRuler = NO;
  _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

  _textView.verticallyResizable = YES;
  _textView.horizontallyResizable = YES;
  _textView.textContainer.containerSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
  _textView.textContainer.widthTracksTextView = YES;

  _scrollView.documentView = _textView;
  self.contentView = _scrollView;
#endif

  _placeholderLabel = ENRMCreatePlaceholderLabel(_textView, _formatterStyle.baseFont);
#if !TARGET_OS_OSX
  _placeholderLabel.adjustsFontForContentSizeCategory = YES;
  _placeholderLabel.accessibilityElementsHidden = YES;
  _placeholderLabel.isAccessibilityElement = NO;
#endif

  [self resetBaseTypingAttributes];
}

#if !TARGET_OS_OSX
#pragma mark - Accessibility

// The custom TextKit 1 stack leaves the inner UITextView invisible to VoiceOver, so
// the host vends the content itself as one readable element.
- (BOOL)isAccessibilityElement
{
  return YES;
}

- (NSString *)accessibilityValue
{
  NSString *text = ENRMGetPlainText(_textView);
  if (text.length > 0) {
    return [_clipboardCoordinator plainTextWithImageAltsInRange:NSMakeRange(0, text.length) ofText:text];
  }
  if (_placeholderLabel.text.length > 0) {
    return _placeholderLabel.text;
  }
  return [super accessibilityValue];
}

- (BOOL)accessibilityActivate
{
  ENRMFocusTextView(_textView);
  [super accessibilityActivate];
  return YES;
}
#endif

#pragma mark - State

- (void)updateState:(const facebook::react::State::Shared &)state
           oldState:(const facebook::react::State::Shared &)oldState
{
  _state = std::static_pointer_cast<const EnrichedMarkdownTextInputShadowNode::ConcreteState>(state);

  if (oldState == nullptr) {
    [self requestHeightUpdate];
  }
}

- (void)requestHeightUpdate
{
  ENRMRequestHeightUpdate<EnrichedMarkdownTextInputState>(_state, _heightUpdateCounter, self);
}

/// Yoga-resolved direction inherited from any ancestor `direction` style.
/// In FirstStrong mode this feeds the neutral-paragraph fallback, so a change
/// requires re-resolving per-paragraph directions over the current text.
- (void)updateLayoutMetrics:(const LayoutMetrics &)layoutMetrics
           oldLayoutMetrics:(const LayoutMetrics &)oldLayoutMetrics
{
  [super updateLayoutMetrics:layoutMetrics oldLayoutMetrics:oldLayoutMetrics];

  // When the committed height doesn't match the last measure, Yoga sized the
  // view on its own (a fixed or stretched height) and won't measure again until
  // the style or constraints change, so that height is the limit.
  CGFloat contentHeight = layoutMetrics.getContentFrame().size.height;
  BOOL sizedByMeasure = fabs(contentHeight - _measuredHeight) <= 1.0 / RCTScreenScale();
  _laidOutHeight = sizedByMeasure ? NAN : contentHeight;

  NSWritingDirection resolved = _formatterStyle.layoutDirection;
  if (layoutMetrics.layoutDirection == LayoutDirection::RightToLeft) {
    resolved = NSWritingDirectionRightToLeft;
  } else if (layoutMetrics.layoutDirection == LayoutDirection::LeftToRight) {
    resolved = NSWritingDirectionLeftToRight;
  }

  if (resolved != _formatterStyle.layoutDirection) {
    _formatterStyle.layoutDirection = resolved;
    if (_formatterStyle.writingDirectionMode == ENRMWritingDirectionModeFirstStrong &&
        _textView.textStorage.length > 0) {
      [self applyFormatting];
    }
  }
}

#pragma mark - Measurement

- (void)didMeasureWithMaxHeight:(CGFloat)maxHeight measuredHeight:(CGFloat)measuredHeight
{
  // A new measured height means Yoga is sizing the view to its text again, so
  // an older laid-out height no longer applies.
  if (measuredHeight != _measuredHeight) {
    _laidOutHeight = NAN;
  }
  _measureMaxHeight = maxHeight;
  _measuredHeight = measuredHeight;
}

- (CGFloat)maxContentHeight
{
  return isnan(_laidOutHeight) ? _measureMaxHeight : _laidOutHeight;
}

- (CGSize)measureSize:(CGFloat)maxWidth
{
  NSMutableAttributedString *measuredText =
      [[NSMutableAttributedString alloc] initWithAttributedString:ENRMGetAttributedText(_textView)];

  // Empty input should still be the height of a single line.
  // Use typingAttributes so the measurement matches the actual configured font.
  if (measuredText.length == 0) {
    [measuredText appendAttributedString:[[NSAttributedString alloc] initWithString:@"I"
                                                                         attributes:_textView.typingAttributes]];
  }

  if (_textView.textStorage.length > 0 && maxWidth != _tableLayoutWidth && [_tableCoordinator rowCount] > 0) {
    NSTextStorage *tablesAtWidth = [[NSTextStorage alloc] initWithAttributedString:measuredText];
    [ENRMInputTableLayout applyToTextStorage:tablesAtWidth
                                 blockRanges:_blockStore.allRanges
                                       style:_formatterStyle
                                       scope:NSMakeRange(0, tablesAtWidth.length)
                              availableWidth:maxWidth];
    measuredText = tablesAtWidth;
  }

  // Same TextKit path as the read-only view, with font leading off. The extra
  // line fragment after a trailing newline is kept so that blank line counts
  // toward the height, as in RN TextInput.
  StyleConfig *config = [[StyleConfig alloc] init];
  CGSize size = ENRMMeasureAttributedTextViewFree(measuredText, maxWidth, config, NO, 0, RCTScreenScale(), 0,
                                                  NSLineBreakByWordWrapping, NO, _textView.layoutManager.delegate);
  CGFloat codeBlockInsets = 2 * _formatterStyle.codeBlockInset * [_blockCoordinator codeRunCount];
  CGFloat admonitionHeaders = _formatterStyle.admonitionHeaderHeight * [_blockCoordinator admonitionCount];
  return CGSizeMake(maxWidth, size.height + codeBlockInsets + admonitionHeaders + [self tableRowInsets]);
}

- (CGFloat)tableRowInsets
{
  NSUInteger rows = [_tableCoordinator rowCount];
  if (rows == 0) {
    return 0;
  }
  return [ENRMInputTableLayout verticalInsetsForRows:rows tables:[_tableCoordinator tableCount] style:_formatterStyle];
}

#pragma mark - Props

- (void)updateProps:(Props::Shared const &)props oldProps:(Props::Shared const &)oldProps
{
  const auto &oldViewProps = *std::static_pointer_cast<EnrichedMarkdownTextInputProps const>(_props);
  const auto &newViewProps = *std::static_pointer_cast<EnrichedMarkdownTextInputProps const>(props);

  if (newViewProps.editable != oldViewProps.editable) {
    _textView.editable = newViewProps.editable;
  }

  // Copied unconditionally: the generated struct only has `operator==` under
  // RN_SERIALIZABLE_STATE, and three BOOLs are cheaper than the comparison.
  _markdownShortcutsConfig = (ENRMMarkdownShortcutsConfig){
      .heading = newViewProps.markdownShortcuts.heading,
      .unorderedList = newViewProps.markdownShortcuts.unorderedList,
      .orderedList = newViewProps.markdownShortcuts.orderedList,
      .blockquote = newViewProps.markdownShortcuts.blockquote,
      .codeBlock = newViewProps.markdownShortcuts.codeBlock,
      .taskList = newViewProps.markdownShortcuts.taskList,
      .admonition = newViewProps.markdownShortcuts.admonition,
  };

#if !TARGET_OS_OSX
  if (newViewProps.scrollEnabled != oldViewProps.scrollEnabled) {
    _textView.scrollEnabled = newViewProps.scrollEnabled;
  }

  if (newViewProps.autoCapitalize != oldViewProps.autoCapitalize) {
    NSString *value = [NSString stringWithUTF8String:newViewProps.autoCapitalize.c_str()];
    _proseAutocapitalizationType = ENRMAutocapitalizationTypeFromString(value);
    if (!_keyboardOnCodeLine) {
      _textView.autocapitalizationType = _proseAutocapitalizationType;
      if ([_textView isFirstResponder]) {
        [_textView resignFirstResponder];
        [_textView becomeFirstResponder];
      }
    }
  }

  if (newViewProps.multiline != oldViewProps.multiline) {
    _textView.textContainer.maximumNumberOfLines = newViewProps.multiline ? 0 : 1;
    _textView.textContainer.lineBreakMode =
        newViewProps.multiline ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
  }
#endif

  if (newViewProps.placeholder != oldViewProps.placeholder) {
    _placeholderText = [NSString stringWithUTF8String:newViewProps.placeholder.c_str()];
    [self updatePlaceholderText];
  }

  if (newViewProps.placeholderTextColor != oldViewProps.placeholderTextColor) {
    if (isColorMeaningful(newViewProps.placeholderTextColor)) {
      _placeholderLabel.textColor = RCTUIColorFromSharedColor(newViewProps.placeholderTextColor);
      [self updatePlaceholderText];
    }
  }

  if (newViewProps.cursorColor != oldViewProps.cursorColor) {
    if (isColorMeaningful(newViewProps.cursorColor)) {
      ENRMSetCursorColor(_textView, RCTUIColorFromSharedColor(newViewProps.cursorColor));
    }
  }

  if (newViewProps.selectionColor != oldViewProps.selectionColor) {
    ENRMApplySelectionColor(_textView, newViewProps.selectionColor);
  }

  _inputEventEmitter.emitMarkdown = newViewProps.isOnChangeMarkdownSet;

  {
    auto configFromProp = [](const auto &prop) {
      return [[ENRMLinkRegexConfig alloc] initWithPattern:[NSString stringWithUTF8String:prop.pattern.c_str()]
                                          caseInsensitive:prop.caseInsensitive
                                                   dotAll:prop.dotAll
                                               isDisabled:prop.isDisabled
                                                isDefault:prop.isDefault];
    };
    ENRMLinkRegexConfig *oldRegexConfig = configFromProp(oldViewProps.linkRegex);
    ENRMLinkRegexConfig *newRegexConfig = configFromProp(newViewProps.linkRegex);
    if (![newRegexConfig isEqualToConfig:oldRegexConfig]) {
      [_autoLinkDetector setRegexConfig:newRegexConfig];
    }
  }

  if (ENRMContextMenuItemsChanged(oldViewProps.contextMenuItems, newViewProps.contextMenuItems)) {
    _contextMenuItemTexts = ENRMContextMenuTextsFromItems(newViewProps.contextMenuItems);
    _contextMenuItemIcons = ENRMContextMenuIconsFromItems(newViewProps.contextMenuItems);
  }

  // Coalesce against `initWithUTF8String:` returning nil on malformed UTF-8 —
  // UIMenu / UIAction / NSMenuItem titles are _Nonnull and would crash.
  _inputSelectionMenuFormatLabel =
      [[NSString alloc] initWithUTF8String:newViewProps.selectionMenuConfig.formatLabel.c_str()] ?: @"";
  _inputSelectionMenuCopyAsMarkdownLabel =
      [[NSString alloc] initWithUTF8String:newViewProps.selectionMenuConfig.copyAsMarkdownLabel.c_str()] ?: @"";
  _inputSelectionMenuConfig = (ENRMInputSelectionMenuConfig){
      .format = newViewProps.selectionMenuConfig.format,
      .formatLabel = _inputSelectionMenuFormatLabel,
      .copyAsMarkdown = newViewProps.selectionMenuConfig.copyAsMarkdown,
      .copyAsMarkdownLabel = _inputSelectionMenuCopyAsMarkdownLabel,
  };

  _formatMenuBoldLabel = [[NSString alloc] initWithUTF8String:newViewProps.formatMenuConfig.boldLabel.c_str()] ?: @"";
  _formatMenuItalicLabel =
      [[NSString alloc] initWithUTF8String:newViewProps.formatMenuConfig.italicLabel.c_str()] ?: @"";
  _formatMenuUnderlineLabel =
      [[NSString alloc] initWithUTF8String:newViewProps.formatMenuConfig.underlineLabel.c_str()] ?: @"";
  _formatMenuStrikethroughLabel =
      [[NSString alloc] initWithUTF8String:newViewProps.formatMenuConfig.strikethroughLabel.c_str()] ?: @"";
  _formatMenuSpoilerLabel =
      [[NSString alloc] initWithUTF8String:newViewProps.formatMenuConfig.spoilerLabel.c_str()] ?: @"";
  _formatMenuLinkLabel = [[NSString alloc] initWithUTF8String:newViewProps.formatMenuConfig.linkLabel.c_str()] ?: @"";
  _formatMenuConfig = (ENRMFormatMenuConfig){
      .bold = newViewProps.formatMenuConfig.bold,
      .boldLabel = _formatMenuBoldLabel,
      .italic = newViewProps.formatMenuConfig.italic,
      .italicLabel = _formatMenuItalicLabel,
      .underline = newViewProps.formatMenuConfig.underline,
      .underlineLabel = _formatMenuUnderlineLabel,
      .strikethrough = newViewProps.formatMenuConfig.strikethrough,
      .strikethroughLabel = _formatMenuStrikethroughLabel,
      .spoiler = newViewProps.formatMenuConfig.spoiler,
      .spoilerLabel = _formatMenuSpoilerLabel,
      .link = newViewProps.formatMenuConfig.link,
      .linkLabel = _formatMenuLinkLabel,
  };

  if (newViewProps.mentionIndicators != oldViewProps.mentionIndicators) {
    NSMutableArray<NSString *> *indicators = [NSMutableArray array];
    for (const auto &indicator : newViewProps.mentionIndicators) {
      NSString *value = [NSString stringWithUTF8String:indicator.c_str()];
      if (value.length > 0) {
        [indicators addObject:value];
      }
    }
    [self dispatchMentionEvents:[_mentionCoordinator setIndicators:indicators]];
    [self dispatchMentionUpdate];
  }

  BOOL styleChanged = applyInputStyleProps(_formatterStyle, newViewProps, oldViewProps);

  BOOL writingDirectionChanged = NO;
  if (newViewProps.writingDirection != oldViewProps.writingDirection) {
    NSString *value = [[NSString alloc] initWithUTF8String:newViewProps.writingDirection.c_str()];
    _formatterStyle.writingDirectionMode = ENRMResolveWritingDirectionMode(value);
    writingDirectionChanged = YES;
  }

  if (newViewProps.defaultValue != oldViewProps.defaultValue) {
    if (!newViewProps.defaultValue.empty() && oldViewProps.defaultValue.empty()) {
      NSString *markdown = [NSString stringWithUTF8String:newViewProps.defaultValue.c_str()];
      [self importMarkdown:markdown];
    }
  }

  if (styleChanged) {
    [self updatePlaceholderText];

    [self resetTypingAttributesForCursorBlock];
    [self applyFormatting];
    [self updateEmptyBulletMarker];
    [self requestHeightUpdate];
  } else if (writingDirectionChanged && _textView.textStorage.length > 0) {
    [self applyFormatting];
  }

  [super updateProps:props oldProps:oldProps];
}

#pragma mark - Relayout

- (void)scheduleRelayoutIfNeeded
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_performRelayout) object:nil];
  [self performSelector:@selector(_performRelayout) withObject:nil afterDelay:0];
}

- (void)_performRelayout
{
  if (!_textView) {
    return;
  }

  NSUInteger textLength = _textView.textStorage.length;
  if (textLength == 0) {
    return;
  }

  if ([_tableCoordinator rowCount] > 0 && _tableLayoutWidth != [ENRMInputFormatter tableWidthForTextView:_textView]) {
    [self applyFormatting];
  }

  NSRange wholeRange = NSMakeRange(0, textLength);
  [_textView.layoutManager invalidateLayoutForCharacterRange:wholeRange actualCharacterRange:NULL];
  [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  [_textView.layoutManager invalidateDisplayForCharacterRange:wholeRange];

  CGSize measuredSize = [self measureSize:_textView.frame.size.width];
  CGSize currentSize = _textView.contentSize;
  BOOL sizeChanged =
      fabs(currentSize.width - measuredSize.width) > 0.5 || fabs(currentSize.height - measuredSize.height) > 0.5;
  if (sizeChanged) {
    ENRMSetContentSize(_textView, measuredSize);
  }
  [self updateEmptyBulletMarker];
}

#pragma mark - Window attachment

- (void)didMoveToWindow
{
  [super didMoveToWindow];

  if (self.window) {
    // Don't override the contentView frame set by RCTViewComponentView.
    ENRMRefreshTextViewLayout(_textView);

    [self applyFormatting];
    [self updatePlaceholderVisibility];
    [self requestHeightUpdate];

    const auto &viewProps = *std::static_pointer_cast<EnrichedMarkdownTextInputProps const>(_props);
    if (viewProps.autoFocus) {
      ENRMFocusTextView(_textView);
    }
  }
}

#if TARGET_OS_OSX

#pragma mark - macOS responder chain

- (BOOL)acceptsFirstResponder
{
  return _textView.acceptsFirstResponder;
}

- (BOOL)becomeFirstResponder
{
  return [self.window makeFirstResponder:_textView];
}

- (BOOL)needsPanelToBecomeKey
{
  return YES;
}

- (BOOL)mouseDownCanMoveWindow
{
  return NO;
}

- (void)mouseDown:(NSEvent *)event
{
  [self.window makeFirstResponder:_textView];
  [_textView mouseDown:event];
}

#endif

#if !TARGET_OS_OSX

#pragma mark - Hit testing

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event
{
  UIView *hitView = [super hitTest:point withEvent:event];
  return hitView == self ? _textView : hitView;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch
{
  return [self taskItemWithCheckboxAtPoint:[touch locationInView:_textView]] != nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
  if (![otherGestureRecognizer.view isDescendantOfView:_textView]) {
    return NO;
  }
  if ([otherGestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]]) {
    return ((UILongPressGestureRecognizer *)otherGestureRecognizer).minimumPressDuration < kENRMCaretGrabMaxDelay;
  }
  return [otherGestureRecognizer isKindOfClass:[UITapGestureRecognizer class]];
}

- (void)handleCheckboxTap:(UITapGestureRecognizer *)recognizer
{
  CGPoint point = [recognizer locationInView:_textView];
  [(ENRMInputTextView *)_textView performKeepingScrollPosition:^{ [self toggleTaskItemCheckboxAtPoint:point]; }];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
  [super traitCollectionDidChange:previousTraitCollection];

  if (previousTraitCollection.preferredContentSizeCategory != self.traitCollection.preferredContentSizeCategory) {
    [_formatterStyle invalidateFontCache];

    [self resetTypingAttributesForCursorBlock];

    [self updatePlaceholderText];

    [self applyFormatting];
    [self requestHeightUpdate];
  }
  if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
    [self updateTrailingCodeBlock];
  }
}
#endif

#pragma mark - ENRMEditPipelineHost

- (NSString *)plainText
{
  return ENRMGetPlainText(_textView);
}

- (NSTextStorage *)textStorage
{
  return _textView.textStorage;
}

#pragma mark - Placeholder

/// Lays the placeholder out like a body paragraph: base font, and the body line
/// height with the same baseline centering the formatter applies to typed text.
- (void)updatePlaceholderText
{
  NSMutableDictionary *attrs = [@{
    NSFontAttributeName : _formatterStyle.baseFont,
    NSForegroundColorAttributeName : _placeholderLabel.textColor,
  } mutableCopy];
  if (_formatterStyle.baseLineHeight > 0) {
    attrs[NSParagraphStyleAttributeName] = ENRMInputParagraphStyleWithLineHeight(_formatterStyle, nil);
  }
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:_placeholderText ?: @""
                                                                           attributes:attrs];
  NSRange fullRange = NSMakeRange(0, text.length);
  CGFloat baselineOffset = calculateBaselineOffset(text, fullRange);
  if (baselineOffset > 0) {
    [text addAttribute:NSBaselineOffsetAttributeName value:@(baselineOffset) range:fullRange];
  }
  ENRMSetPlaceholderAttributedText(_placeholderLabel, text);
}

- (void)updatePlaceholderVisibility
{
  // Hide the placeholder once there's any content OR any block has been started
  // (e.g. an empty bullet/heading line with only a zero-length anchor): the block
  // marker or indent would otherwise overlap the placeholder text.
  BOOL hasText = ENRMGetPlainText(_textView).length > 0;
  BOOL hasBlock = _blockStore.allRanges.count > 0;
  _placeholderLabel.hidden = hasText || hasBlock;
}

#pragma mark - Markdown import

- (void)importMarkdown:(NSString *)markdown
{
  ENRMInputParser *parser = [[ENRMInputParser alloc] init];
  ENRMParseResult *parsed = [parser parseToPlainTextAndRanges:markdown];

  [self clearActiveMention:nil];
  [_editSession enterPhase:ENRMEditPhaseImporting];

  [_editSession enterPhase:ENRMEditPhaseFormatting];
  // UITextView stamps typingAttributes (including list headIndent from the
  // previous cursor) onto all text set via .text. Reset before import so
  // setValue does not indent non-list lines with the old list depth.
  [self resetBaseTypingAttributes];
  ENRMSetPlainText(_textView, parsed.plainText);
  [_editSession enterPhase:ENRMEditPhaseImporting];

  [_formattingStore setRanges:parsed.formattingRanges];
  [_blockStore setRanges:parsed.blockRanges];
  _lastTextLength = parsed.plainText.length;
  _lastSelectedRange = _textView.selectedRange;

  [_editSession exitPhase];
  [self applyFormatting];
  [self updatePlaceholderVisibility];
  [self updateEmptyBulletMarker];

  if (parsed.plainText.length == 0) {
    [self resetTypingAttributesForCursorBlock];
  }
}

- (void)replaceTextInRange:(NSRange)selection
                  withText:(NSString *)text
          formattingRanges:(NSArray<ENRMFormattingRange *> *)ranges
               blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges
{
  ENRMTableReplacement *replacement = [_tableCoordinator replacementForRange:selection
                                                                        text:text
                                                                 blockRanges:blockRanges];
  NSUInteger editLocation = replacement != nil ? replacement.insertionStart : selection.location;
  NSUInteger tableCaret = NSNotFound;

  if (replacement != nil) {
    tableCaret = [_tableCoordinator performReplacement:replacement].caret;
  } else {
    [self replaceTableTextInRange:selection withText:text];
    NSString *plainText = ENRMGetPlainText(_textView);
    for (ENRMBlockRange *block in blockRanges) {
      NSRange shifted = NSMakeRange(block.range.location + editLocation, block.range.length);
      [_blockStore setBlock:block forParagraphRange:shifted inText:plainText];
    }
    if (blockRanges.count > 0) {
      [_blockStore normalizeToLineBoundsInText:plainText];
    }
  }

  for (ENRMFormattingRange *range in ranges) {
    NSRange shifted = NSMakeRange(range.range.location + editLocation, range.range.length);
    [_formattingStore addRange:[range rangeMovedTo:shifted]];
  }

  NSString *plainText = ENRMGetPlainText(_textView);
  _lastTextLength = plainText.length;
  _lastSelectedRange = _textView.selectedRange;

  [self applyFormatting];

  [_detectorPipeline processTextChange:plainText modificationRange:NSMakeRange(editLocation, text.length)];

  if (tableCaret != NSNotFound) {
    [self moveCaretTo:tableCaret];
    [_typingController syncWithCursorBlock];
    [self updateEmptyBulletMarker];
  }
  [self updatePlaceholderVisibility];
  [_inputEventEmitter emitOnChangeText];
  [_inputEventEmitter emitOnChangeSelection];
  [_inputEventEmitter emitFormattingChanged];
  [self requestHeightUpdate];
  [self scheduleRelayoutIfNeeded];
  [self updateEmptyBulletMarker];
}

- (void)replaceTextInRange:(NSRange)selection
                  withText:(NSString *)text
          formattingRanges:(NSArray<ENRMFormattingRange *> *)ranges
{
  [self replaceTextInRange:selection withText:text formattingRanges:ranges blockRanges:@[]];
}

- (void)moveCaretTo:(NSUInteger)caret
{
  NSRange target = NSMakeRange(MIN(caret, ENRMGetPlainText(_textView).length), 0);
  if (NSEqualRanges(_textView.selectedRange, target)) {
    return;
  }
  _textView.selectedRange = target;
  if (NSEqualRanges(_lastSelectedRange, target)) {
    return;
  }
#if !TARGET_OS_OSX
  [self textViewDidChangeSelection:_textView];
#else
  [self textInputDidChangeSelection];
#endif
}

- (void)replaceSelectedTextWith:(NSString *)text formattingRanges:(NSArray<ENRMFormattingRange *> *)ranges
{
  [self replaceTextInRange:_textView.selectedRange withText:text formattingRanges:ranges];
}

/// Insertion is literal: the string's characters land at the cursor exactly as
/// given. Markdown parsing consumes leading and trailing newlines as block
/// structure, so they are split off before the parse and re-attached verbatim;
/// without this, inserting "\n- item\n" mid-paragraph would merge the list line
/// with the surrounding text. Callers decide separation by including (or
/// omitting) newlines in the string.
- (void)pasteMarkdown:(NSString *)markdown
{
  if ([self selectionStartsOnCodeLine]) {
    [self insertCodeText:markdown];
    return;
  }
  NSUInteger lead = 0;
  while (lead < markdown.length && [markdown characterAtIndex:lead] == '\n') {
    lead++;
  }
  NSUInteger trail = 0;
  while (lead + trail < markdown.length && [markdown characterAtIndex:markdown.length - 1 - trail] == '\n') {
    trail++;
  }
  NSString *core = [markdown substringWithRange:NSMakeRange(lead, markdown.length - lead - trail)];

  ENRMInputParser *parser = [[ENRMInputParser alloc] init];
  ENRMParseResult *parsed = [parser parseToPlainTextAndRanges:core];

  NSUInteger location = _textView.selectedRange.location;
  BOOL startsLine =
      lead > 0 || [ENRMGetPlainText(_textView) paragraphRangeForRange:NSMakeRange(location, 0)].location == location;
  NSMutableArray<ENRMBlockRange *> *parsedBlocks = [NSMutableArray arrayWithCapacity:parsed.blockRanges.count];
  for (ENRMBlockRange *block in parsed.blockRanges) {
    if (startsLine || block.range.location > 0 || block.type == ENRMInputBlockTypeTableRow) {
      [parsedBlocks addObject:block];
    }
  }

  if (lead == 0 && trail == 0) {
    [self insertParsedText:parsed.plainText formattingRanges:parsed.formattingRanges blockRanges:parsedBlocks];
    return;
  }

  NSString *prefix = [@"" stringByPaddingToLength:lead withString:@"\n" startingAtIndex:0];
  NSString *suffix = [@"" stringByPaddingToLength:trail withString:@"\n" startingAtIndex:0];
  NSString *plainText = [NSString stringWithFormat:@"%@%@%@", prefix, parsed.plainText, suffix];

  NSMutableArray<ENRMFormattingRange *> *formattingRanges =
      [NSMutableArray arrayWithCapacity:parsed.formattingRanges.count];
  for (ENRMFormattingRange *range in parsed.formattingRanges) {
    NSRange shifted = NSMakeRange(range.range.location + lead, range.range.length);
    [formattingRanges addObject:[range rangeMovedTo:shifted]];
  }
  NSMutableArray<ENRMBlockRange *> *blockRanges = [NSMutableArray arrayWithCapacity:parsedBlocks.count];
  for (ENRMBlockRange *block in parsedBlocks) {
    ENRMBlockRange *moved = [block copy];
    moved.range = NSMakeRange(block.range.location + lead, block.range.length);
    [blockRanges addObject:moved];
  }
  [self insertParsedText:plainText formattingRanges:formattingRanges blockRanges:blockRanges];
}

- (void)insertParsedText:(NSString *)text
        formattingRanges:(NSArray<ENRMFormattingRange *> *)formattingRanges
             blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges
{
  [self replaceTextInRange:_textView.selectedRange
                  withText:text
          formattingRanges:formattingRanges
               blockRanges:blockRanges];
}

- (BOOL)selectionStartsOnCodeLine
{
  return [_blockCoordinator isCodeLineAtPosition:_textView.selectedRange.location inText:ENRMGetPlainText(_textView)];
}

- (void)insertCodeText:(NSString *)text
{
  NSString *lines = [[text stringByReplacingOccurrencesOfString:@"\r\n"
                                                     withString:@"\n"] stringByReplacingOccurrencesOfString:@"\r"
                                                                                                 withString:@"\n"];
  NSString *language = [self blockForCursorParagraph].language;
  NSMutableArray<ENRMBlockRange *> *blockRanges = [NSMutableArray array];
  NSUInteger lineStart = 0;
  for (NSString *line in [lines componentsSeparatedByString:@"\n"]) {
    ENRMBlockRange *block = [ENRMBlockRange rangeWithType:ENRMInputBlockTypeCodeBlock
                                                    range:NSMakeRange(lineStart, line.length)];
    block.language = language;
    [blockRanges addObject:block];
    lineStart += line.length + 1;
  }
  [self replaceTextInRange:_textView.selectedRange withText:lines formattingRanges:@[] blockRanges:blockRanges];
  [_typingController syncWithCursorBlock];
}

#pragma mark - Formatting

- (void)resetBaseTypingAttributes
{
  NSMutableDictionary *attrs = [@{
    NSFontAttributeName : _formatterStyle.baseFont,
    NSForegroundColorAttributeName : _formatterStyle.baseTextColor,
  } mutableCopy];
  if (_formatterStyle.baseLineHeight > 0) {
    attrs[NSParagraphStyleAttributeName] = ENRMInputParagraphStyleWithLineHeight(_formatterStyle, nil);
  }
  ENRMSetDefaultTypingAttributes(_textView, attrs);
}

- (void)resetTypingAttributesForCursorBlock
{
  [self resetBaseTypingAttributes];
  if (ENRMBlockTypePersistsWhenEmpty([self blockForCursorParagraph].type)) {
    [_typingController syncWithCursorBlock];
  }
}

- (void)applyFormatting
{
  [self applyFormattingScopedToRange:NSMakeRange(0, ENRMGetPlainText(_textView).length)];
}

/// Per-keystroke variant: re-applies inline and block attributes only on the
/// line(s) touched by the edit, mirroring Android's applyFormattingScopedToEdit.
- (void)applyFormattingScopedToEditAtLocation:(NSUInteger)editLocation insertedLength:(NSUInteger)insertedLength
{
  NSString *plainText = ENRMGetPlainText(_textView);
  NSUInteger textLength = plainText.length;
  if (textLength == 0) {
    [self applyFormatting];
    return;
  }

  NSUInteger rawStart = MIN(editLocation, textLength);
  NSUInteger rawEnd = MIN(editLocation + insertedLength, textLength);
  rawEnd = MAX(rawEnd, rawStart);
  NSRange scope = [plainText lineRangeForRange:NSMakeRange(rawStart, rawEnd - rawStart)];
  [self applyFormattingScopedToRange:scope];
}

/// Newline variant: a newline can only restructure the paragraph it lands in and
/// blocks below it, never content above. Scoping from the edit's paragraph start
/// to the end of the text leaves paragraphs above untouched (issue #739). A
/// backspace-merge is covered because editLocation lands at the merge point,
/// whose paragraph range extends back over the joined previous line.
- (void)applyFormattingScopedFromParagraphAtLocation:(NSUInteger)editLocation
{
  NSString *plainText = ENRMGetPlainText(_textView);
  NSUInteger textLength = plainText.length;
  if (textLength == 0) {
    [self applyFormatting];
    return;
  }

  NSUInteger location = MIN(editLocation, textLength);
  NSRange paragraph = [plainText paragraphRangeForRange:NSMakeRange(location, 0)];
  NSRange scope = NSMakeRange(paragraph.location, textLength - paragraph.location);
  [self applyFormattingScopedToRange:scope];
}

- (void)applyFormattingScopedToRange:(NSRange)scope
{
  if (_editSession.shouldSuppressFormatting || _editSession.isComposing) {
    _tableLayoutWidth = NAN;
    return;
  }
  [_editSession enterPhase:ENRMEditPhaseFormatting];

  NSRange savedSelection = _textView.selectedRange;

  CGFloat tableWidth = [ENRMInputFormatter tableWidthForTextView:_textView];
  if (scope.location == 0 && NSMaxRange(scope) >= ENRMGetPlainText(_textView).length) {
    _tableLayoutWidth = tableWidth;
  } else if (tableWidth != _tableLayoutWidth) {
    _tableLayoutWidth = NAN;
  }

  scope = [self scopeIncludingAdjacentCodeLines:scope];
  [self removeInlineStylesFromCodeLinesInRange:scope];

  [_formatter applyFormattingRanges:_formattingStore.allRanges
                         toTextView:_textView
                              style:_formatterStyle
                      scopedToRange:scope];
  [_formatter applyBlockRanges:_blockStore.allRanges toTextView:_textView style:_formatterStyle scopedToRange:scope];
  [_detectorPipeline refreshAllStyling];
  [self applyWritingDirection];

  NSUInteger textLen = ENRMGetPlainText(_textView).length;
  if (savedSelection.location + savedSelection.length <= textLen) {
    _textView.selectedRange = savedSelection;
  }

  [_editSession exitPhase];
}

- (NSRange)scopeIncludingAdjacentCodeLines:(NSRange)scope
{
  NSString *text = ENRMGetPlainText(_textView);
  NSUInteger start = MIN(scope.location, text.length);
  NSUInteger end = MIN(NSMaxRange(scope), text.length);
  if ([_blockCoordinator isCodeLineAboveLineAtPosition:start inText:text]) {
    start = [text paragraphRangeForRange:NSMakeRange(start, 0)].location;
    start = [text paragraphRangeForRange:NSMakeRange(start - 1, 0)].location;
  }
  if (end < text.length && [_blockCoordinator isCodeLineAtPosition:end inText:text]) {
    end = NSMaxRange([text paragraphRangeForRange:NSMakeRange(end, 0)]);
  }
  return NSMakeRange(start, end - start);
}

- (void)removeInlineStylesFromCodeLinesInRange:(NSRange)scope
{
  NSTextStorage *storage = _textView.textStorage;
  [storage beginEditing];
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type != ENRMInputBlockTypeCodeBlock || block.range.length == 0 ||
        NSIntersectionRange(block.range, scope).length == 0) {
      continue;
    }
    [_formattingStore removeInlineStylesInRange:block.range];
    [_autoLinkDetector clearAutoLinkInRange:block.range];
  }
  [storage endEditing];
}

- (void)applyWritingDirection
{
  NSTextStorage *textStorage = _textView.textStorage;
  if (textStorage.length == 0) {
    return;
  }
  [textStorage beginEditing];
  ENRMApplyWritingDirectionMode(textStorage, _formatterStyle.writingDirectionMode, _formatterStyle.layoutDirection);
  [textStorage endEditing];
}

#pragma mark - Commands

- (void)focus
{
  ENRMFocusTextView(_textView);
}

- (void)blur
{
  ENRMBlurTextView(_textView);
}

- (void)setValue:(NSString *)markdown
{
  [self importMarkdown:markdown];
  _lastSelectedRange = _textView.selectedRange;
  [_inputEventEmitter emitOnChangeText];
  [_inputEventEmitter emitOnChangeSelection];
  [_inputEventEmitter emitOnChangeState];
  [self requestHeightUpdate];
}

- (void)setSelection:(NSInteger)start end:(NSInteger)end
{
  NSInteger textLen = (NSInteger)ENRMGetPlainText(_textView).length;
  NSInteger clampedStart = MIN(MAX(start, 0), textLen);
  NSInteger clampedEnd = MIN(MAX(end, clampedStart), textLen);
  _textView.selectedRange = NSMakeRange((NSUInteger)clampedStart, (NSUInteger)(clampedEnd - clampedStart));
  [_inputEventEmitter emitOnChangeSelection];
  [_inputEventEmitter emitOnChangeState];
}

- (void)toggleBold
{
  [self toggleInlineStyle:ENRMInputStyleTypeStrong];
}

- (void)toggleItalic
{
  [self toggleInlineStyle:ENRMInputStyleTypeEmphasis];
}

- (void)toggleUnderline
{
  [self toggleInlineStyle:ENRMInputStyleTypeUnderline];
}

- (void)toggleStrikethrough
{
  [self toggleInlineStyle:ENRMInputStyleTypeStrikethrough];
}

- (void)toggleSpoiler
{
  [self toggleInlineStyle:ENRMInputStyleTypeSpoiler];
}

- (void)toggleInlineStyle:(ENRMInputStyleType)styleType
{
  id<ENRMStyleHandler> handler = [_formatter handlerForStyleType:styleType];
  if (!handler) {
    return;
  }
  ENRMStyleMergingConfig *mergingConfig = handler.mergingConfig;

  NSRange selection = _textView.selectedRange;

  NSArray<NSValue *> *styledRanges = [_blockCoordinator rangesOutsideCodeLinesInRange:selection
                                                                               inText:ENRMGetPlainText(_textView)];
  if (styledRanges.count == 0) {
    return;
  }
  NSUInteger firstPosition = styledRanges.firstObject.rangeValue.location;

  if ([_formattingStore isToggleBlocked:styleType
                             atPosition:firstPosition
                         blockingStyles:mergingConfig.blockingStyles]) {
    return;
  }

  BOOL wasActive = selection.length > 0 ? [_formattingStore toggleStyle:styleType
                                                               inRanges:styledRanges
                                                      conflictingStyles:mergingConfig.conflictingStyles]
                                        : [_formattingStore toggleStyle:styleType
                                                                inRange:selection
                                                      conflictingStyles:mergingConfig.conflictingStyles];

  [_typingController togglePendingStyle:styleType wasActive:wasActive hasSelection:(selection.length > 0)];

  [self applyFormatting];
  [_typingController syncWithPendingStyles];
  [_inputEventEmitter emitFormattingChanged];
}

- (void)toggleHeading:(NSInteger)level
{
  if (level < 1 || level > 6) {
    return;
  }
  [self toggleBlockType:ENRMBlockTypeForHeadingLevel(level) level:level];
}

- (NSArray<NSValue *> *)codeLineRangesInRange:(NSRange)range
{
  NSMutableArray<NSValue *> *lines = [NSMutableArray array];
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type == ENRMInputBlockTypeCodeBlock && NSIntersectionRange(block.range, range).length > 0) {
      [lines addObject:[NSValue valueWithRange:block.range]];
    }
  }
  return lines;
}

- (void)detectLinksInLines:(NSArray<NSValue *> *)lines text:(NSString *)text
{
  if (lines.count == 0) {
    return;
  }
  NSTextStorage *storage = _textView.textStorage;
  [storage beginEditing];
  for (NSValue *line in lines) {
    [_detectorPipeline processTextChange:text modificationRange:line.rangeValue];
  }
  [storage endEditing];
}

- (void)toggleBlockType:(ENRMInputBlockType)type level:(NSInteger)level
{
  if ([_tableCoordinator touchesOnlyRowsInRange:_textView.selectedRange]) {
    return;
  }
  NSString *text = ENRMGetPlainText(_textView);
  NSArray<NSValue *> *codeLines = [self codeLineRangesInRange:[text paragraphRangeForRange:_textView.selectedRange]];
  BOOL alreadyActive = [_blockCoordinator toggleBlockType:type
                                                    level:level
                                           selectionRange:_textView.selectedRange
                                                   inText:text];

  if (alreadyActive) {
    // Strip the stored block paragraph style directly: an empty item on the last
    // line has no terminator to carry the block-marker attribute, so the
    // applyFormatting reset below — which is keyed off that marker — cannot reach it.
    NSRange paragraphRange = [text paragraphRangeForRange:_textView.selectedRange];
    NSTextStorage *storage = _textView.textStorage;
    NSRange clamped = NSIntersectionRange(paragraphRange, NSMakeRange(0, storage.length));
    if (clamped.length > 0) {
      [storage beginEditing];
      [storage removeAttribute:NSParagraphStyleAttributeName range:clamped];
      [storage endEditing];
    }
  }

  [self applyFormatting];
  [self detectLinksInLines:codeLines text:text];
  [_typingController syncWithCursorBlock];
  [self updatePlaceholderVisibility];
  if (alreadyActive) {
    [_typingController clearListParagraphStyle];
  }
  [self updateEmptyBulletMarker];
  [_inputEventEmitter emitFormattingChanged];
  [self updateActiveMention];
  [self requestHeightUpdate];
}

- (void)toggleUnorderedList
{
  [self toggleBlockType:ENRMInputBlockTypeUnorderedListItem level:0];
}

- (void)toggleOrderedList
{
  [self toggleBlockType:ENRMInputBlockTypeOrderedListItem level:0];
}

- (void)toggleBlockquote
{
  [self toggleBlockType:ENRMInputBlockTypeBlockquote level:0];
}

- (void)toggleAdmonition:(NSString *)type
{
  [self toggleBlockType:ENRMInputBlockTypeAdmonition level:ENRMInputAdmonitionKindForTypeName(type)];
}

- (void)toggleCodeBlock
{
  [self toggleBlockType:ENRMInputBlockTypeCodeBlock level:0];
}

- (void)setCodeBlockLanguage:(NSString *)language
{
  if ([_blockCoordinator setCodeBlockLanguage:language
                                  inSelection:_textView.selectedRange
                                         text:ENRMGetPlainText(_textView)]) {
    [self applyFormatting];
    [_inputEventEmitter emitFormattingChanged];
  }
}

- (void)toggleTaskList
{
  [self toggleBlockType:ENRMInputBlockTypeTaskListItem level:0];
}

- (void)toggleTaskListItemChecked
{
  NSArray<ENRMBlockRange *> *items = [_blockCoordinator toggleTaskItemsCheckedInSelection:_textView.selectedRange
                                                                                   inText:ENRMGetPlainText(_textView)];
  if (items.count > 0) {
    [self applyCheckedChangeInRange:NSUnionRange(items.firstObject.range, items.lastObject.range)];
  }
}

- (nullable ENRMBlockRange *)taskItemWithCheckboxAtPoint:(CGPoint)point
{
  if (!_textView.editable) {
    return nil;
  }
#if !TARGET_OS_OSX
  CGPoint containerOrigin = CGPointMake(_textView.textContainerInset.left, _textView.textContainerInset.top);
#else
  CGPoint containerOrigin = _textView.textContainerOrigin;
#endif
  CGPoint pointInContainer = CGPointMake(point.x - containerOrigin.x, point.y - containerOrigin.y);
  NSUInteger location = [_layoutManager.listMarkerDrawer taskItemLocationWithCheckboxAtPoint:pointInContainer
                                                                               layoutManager:_layoutManager];
  ENRMBlockRange *block = [_blockStore blockStartingAtLocation:location];
  return block.type == ENRMInputBlockTypeTaskListItem ? block : nil;
}

- (BOOL)toggleTaskItemCheckboxAtPoint:(CGPoint)point
{
  ENRMBlockRange *item = [self taskItemWithCheckboxAtPoint:point];
  if (item == nil) {
    return NO;
  }
  item.checked = !item.checked;
  [self applyCheckedChangeInRange:item.range];
  return YES;
}

- (void)applyCheckedChangeInRange:(NSRange)range
{
  [self applyFormattingScopedToEditAtLocation:range.location insertedLength:range.length];
  [self syncAfterListItemChange];
}

- (void)syncAfterListItemChange
{
  [_typingController syncWithCursorBlock];
  [self updateEmptyBulletMarker];
  [_inputEventEmitter emitFormattingChanged];
}

- (void)indentList
{
  [self changeListDepthBy:1];
}

- (void)outdentList
{
  [self changeListDepthBy:-1];
}

- (void)changeListDepthBy:(NSInteger)delta
{
  if ([_tableCoordinator touchesOnlyRowsInRange:_textView.selectedRange]) {
    return;
  }
  NSString *text = ENRMGetPlainText(_textView);
  ENRMDepthChangeResult result = [_blockCoordinator changeDepthBy:delta
                                                   cursorPosition:_textView.selectedRange.location
                                                   selectionRange:_textView.selectedRange
                                                           inText:text];
  if (result == ENRMDepthChangeResultNoOp) {
    return;
  }
  [self applyFormatting];
  [self syncAfterListItemChange];
}

- (nullable ENRMBlockRange *)listBlockForCursorParagraph
{
  return [self listBlockForParagraphAtPosition:_textView.selectedRange.location];
}

- (nullable ENRMBlockRange *)listBlockForParagraphAtPosition:(NSUInteger)position
{
  return [_blockCoordinator listBlockAtPosition:position inText:_textView.textStorage.string];
}

- (nullable ENRMBlockRange *)blockForParagraphAtPosition:(NSUInteger)position
{
  return [_blockCoordinator blockAtPosition:position inText:_textView.textStorage.string];
}

- (nullable ENRMBlockRange *)blockForCursorParagraph
{
  return [self blockForParagraphAtPosition:_textView.selectedRange.location];
}

- (BOOL)listStateOfType:(ENRMInputBlockType)type forCursorParagraphDepth:(nullable NSInteger *)outDepth
{
  return [_blockCoordinator listStateOfType:type
                                 atPosition:_textView.selectedRange.location
                                     inText:_textView.textStorage.string
                                      depth:outDepth];
}

/// Records the block kind/level of the line being edited before the change, so a
/// Return that continues a list can recover the previous item's depth and an
/// in-line replacement (autocorrect/paste) that wipes the line can heal it.
- (void)capturePreEditBlockForRange:(NSRange)range
{
  ENRMBlockRange *block = [self blockForParagraphAtPosition:range.location];
  _preEditBlockType = block != nil ? block.type : ENRMInputBlockTypeParagraph;
  _preEditBlockLevel = block != nil ? block.level : 0;
}

/// Whether `range` of the current (pre-edit) text contains a line break. Scans
/// only the replaced run, mirroring Android's editTouchedNewline.
- (BOOL)replacedRangeTouchesNewline:(NSRange)range
{
  NSString *text = _textView.textStorage.string;
  if (range.length == 0 || range.location >= text.length) {
    return NO;
  }
  NSRange clamped = NSMakeRange(range.location, MIN(range.length, text.length - range.location));
  return [text rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet] options:0 range:clamped].location !=
         NSNotFound;
}

/// Intercepts Tab on a list item (indent), Return on an empty list item, quote or
/// code line, and Backspace at the start of a list item or quote line. Returns YES
/// when handled, suppressing the default edit.
/// Keyed off the caret's own paragraph (NSMaxRange(range)), not range.location —
/// a backspace at a line start targets the previous line's newline, and using the
/// caret's line lets the next Backspace after leaving the block fall through to a merge.
- (BOOL)handleBlockKeyForReplacementRange:(NSRange)range replacementText:(NSString *)text
{
  NSUInteger caret = NSMaxRange(range);
  if ([text isEqualToString:@"\t"]) {
    if ([self listBlockForParagraphAtPosition:caret] == nil) {
      return NO;
    }
    [self indentList];
    return YES;
  }
  NSRange selection = _textView.selectedRange;
  if ([text isEqualToString:@"\n"]) {
    return range.length == 0 && selection.length == 0 && [self leaveBlockOnEmptyLineAt:caret];
  }
  BOOL isBackspace = text.length == 0 && range.length == 1 && selection.length == 0 && selection.location == caret;
  return isBackspace && [self leaveBlockAtLineStart:caret];
}

- (BOOL)leaveBlockOnEmptyLineAt:(NSUInteger)caret
{
  ENRMBlockRange *block = [self blockForParagraphAtPosition:caret];
  if (block == nil || !ENRMBlockTypeIsIndented(block.type)) {
    return NO;
  }
  NSString *text = ENRMGetPlainText(_textView);
  NSRange paragraph = [text paragraphRangeForRange:NSMakeRange(caret, 0)];
  if (paragraph.length > 0 && ![[text substringWithRange:paragraph] isEqualToString:@"\n"]) {
    return NO;
  }
  if (block.type == ENRMInputBlockTypeCodeBlock && paragraph.length > 0 &&
      [_blockCoordinator isCodeLineAtPosition:NSMaxRange(paragraph) inText:text]) {
    return NO;
  }
  [self toggleBlockType:block.type level:block.level];
  return YES;
}

- (BOOL)canLeaveBlockAtLineStart:(NSUInteger)caret
{
  ENRMBlockRange *block = [self blockForParagraphAtPosition:caret];
  NSString *text = ENRMGetPlainText(_textView);
  if (block == nil || !ENRMBlockTypeIsIndented(block.type) ||
      [text paragraphRangeForRange:NSMakeRange(caret, 0)].location != caret) {
    return NO;
  }
  return block.type != ENRMInputBlockTypeCodeBlock || ![_blockCoordinator isCodeLineAboveLineAtPosition:caret
                                                                                                 inText:text];
}

/// Backspace at the start of a list item outdents it, or un-lists it at depth 0,
/// and at the start of a quote line it ends the quote, instead of merging the
/// line into the one above. Returns YES when handled.
- (BOOL)leaveBlockAtLineStart:(NSUInteger)caret
{
  if (![self canLeaveBlockAtLineStart:caret]) {
    return NO;
  }
  ENRMBlockRange *block = [self blockForParagraphAtPosition:caret];
  if (ENRMBlockTypeIsListItem(block.type) && block.level > 0) {
    [self outdentList];
  } else {
    [self toggleBlockType:block.type level:block.level];
  }
  return YES;
}

/// Backspace at the document start (caret at 0) never fires the text-change
/// delegate — nothing precedes the caret — so leaving the first line's block has
/// to happen here. Returns YES when handled.
- (BOOL)handleBackspaceAtDocumentStart
{
  NSRange selection = _textView.selectedRange;
  if (selection.location != 0 || selection.length != 0) {
    return NO;
  }
  if ([_tableCoordinator isRowAtPosition:0]) {
    return !_editSession.isComposing && [self applyTableStep:[_tableCoordinator leaveCellBackwardAtPosition:0]];
  }
  return [self leaveBlockAtLineStart:0];
}

/// Drives the layout manager's empty-line bullet: an empty bullet line has no
/// character to anchor the marker to, so the manager is told its location/depth
/// explicitly; cleared when the caret isn't on an empty bullet line. Runs on
/// every selection-change fire, so it early-returns when there is nothing to
/// draw or clear and only touches storage when the paragraph style differs,
/// avoiding layout churn that jitters the edit menu.
- (void)updateEmptyBulletMarker
{
  [self updateTrailingBlockquoteBar];
  [self updateTrailingAdmonition];
  [self updateTrailingCodeBlock];
  NSString *text = ENRMGetPlainText(_textView);
  NSRange selection = _textView.selectedRange;
  BOOL show = NO;
  NSUInteger location = 0;

  ENRMBlockRange *cursorListBlock = selection.length == 0 ? [self listBlockForCursorParagraph] : nil;

  ENRMInputListMarkerDrawer *listDrawer = _layoutManager.listMarkerDrawer;
  BOOL wasShown = listDrawer.emptyBullet != nil;
  ENRMBlockRange *emptyLastItem = [self emptyLastListItemInText:text];
  if (cursorListBlock == nil && emptyLastItem == nil && !wasShown) {
    return;
  }

  if (cursorListBlock != nil) {
    NSRange paragraphRange = text.length == 0 ? NSMakeRange(0, 0) : [text paragraphRangeForRange:selection];
    NSString *paragraphText = text.length == 0 ? @"" : [text substringWithRange:paragraphRange];
    BOOL empty = paragraphText.length == 0 || [paragraphText isEqualToString:@"\n"];
    if (empty) {
      show = YES;
      location = paragraphRange.location;

      // A mid-document empty bullet line has no paragraph style and lays out
      // flush left; stamp the list style so caret and marker indent immediately.
      // (A trailing empty line uses the extra line fragment instead.)
      if (paragraphRange.length > 0) {
        CGFloat indent = [_formatterStyle listIndentForType:cursorListBlock.type depth:cursorListBlock.level];
        NSTextStorage *storage = _textView.textStorage;
        NSParagraphStyle *existing = [storage attribute:NSParagraphStyleAttributeName
                                                atIndex:paragraphRange.location
                                         effectiveRange:NULL];
        if (existing == nil || existing.firstLineHeadIndent != indent || existing.headIndent != indent ||
            existing.paragraphSpacingBefore != _formatterStyle.listItemSpacing) {
          NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
          paragraph.firstLineHeadIndent = indent;
          paragraph.headIndent = indent;
          paragraph.paragraphSpacingBefore = _formatterStyle.listItemSpacing;
          [storage beginEditing];
          [storage addAttribute:NSParagraphStyleAttributeName value:paragraph range:paragraphRange];
          [storage endEditing];
        }
      }
    }
  }

  if (emptyLastItem != nil) {
    show = YES;
    location = text.length;
  }

  if (!show && !wasShown) {
    return;
  }

  listDrawer.emptyBullet = show ? (emptyLastItem ?: cursorListBlock) : nil;
  listDrawer.emptyBulletFont = _formatterStyle.baseFont;
  listDrawer.emptyBulletColor = _formatterStyle.baseTextColor;
  listDrawer.emptyBulletRTL = _formatterStyle.emptyLineIsRightToLeft;
  listDrawer.listItemSpacing = _formatterStyle.listItemSpacing;

  BOOL isTrailing = show && text.length > 0 && location >= text.length;

  // Ensure the extra line fragment is laid out so we can read
  // extraLineFragmentTextContainer / extraLineFragmentUsedRect.  The
  // empty-editor case (length 0) has no glyphs at all; the trailing-line case
  // (location >= length) has glyphs on preceding lines but the extra line
  // fragment lives beyond them and isn't covered by ensureLayoutForCharRange:.
  if (show && (text.length == 0 || location >= text.length)) {
    [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  }

#if !TARGET_OS_OSX
  if (isTrailing && _layoutManager.extraLineFragmentTextContainer != nil) {
    [listDrawer showTrailingBulletInTextView:_textView
                               textContainer:_layoutManager.extraLineFragmentTextContainer
                                    usedRect:_layoutManager.extraLineFragmentUsedRect];
  } else {
    [listDrawer hideTrailingBullet];
  }
#endif

  ENRMSetNeedsDisplay(_textView);

  // The empty-editor bullet would otherwise overlap the placeholder.
  [self updatePlaceholderVisibility];
}

- (nullable ENRMBlockRange *)blockOfEmptyLastLineInText:(NSString *)text
{
  BOOL emptyLastLine = text.length == 0 || [text characterAtIndex:text.length - 1] == '\n';
  return emptyLastLine ? [_blockCoordinator blockAtPosition:text.length inText:text] : nil;
}

- (nullable ENRMBlockRange *)emptyLastListItemInText:(NSString *)text
{
  ENRMBlockRange *block = [self blockOfEmptyLastLineInText:text];
  return block != nil && ENRMBlockTypeIsListItem(block.type) ? block : nil;
}

- (void)updateTrailingBlockquoteBar
{
  ENRMInputBlockquoteDrawer *drawer = _layoutManager.blockquoteDrawer;
  NSString *text = ENRMGetPlainText(_textView);
  ENRMBlockRange *lastBlock = [self blockOfEmptyLastLineInText:text];
  BOOL show = lastBlock != nil && lastBlock.type == ENRMInputBlockTypeBlockquote;
  if (!show && !drawer.trailingQuote) {
    return;
  }
  drawer.trailingQuote = show;
  drawer.trailingQuoteRTL = _formatterStyle.emptyLineIsRightToLeft;
#if TARGET_OS_OSX
  ENRMSetNeedsDisplay(_textView);
#else
  if (show && text.length > 0) {
    [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  }
  if (show && text.length > 0 && _layoutManager.extraLineFragmentTextContainer != nil) {
    [drawer showTrailingQuoteInTextView:_textView
                          textContainer:_layoutManager.extraLineFragmentTextContainer
                               lineRect:_layoutManager.extraLineFragmentRect];
  } else {
    [drawer hideTrailingQuote];
  }
  // With text the overlay draws the bar; only the empty editor draws it in the text view.
  if (text.length == 0) {
    ENRMSetNeedsDisplay(_textView);
  }
#endif
}

- (void)updateTrailingAdmonition
{
  ENRMInputAdmonitionDrawer *drawer = _layoutManager.admonitionDrawer;
  NSString *text = ENRMGetPlainText(_textView);
  ENRMBlockRange *lastBlock = [self blockOfEmptyLastLineInText:text];
  BOOL show = lastBlock != nil && lastBlock.type == ENRMInputBlockTypeAdmonition;
  if (!show && drawer.trailingKind == NSNotFound) {
    return;
  }
  NSInteger kind = show ? lastBlock.level : NSNotFound;
  BOOL startsAdmonition = show && [_blockCoordinator startsAdmonitionAtPosition:text.length inText:text];
  BOOL headerChanged = (drawer.trailingLineTopInset > 0) != startsAdmonition;
  drawer.trailingKind = kind;
  drawer.trailingStartsAdmonition = startsAdmonition;
  drawer.trailingRTL = _formatterStyle.emptyLineIsRightToLeft;
  if (headerChanged && text.length > 0) {
    NSRange lastLine = [text paragraphRangeForRange:NSMakeRange(text.length - 1, 0)];
    [_layoutManager invalidateLayoutForCharacterRange:lastLine actualCharacterRange:NULL];
  } else if (headerChanged) {
    [_layoutManager textContainerChangedGeometry:_textView.textContainer];
  }
#if !TARGET_OS_OSX
  if (show && text.length > 0) {
    [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  }
  if (show && text.length > 0 && _layoutManager.extraLineFragmentTextContainer != nil) {
    [drawer showTrailingLineInTextView:_textView layoutManager:_layoutManager];
  } else {
    [drawer hideTrailingLine];
  }
#endif
  ENRMSetNeedsDisplay(_textView);
}

#if !TARGET_OS_OSX
- (void)updateKeyboardForCodeLine
{
  BOOL onCodeLine = [_blockCoordinator isCodeLineAtPosition:_textView.selectedRange.location
                                                     inText:ENRMGetPlainText(_textView)];
  if (onCodeLine == _keyboardOnCodeLine) {
    return;
  }
  _keyboardOnCodeLine = onCodeLine;
  _textView.autocapitalizationType = onCodeLine ? UITextAutocapitalizationTypeNone : _proseAutocapitalizationType;
  _textView.autocorrectionType = onCodeLine ? UITextAutocorrectionTypeNo : UITextAutocorrectionTypeDefault;
  _textView.spellCheckingType = onCodeLine ? UITextSpellCheckingTypeNo : UITextSpellCheckingTypeDefault;
  _textView.smartQuotesType = onCodeLine ? UITextSmartQuotesTypeNo : UITextSmartQuotesTypeDefault;
  _textView.smartDashesType = onCodeLine ? UITextSmartDashesTypeNo : UITextSmartDashesTypeDefault;
  if (@available(iOS 17.0, *)) {
    _textView.inlinePredictionType = onCodeLine ? UITextInlinePredictionTypeNo : UITextInlinePredictionTypeDefault;
  }
  if (_textView.isFirstResponder) {
    __weak UITextView *textView = _textView;
    dispatch_async(dispatch_get_main_queue(), ^{
      [textView reloadInputViews];
      [textView.inputDelegate selectionWillChange:textView];
      [textView.inputDelegate selectionDidChange:textView];
    });
  }
}
#endif

- (void)updateTrailingTableRow
{
  ENRMInputTableDrawer *drawer = _layoutManager.tableDrawer;
  NSString *text = ENRMGetPlainText(_textView);
  BOOL emptyLastLine = text.length == 0 || [text characterAtIndex:text.length - 1] == '\n';
  BOOL show = emptyLastLine && [_tableCoordinator isRowAtPosition:text.length];
  if (!show && drawer.trailingRow == nil) {
    return;
  }
  ENRMInputTableRowLayout *layout = nil;
  if (show) {
    ENRMInputTableRowLayout *rowAbove = nil;
    if (text.length > 0) {
      NSUInteger lineAbove = [text paragraphRangeForRange:NSMakeRange(text.length - 1, 0)].location;
      rowAbove = [_textView.textStorage attribute:ENRMTableRowLayoutAttributeName
                                          atIndex:lineAbove
                                   effectiveRange:NULL];
    }
    layout = [ENRMInputTableLayout layoutForEmptyLastRowBelow:rowAbove style:_formatterStyle];
  }
  if (drawer.trailingRow != layout && ![drawer.trailingRow isEqual:layout]) {
    drawer.trailingRow = layout;
    [_layoutManager textContainerChangedGeometry:_textView.textContainer];
  }
#if !TARGET_OS_OSX
  if (show && text.length > 0) {
    [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  }
  if (show && text.length > 0 && _layoutManager.extraLineFragmentTextContainer != nil) {
    [drawer showTrailingRowInTextView:_textView layoutManager:_layoutManager];
  } else {
    [drawer hideTrailingRow];
  }
#endif
  ENRMSetNeedsDisplay(_textView);
}

- (void)updateTrailingCodeBlock
{
  [self updateTrailingTableRow];
#if !TARGET_OS_OSX
  [self updateKeyboardForCodeLine];
#endif
  ENRMInputCodeBlockDrawer *drawer = _layoutManager.codeBlockDrawer;
  NSString *text = ENRMGetPlainText(_textView);
  BOOL emptyLastLine = text.length == 0 || [text characterAtIndex:text.length - 1] == '\n';
  BOOL show = emptyLastLine && [_blockCoordinator isCodeLineAtPosition:text.length inText:text];
  if (!show && !drawer.trailingCode) {
    return;
  }
  BOOL startsRun = show && ![_blockCoordinator isCodeLineAboveLineAtPosition:text.length inText:text];
  if (drawer.trailingCode != show || drawer.trailingCodeStartsRun != startsRun) {
    drawer.trailingCode = show;
    drawer.trailingCodeStartsRun = startsRun;
    if (text.length > 0) {
      NSRange lastLine = [text paragraphRangeForRange:NSMakeRange(text.length - 1, 0)];
      [_layoutManager invalidateLayoutForCharacterRange:lastLine actualCharacterRange:NULL];
    } else {
      [_layoutManager textContainerChangedGeometry:_textView.textContainer];
    }
  }
#if !TARGET_OS_OSX
  if (show && text.length > 0) {
    [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  }
  if (show && text.length > 0 && _layoutManager.extraLineFragmentTextContainer != nil) {
    [drawer showTrailingCodeInTextView:_textView layoutManager:_layoutManager];
  } else {
    [drawer hideTrailingCode];
  }
#endif
  ENRMSetNeedsDisplay(_textView);
}

- (NSInteger)headingLevelForCursorParagraph
{
  return [_blockCoordinator headingLevelAtPosition:_textView.selectedRange.location
                                            inText:_textView.textStorage.string];
}

- (NSString *)adjustStoresForEditAtLocation:(NSUInteger)editLocation
                              deletedLength:(NSUInteger)deletedLength
                             insertedLength:(NSUInteger)insertedLength
{
  return [_editPipeline adjustStoresForEditAtLocation:editLocation
                                        deletedLength:deletedLength
                                       insertedLength:insertedLength];
}

- (void)setLink:(NSString *)url
{
  NSRange selection = _textView.selectedRange;
  if ([_blockCoordinator isEveryLineCodeInRange:selection inText:ENRMGetPlainText(_textView)]) {
    return;
  }
  if (![_linkCoordinator setLinkURL:url forSelection:selection]) {
    return;
  }
  [self applyFormatting];
  [_inputEventEmitter emitFormattingChanged];
}

- (void)insertLink:(NSString *)text url:(NSString *)url
{
  NSString *displayText = text.length > 0 ? text : url;
  NSRange linkRange = NSMakeRange(0, displayText.length);
  ENRMFormattingRange *range = [ENRMFormattingRange rangeWithType:ENRMInputStyleTypeLink
                                                            range:linkRange
                                                              url:[_linkCoordinator sanitizeURL:url]];
  [self replaceSelectedTextWith:displayText formattingRanges:@[ range ]];
}

- (void)insertImage:(NSString *)url alt:(NSString *)alt
{
  ENRMFormattingRange *image = [ENRMFormattingRange imageRangeAtLocation:0 url:url alt:alt];
  [self replaceSelectedTextWith:[NSString stringWithCharacters:&kENRMImagePlaceholder length:1]
               formattingRanges:@[ image ]];
}

- (void)insertText:(NSString *)text
{
  if (text.length == 0) {
    return;
  }
  [self pasteMarkdown:text];
}

- (void)startMention:(NSString *)indicator
{
  if (indicator.length == 0 || ![_mentionCoordinator containsIndicator:indicator]) {
    return;
  }

  [self replaceSelectedTextWith:indicator formattingRanges:@[]];
  [self dispatchMentionUpdate];
}

- (void)insertMention:(NSString *)displayText url:(NSString *)url
{
  if (displayText.length == 0 || !_mentionCoordinator.isActive ||
      _mentionCoordinator.activeRange.location == NSNotFound) {
    return;
  }

  NSString *plainText = ENRMGetPlainText(_textView);
  NSRange activeRange = _mentionCoordinator.activeRange;
  NSUInteger rangeEnd = NSMaxRange(activeRange);
  if (rangeEnd > plainText.length) {
    return;
  }
  BOOL nextCharIsWhitespace = rangeEnd < plainText.length && [[NSCharacterSet whitespaceAndNewlineCharacterSet]
                                                                 characterIsMember:[plainText
                                                                                       characterAtIndex:rangeEnd]];
  NSString *replacement = nextCharIsWhitespace ? displayText : [displayText stringByAppendingString:@" "];
  ENRMFormattingRange *linkRange = [ENRMFormattingRange rangeWithType:ENRMInputStyleTypeLink
                                                                range:NSMakeRange(0, displayText.length)
                                                                  url:[_linkCoordinator sanitizeURL:url]];
  NSString *indicator = _mentionCoordinator.activeIndicator;

  [self dispatchMentionEvents:[_mentionCoordinator clearWithIndicatorOverride:indicator]];
  [self replaceTextInRange:activeRange withText:replacement formattingRanges:@[ linkRange ]];
  _textView.selectedRange = NSMakeRange(activeRange.location + replacement.length, 0);
  [_inputEventEmitter emitOnChangeSelection];
}

- (void)removeLink
{
  if (![_linkCoordinator removeLinkForSelection:_textView.selectedRange]) {
    return;
  }
  [self applyFormatting];
  [_inputEventEmitter emitFormattingChanged];
}

- (void)showLinkPrompt
{
  ENRMFormattingRange *activeLink = [_linkCoordinator linkForSelection:_textView.selectedRange];
  NSString *existingURL = activeLink != nil ? activeLink.url : nil;

  __weak EnrichedMarkdownTextInput *weakSelf = self;
  ENRMShowLinkPrompt(self, existingURL, ^(NSString *url) { [weakSelf setLink:url]; });
}

/// Serializes plain text with inline + block formatting, resolving each block's
/// markdown line prefix through its registered handler. With no block handlers
/// registered the prefix provider is never consulted productively and output
/// equals the inline-only serialization.
- (NSString *)serializeText:(NSString *)text
                     ranges:(NSArray<ENRMFormattingRange *> *)ranges
                blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges
{
  return [_clipboardCoordinator serializeText:text ranges:ranges blockRanges:blockRanges];
}

- (nullable NSString *)markdownForSelectedRange
{
  return [_clipboardCoordinator serializeSelectedRange:_textView.selectedRange inText:ENRMGetPlainText(_textView)];
}

- (NSString *)plainTextForSelectedRange
{
  return [_clipboardCoordinator plainTextWithImageAltsInRange:_textView.selectedRange
                                                       ofText:ENRMGetPlainText(_textView)];
}

- (void)copyToClipboard
{
  NSString *plainText = ENRMGetPlainText(_textView);
  if (plainText.length == 0) {
    return;
  }
  NSString *markdown = [_clipboardCoordinator serializeFullDocument:plainText];
  NSMutableDictionary *items = [NSMutableDictionary dictionary];
  items[kUTIPlainText] = [_clipboardCoordinator plainTextWithImageAltsInRange:NSMakeRange(0, plainText.length)
                                                                       ofText:plainText];
  if (markdown.length > 0) {
    items[kENRMMarkdownPasteboardType] = markdown;
  }
  copyItemsToPasteboard(items);
}

#pragma mark - Tables

- (void)replaceTableTextInRange:(NSRange)range withText:(NSString *)text
{
  [_editSession enterPhase:ENRMEditPhaseFormatting];
  ENRMReplaceTextInRange(_textView, text, range);
  NSTextStorage *textStorage = _textView.textStorage;
  NSRange editedLines = [textStorage.string paragraphRangeForRange:NSMakeRange(range.location, text.length)];
  [textStorage removeAttribute:NSParagraphStyleAttributeName range:editedLines];
  [_editSession exitPhase];
  [self adjustStoresForEditAtLocation:range.location deletedLength:range.length insertedLength:text.length];
}

- (BOOL)applyTableStep:(ENRMTableStep)step
{
  if (!step.handled) {
    return NO;
  }
  if (step.changed) {
    _lastTextLength = ENRMGetPlainText(_textView).length;
    [self applyFormatting];
  }
  if (step.caret != NSNotFound) {
    [self moveCaretTo:step.caret];
  }
  _lastSelectedRange = _textView.selectedRange;
  if (!step.changed) {
    return YES;
  }

  [_typingController syncWithCursorBlock];
  [self updatePlaceholderVisibility];
  if (step.textChanged) {
    [_inputEventEmitter emitOnChangeText];
  }
  [_inputEventEmitter emitOnChangeSelection];
  [_inputEventEmitter emitFormattingChanged];
  [self updateActiveMention];
  [self requestHeightUpdate];
  [self scheduleRelayoutIfNeeded];
  [self updateEmptyBulletMarker];
  return YES;
}

- (BOOL)moveInTableBackward:(BOOL)backward
{
  return [self applyTableStep:[_tableCoordinator moveFromPosition:_textView.selectedRange.location
                                                        direction:backward ? -1 : 1
                                                   endsOnEmptyRow:NO]];
}

- (BOOL)handleTableKeyForReplacementRange:(NSRange)range replacementText:(NSString *)text
{
  if (_editSession.shouldSuppressFormatting || _editSession.isComposing) {
    return NO;
  }
  BOOL isReturn = [text isEqualToString:@"\n"];
  if (isReturn || [text isEqualToString:@"\t"]) {
    return [self applyTableStep:[_tableCoordinator moveFromPosition:range.location
                                                          direction:1
                                                     endsOnEmptyRow:isReturn]];
  }

  NSRange selection = _textView.selectedRange;
  if (text.length > 0 || range.length == 0 || selection.length > 0) {
    return NO;
  }
  NSUInteger caret = selection.location;
  ENRMTableCell cell;
  BOOL isInTable = [_tableCoordinator cell:&cell atPosition:caret];
  if (NSMaxRange(range) == caret) {
    if (isInTable) {
      return caret == cell.range.location &&
             [self applyTableStep:[_tableCoordinator leaveCellBackwardAtPosition:caret]];
    }
    if ([self canLeaveBlockAtLineStart:caret] || ![_tableCoordinator staysOutOfTableAtCaret:caret direction:-1]) {
      return NO;
    }
    [self moveCaretTo:caret - 1];
    return YES;
  }
  if (range.location == caret) {
    return isInTable ? caret == NSMaxRange(cell.range) : [_tableCoordinator staysOutOfTableAtCaret:caret direction:1];
  }
  return NO;
}

- (BOOL)replaceKeepingRowsInRange:(NSRange)range withText:(NSString *)text
{
  if (_editSession.shouldSuppressFormatting || _editSession.isComposing ||
      NSMaxRange(range) > ENRMGetPlainText(_textView).length) {
    return NO;
  }

  NSRange selection = _textView.selectedRange;
  BOOL deletesFromCaret = text.length == 0 && selection.length == 0 && range.length > 0 &&
                          (NSMaxRange(range) == selection.location || range.location == selection.location);
  NSRange edited =
      deletesFromCaret ? [_tableCoordinator rangeForDeletingRange:range fromCaret:selection.location] : range;
  if (NSEqualRanges(edited, range)) {
    ENRMTableReplacement *replacement = [_tableCoordinator replacementForRange:range text:text blockRanges:@[]];
    BOOL isPlainEdit = replacement == nil || (replacement.staysInRow && replacement.textAfter.length == 0 &&
                                              [replacement.insertedText isEqualToString:text]);
    if (isPlainEdit) {
      return NO;
    }
  }
  if (deletesFromCaret && edited.length == 0) {
    return YES;
  }
  if (!deletesFromCaret || ![self deleteLinkForReplacementRange:edited replacementText:text]) {
    [self replaceTextInRange:edited withText:text formattingRanges:@[]];
  }
  return YES;
}

- (void)clearSelectedCellsForComposition
{
  NSRange selection = _textView.selectedRange;
  if (selection.length > 0 && [self replaceKeepingRowsInRange:selection withText:@" "]) {
    _textView.selectedRange = NSMakeRange(_textView.selectedRange.location - 1, 1);
  }
}

- (void)insertTable:(NSInteger)rows columns:(NSInteger)columns
{
  [self applyTableStep:[_tableCoordinator insertTableWithRows:rows
                                                      columns:columns
                                                   atPosition:_textView.selectedRange.location]];
}

- (void)insertTableRow
{
  [self applyTableStep:[_tableCoordinator insertRowAtPosition:_textView.selectedRange.location]];
}

- (void)insertTableColumn
{
  [self applyTableStep:[_tableCoordinator insertColumnAtPosition:_textView.selectedRange.location]];
}

- (void)removeTableRow
{
  [self applyTableStep:[_tableCoordinator removeRowAtPosition:_textView.selectedRange.location]];
}

- (void)removeTableColumn
{
  [self applyTableStep:[_tableCoordinator removeColumnAtPosition:_textView.selectedRange.location]];
}

- (void)setTableColumnAlignment:(NSString *)alignment
{
  [self applyTableStep:[_tableCoordinator setColumnAlignment:alignment atPosition:_textView.selectedRange.location]];
}

- (BOOL)tableRow:(NSInteger *)row
          column:(NSInteger *)column
       alignment:(NSString *_Nonnull *_Nonnull)alignment
      atPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [_tableCoordinator tableAtPosition:position];
  if (table == nil) {
    return NO;
  }
  *row = (NSInteger)table.rowIndex;
  *column = (NSInteger)table.cell.index;
  *alignment = ENRMTableAlignmentName([table.alignments characterAtIndex:table.cell.index]);
  return YES;
}

// TODO: model history (port of src/web/input/editing/EditHistory.ts). Until
// then the commands do nothing and `onChangeHistoryState` is never emitted.
- (void)undo
{
}

- (void)redo
{
}

- (void)requestMarkdown:(NSInteger)requestId
{
  [_inputEventEmitter requestMarkdown:requestId];
}

- (CGRect)computeCaretRect
{
  CGRect caretRect = CGRectZero;
#if !TARGET_OS_OSX
  UITextRange *selectedRange = _textView.selectedTextRange;
  if (selectedRange != nil) {
    caretRect = [_textView caretRectForPosition:selectedRange.start];
  }
#else
  NSRange selection = _textView.selectedRange;
  if (selection.location != NSNotFound) {
    NSRange glyphRange = [_textView.layoutManager glyphRangeForCharacterRange:NSMakeRange(selection.location, 0)
                                                         actualCharacterRange:NULL];
    caretRect = [_textView.layoutManager boundingRectForGlyphRange:glyphRange inTextContainer:_textView.textContainer];
    caretRect.origin.x += _textView.textContainerInset.left;
    caretRect.origin.y += _textView.textContainerInset.top;
  }
#endif
  return caretRect;
}

- (void)requestCaretRect:(NSInteger)requestId
{
  [_inputEventEmitter requestCaretRect:requestId];
}

- (void)handleCommand:(const NSString *)commandName args:(const NSArray *)args
{
  RCTEnrichedMarkdownTextInputHandleCommand(self, commandName, args);
}

#pragma mark - ENRMInputEventEmitterDataSource

- (std::shared_ptr<EnrichedMarkdownTextInputEventEmitter const>)fabricEventEmitter
{
  if (_eventEmitter == nullptr || _editSession.shouldSuppressEvents) {
    return nullptr;
  }
  return std::static_pointer_cast<EnrichedMarkdownTextInputEventEmitter const>(_eventEmitter);
}

- (NSRange)selectedRange
{
  return _textView.selectedRange;
}

- (BOOL)isStyleActive:(ENRMInputStyleType)type inRange:(NSRange)range
{
  return [_formattingStore isStyleActive:type inRange:range];
}

- (BOOL)isEffectiveStyleActive:(ENRMInputStyleType)type atPosition:(NSUInteger)position
{
  return [_typingController isEffectiveStyleActive:type atPosition:position];
}

- (NSString *)languageOfBlockWithCodeLine:(ENRMBlockRange *)codeLine
{
  return [_blockCoordinator languageOfBlockWithCodeLine:codeLine];
}

- (nullable ENRMFormattingRange *)linkForSelection:(NSRange)selection
{
  return [_linkCoordinator linkForSelection:selection];
}

#pragma mark - ENRMInputTypingAttributesDataSource

- (BOOL)isStyleAdjacentBefore:(ENRMInputStyleType)type position:(NSUInteger)position
{
  return [_formattingStore isStyleAdjacentBefore:type position:position];
}

- (BOOL)isStyleActive:(ENRMInputStyleType)type atPosition:(NSUInteger)position
{
  return [_formattingStore isStyleActive:type atPosition:position];
}

- (NSString *)currentMarkdown
{
  return [self serializeText:ENRMGetPlainText(_textView)
                      ranges:[self allRangesIncludingTransient]
                 blockRanges:_blockStore.allRanges];
}

- (NSArray<ENRMFormattingRange *> *)allRangesIncludingTransient
{
  return [_clipboardCoordinator allRangesIncludingTransient];
}

- (void)updateActiveMention
{
  [self dispatchMentionUpdate];
}

- (void)clearActiveMention:(nullable NSString *)indicatorOverride
{
  [self dispatchMentionEvents:[_mentionCoordinator clearWithIndicatorOverride:indicatorOverride]];
}

- (void)dispatchMentionUpdate
{
  NSString *plainText = ENRMGetPlainText(_textView);
  if ([_blockCoordinator isCodeLineAtPosition:_textView.selectedRange.location inText:plainText]) {
    [self dispatchMentionEvents:[_mentionCoordinator clearWithIndicatorOverride:nil]];
    return;
  }
  [self dispatchMentionEvents:[_mentionCoordinator updateWithText:plainText selectedRange:_textView.selectedRange]];
}

- (void)dispatchMentionEvents:(NSArray<ENRMMentionEvent *> *)events
{
  for (ENRMMentionEvent *event in events) {
    switch (event.type) {
      case ENRMMentionEventStart:
        [_inputEventEmitter emitOnStartMention:event.indicator];
        break;
      case ENRMMentionEventChange:
        [_inputEventEmitter emitOnChangeMentionWithIndicator:event.indicator text:event.text];
        break;
      case ENRMMentionEventEnd:
        [_inputEventEmitter emitOnEndMention:event.indicator];
        break;
    }
  }
}

/// Handles backspace or delete on a link's text, or deleting a selection that
/// starts in a link. Without this, UIKit removes only those characters and
/// leaves a partial link still pointing at the old URL; with it, the whole link
/// is deleted. Returns YES when it did so, and the caller rejects UIKit's edit.
- (BOOL)deleteLinkForReplacementRange:(NSRange)range replacementText:(NSString *)text
{
  if (text.length > 0) {
    return NO;
  }

  // linkForSelection: would match a caret at a link's start, so backspace at
  // the start of the text would delete a link that follows it.
  ENRMFormattingRange *linkRange = range.length > 0 ? [_linkCoordinator linkForSelection:range]
                                                    : [_linkCoordinator linkRangeForDeletionAtPosition:range.location];
  if (linkRange == nil) {
    return NO;
  }

  [self replaceTextInRange:linkRange.range withText:@"" formattingRanges:@[]];
  [self clearActiveMention:nil];
  return YES;
}

- (NSArray<NSString *> *)contextMenuItemTexts
{
  return _contextMenuItemTexts ?: @[];
}

- (NSArray<NSString *> *)contextMenuItemIcons
{
  return _contextMenuItemIcons ?: @[];
}

- (ENRMInputSelectionMenuConfig)inputSelectionMenuConfig
{
  return _inputSelectionMenuConfig;
}

- (ENRMFormatMenuConfig)formatMenuConfig
{
  return _formatMenuConfig;
}

- (ENRMInputEventEmitter *)inputEventEmitter
{
  return _inputEventEmitter;
}

- (ENRMInputTypingAttributesController *)typingController
{
  return _typingController;
}

#pragma mark - Text edit tracking

/// Markdown shortcuts: when the user types a space after `#`…`######`,
/// `-`/`*`/`+` or `1.`/`1)` at the start of a plain paragraph, drop the prefix
/// and make the paragraph that block. Runs after the stores are adjusted for the
/// edit and before scoped formatting. Returns YES when it converted, in which
/// case the replace path has already reformatted and emitted.
- (BOOL)applyMarkdownShortcutForEditAtLocation:(NSUInteger)editLocation
                                 deletedLength:(NSUInteger)deletedLength
                                insertedLength:(NSUInteger)insertedLength
{
  // A typing affordance, not a paste/import path: pure insertions only, which
  // is also how block continuation gates itself.
  if (!ENRMMarkdownShortcutsEnabled(_markdownShortcutsConfig) || deletedLength != 0 || insertedLength == 0) {
    return NO;
  }

  NSString *text = ENRMGetPlainText(_textView);
  if (editLocation >= text.length) {
    return NO;
  }
  NSUInteger insertedEnd = MIN(editLocation + insertedLength, text.length);

  // The trigger is the first space inside the inserted run — a single
  // keystroke in the common case, a whole token when an automation inserts
  // several characters at once. A line break ends the search so the converted
  // line is always the one the insertion started on.
  NSCharacterSet *newlines = [NSCharacterSet newlineCharacterSet];
  NSUInteger spaceIndex = NSNotFound;
  for (NSUInteger i = editLocation; i < insertedEnd; i++) {
    unichar c = [text characterAtIndex:i];
    if (c == ' ') {
      spaceIndex = i;
      break;
    }
    if ([newlines characterIsMember:c]) {
      return NO;
    }
  }
  if (spaceIndex == NSNotFound) {
    return NO;
  }

  NSUInteger lineStart = [text paragraphRangeForRange:NSMakeRange(spaceIndex, 0)].location;
  ENRMBlockRange *lineBlock = [_blockCoordinator blockAtPosition:lineStart inText:text];
  BOOL onListItem =
      lineBlock.type == ENRMInputBlockTypeUnorderedListItem || lineBlock.type == ENRMInputBlockTypeOrderedListItem;
  BOOL onQuote = lineBlock.type == ENRMInputBlockTypeBlockquote;
  if (spaceIndex == lineStart || (lineBlock != nil && !onListItem && !onQuote)) {
    return NO;
  }

  NSString *prefix = [text substringWithRange:NSMakeRange(lineStart, spaceIndex - lineStart)];
  ENRMInputBlockType type = ENRMInputBlockTypeParagraph;
  NSInteger level = 0;
  BOOL checked = NO;
  NSString *language = nil;
  if (!onListItem && [ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:prefix
                                                       afterQuoteMarker:!onQuote
                                                                 config:_markdownShortcutsConfig
                                                                outKind:&level]) {
    type = ENRMInputBlockTypeAdmonition;
  } else if (onQuote) {
    return NO;
  } else if ([ENRMMarkdownShortcutMatcher matchTaskPrefix:prefix
                                       allowingListMarker:!onListItem
                                                   config:_markdownShortcutsConfig
                                               outChecked:&checked]) {
    type = ENRMInputBlockTypeTaskListItem;
    level = lineBlock.level;
  } else if (onListItem || ![ENRMMarkdownShortcutMatcher matchPrefix:prefix
                                                              config:_markdownShortcutsConfig
                                                             outType:&type
                                                            outLevel:&level
                                                         outLanguage:&language]) {
    return NO;
  }

  NSRange prefixRange = NSMakeRange(lineStart, spaceIndex + 1 - lineStart);
  NSRange caretBefore = _textView.selectedRange;

  // A zero-length range at the line start: the store expands it to the whole
  // paragraph, and on an emptied line it persists as the block's anchor.
  ENRMBlockRange *block = [ENRMBlockRange rangeWithType:type range:NSMakeRange(0, 0) level:level];
  block.checked = checked;
  block.language = language;
  [self replaceTextInRange:prefixRange withText:@"" formattingRanges:@[] blockRanges:@[ block ]];

  if (caretBefore.location >= NSMaxRange(prefixRange)) {
    NSUInteger caret = caretBefore.location - prefixRange.length;
    _textView.selectedRange = NSMakeRange(MIN(caret, ENRMGetPlainText(_textView).length), 0);
  }
  _lastSelectedRange = _textView.selectedRange;

  [_typingController syncWithCursorBlock];
  [self updateEmptyBulletMarker];
  return YES;
}

- (void)handleTextChanged
{
  if (_editSession.phase != ENRMEditPhaseProcessing || _editSession.isComposing) {
    _tableLayoutWidth = NAN;
  }
  if (_editSession.isComposing) {
    // Marked text is already in the view; hide the placeholder under it.
    [self updatePlaceholderVisibility];
    return;
  }

  NSUInteger newLength = ENRMGetPlainText(_textView).length;
  NSRange selection = _textView.selectedRange;

  NSRange preEditSelection = _preEditSelectedRange;
  NSUInteger editLocation = preEditSelection.location;
  NSUInteger deletedLength = 0;
  NSUInteger insertedLength = 0;

  if (newLength >= _lastTextLength) {
    NSUInteger netInserted = newLength - _lastTextLength;
    deletedLength = preEditSelection.length;
    insertedLength = deletedLength + netInserted;
  } else {
    NSUInteger netDeleted = _lastTextLength - newLength;
    if (preEditSelection.length > 0) {
      deletedLength = preEditSelection.length;
      insertedLength = deletedLength > netDeleted ? deletedLength - netDeleted : 0;
    } else {
      deletedLength = netDeleted;
      insertedLength = 0;
      if (selection.location < editLocation) {
        editLocation = selection.location;
      }
    }
  }

  ENRMEditContext *context = [[ENRMEditContext alloc] initWithEditLocation:editLocation
                                                             deletedLength:deletedLength
                                                            insertedLength:insertedLength
                                                    preEditReplacedNewline:_preEditReplacedNewline
                                                          preEditBlockType:_preEditBlockType
                                                         preEditBlockLevel:_preEditBlockLevel
                                                             pendingStyles:_typingController.pendingStyles
                                                      pendingStyleRemovals:_typingController.pendingStyleRemovals];

  BOOL touchedNewline = [_editPipeline processTextChangeWithContext:context];

  // Consumed: clear pre-edit state so stale values can't leak to the next edit.
  _preEditBlockType = ENRMInputBlockTypeParagraph;
  _preEditBlockLevel = 0;
  _preEditReplacedNewline = NO;

  _lastTextLength = newLength;

  // A typed markdown prefix turns the paragraph into a block; the replace path
  // reformats and emits on its own, so the rest of this pass is redundant.
  if ([self applyMarkdownShortcutForEditAtLocation:editLocation
                                     deletedLength:deletedLength
                                    insertedLength:insertedLength]) {
    return;
  }

#if !TARGET_OS_OSX
  if (newLength == 0) {
    if (ENRMBlockTypePersistsWhenEmpty([self blockForCursorParagraph].type)) {
      [_typingController syncWithCursorBlock];
    } else {
      [self resetBaseTypingAttributes];
    }
  }
#endif

  if (touchedNewline) {
    [self applyFormattingScopedFromParagraphAtLocation:editLocation];
  } else {
    [self applyFormattingScopedToEditAtLocation:editLocation insertedLength:insertedLength];
  }
  [self updateTrailingCodeBlock];

  if (_textView.selectedRange.length == 0) {
    [_typingController syncWithCursorBlock];
  }

  ENRMInputBlockType cursorBlockType = [self blockForCursorParagraph].type;
  if (ENRMBlockTypeAnchorsOnLineBreak(cursorBlockType)) {
    [_typingController syncWithCursorBlock];
  } else if (_textView.typingAttributes[NSParagraphStyleAttributeName] != nil) {
    [_typingController clearListParagraphStyle];
  }

  [_editPipeline detectLinksAtLocation:editLocation insertedLength:insertedLength];

  [self updatePlaceholderVisibility];
  [_inputEventEmitter emitOnChangeText];
  [_inputEventEmitter emitOnChangeSelection];
  [_inputEventEmitter emitFormattingChanged];
  [self updateActiveMention];
  [_inputEventEmitter emitCaretRectChangeIfNeeded];
  [self requestHeightUpdate];
  [self scheduleRelayoutIfNeeded];
  [self updateEmptyBulletMarker];
}

#pragma mark - Text view delegate

- (void)stripAttachmentTypingAttribute
{
  if (_textView.typingAttributes[NSAttachmentAttributeName] == nil) {
    return;
  }
  NSMutableDictionary *attrs = [_textView.typingAttributes mutableCopy];
  [attrs removeObjectForKey:NSAttachmentAttributeName];
  _textView.typingAttributes = attrs;
}

- (void)forgetTableLayoutForEditAwayFromSelection:(NSRange)range
{
  NSString *text = ENRMGetPlainText(_textView);
  NSRange selection = _preEditSelectedRange;
  if (NSMaxRange(selection) > text.length || NSMaxRange(range) > text.length) {
    _tableLayoutWidth = NAN;
    return;
  }
  NSRange lines = [text paragraphRangeForRange:selection];
  if (range.location < lines.location || NSMaxRange(range) > NSMaxRange(lines)) {
    _tableLayoutWidth = NAN;
  }
}

- (BOOL)handlesEditInRange:(NSRange)range replacementText:(NSString *)text
{
  return [self handleTableKeyForReplacementRange:range replacementText:text] ||
         [self handleBlockKeyForReplacementRange:range replacementText:text] ||
         [self replaceKeepingRowsInRange:range withText:text] ||
         [self deleteLinkForReplacementRange:range replacementText:text];
}

#if !TARGET_OS_OSX

- (void)stripLinkTypingAttributes
{
  NSMutableDictionary *attrs = [_textView.typingAttributes mutableCopy];
  BOOL changed = NO;

  UIColor *linkColor = _formatterStyle.linkColor;
  UIColor *currentColor = attrs[NSForegroundColorAttributeName];
  if (currentColor != nil && linkColor != nil && [currentColor isEqual:linkColor]) {
    attrs[NSForegroundColorAttributeName] = _formatterStyle.baseTextColor;
    changed = YES;
  }

  if (attrs[NSUnderlineStyleAttributeName] != nil) {
    [attrs removeObjectForKey:NSUnderlineStyleAttributeName];
    changed = YES;
  }

  if (attrs[NSLinkAttributeName] != nil) {
    [attrs removeObjectForKey:NSLinkAttributeName];
    changed = YES;
  }

  if (changed) {
    _textView.typingAttributes = attrs;
  }
}

- (void)manageSelectionBasedChanges
{
  [self stripLinkTypingAttributes];
  [self stripAttachmentTypingAttribute];
  [_typingController syncTableRowLayout];

  if (_textView.selectedRange.length == 0 && _editSession.phase == ENRMEditPhaseIdle) {
    NSString *text = ENRMGetPlainText(_textView);
    if (text.length > 0) {
      NSRange paragraphRange = [text paragraphRangeForRange:_textView.selectedRange];
      NSString *paragraphText = [text substringWithRange:paragraphRange];
      BOOL isEmpty = paragraphText.length == 0 || [paragraphText isEqualToString:@"\n"];
      if (isEmpty) {
        if (ENRMBlockTypePersistsWhenEmpty([self blockForCursorParagraph].type)) {
          [_typingController syncWithCursorBlock];
        } else {
          NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
          attrs[NSFontAttributeName] = _formatterStyle.baseFont;
          attrs[NSForegroundColorAttributeName] = _formatterStyle.baseTextColor;
          _textView.typingAttributes = attrs;
        }
      }
    }
  }
}

- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text
{
  [_inputEventEmitter emitOnKeyPress:text];
  if ([self handlesEditInRange:range replacementText:text]) {
    return NO;
  }
  _preEditSelectedRange = _lastSelectedRange;
  [self forgetTableLayoutForEditAwayFromSelection:range];
  [self capturePreEditBlockForRange:range];
  _preEditReplacedNewline = [self replacedRangeTouchesNewline:range];
  [_editSession enterPhase:ENRMEditPhaseProcessing];
  [self stripLinkTypingAttributes];
  [self stripAttachmentTypingAttribute];
  return YES;
}

- (void)textViewDidChange:(UITextView *)textView
{
  if (_editSession.shouldSuppressFormatting) {
    return;
  }
  [self handleTextChanged];
  [_editSession exitPhase];
  [_editSession recordTextChange];
  _lastSelectedRange = textView.selectedRange;
}

- (void)textViewDidBeginEditing:(UITextView *)textView
{
  [_inputEventEmitter emitOnFocus];
}

- (void)textViewDidEndEditing:(UITextView *)textView
{
  [self clearActiveMention:nil];
  [_inputEventEmitter emitOnBlur];
}

/// Atomic-link snap clamped to the current text length, so a stale link range
/// past the text end can't drive an unbounded snap/clamp loop.
- (NSRange)clampedAtomicSelectionForSelection:(NSRange)selection
{
  NSRange adjusted = [_formattingStore selectionAdjustedForAtomicLinks:selection];
  NSUInteger textLength = _textView.textStorage.length;
  if (adjusted.location > textLength) {
    return NSMakeRange(textLength, 0);
  }
  if (NSMaxRange(adjusted) > textLength) {
    adjusted.length = textLength - adjusted.location;
  }
  return adjusted;
}

/// YES while a UIKit selection gesture (handle drag, long-press loupe) is
/// mid-flight; snapping selectedRange then fights the gesture and flickers the
/// edit menu, so callers defer the snap until it settles.
- (BOOL)selectionGestureIsActive
{
  for (UIGestureRecognizer *recognizer in _textView.gestureRecognizers) {
    if (recognizer.state == UIGestureRecognizerStateBegan || recognizer.state == UIGestureRecognizerStateChanged) {
      return YES;
    }
  }
  return NO;
}

/// Re-applies the atomic-link snap once the selection gesture ends, polling the
/// main queue because UIKit may not re-fire the selection delegate at touch-up.
- (void)schedulePostGestureAtomicSnap
{
  if (_atomicSnapScheduled) {
    return;
  }
  _atomicSnapScheduled = YES;
  __weak __typeof(self) weakSelf = self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kENRMAtomicSnapPollInterval * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
                   __typeof(self) strongSelf = weakSelf;
                   if (strongSelf == nil) {
                     return;
                   }
                   strongSelf->_atomicSnapScheduled = NO;
                   if (strongSelf->_editSession.shouldSuppressSelectionSideEffects ||
                       strongSelf->_editSession.isComposing) {
                     return;
                   }
                   if ([strongSelf selectionGestureIsActive]) {
                     [strongSelf schedulePostGestureAtomicSnap];
                     return;
                   }
                   NSRange selection = strongSelf->_textView.selectedRange;
                   NSRange adjusted = [strongSelf clampedAtomicSelectionForSelection:selection];
                   if (!NSEqualRanges(adjusted, selection)) {
                     strongSelf->_textView.selectedRange = adjusted;
                   }
                 });
}

- (void)textViewDidChangeSelection:(UITextView *)textView
{
  NSRange newSelection = textView.selectedRange;
  if (!_editSession.shouldSuppressSelectionSideEffects && !_editSession.isComposing) {
    if ([self selectionGestureIsActive]) {
      [self schedulePostGestureAtomicSnap];
    } else {
      NSRange adjusted = [self clampedAtomicSelectionForSelection:newSelection];
      if (!NSEqualRanges(adjusted, newSelection)) {
        _textView.selectedRange = adjusted;
        return;
      }
    }
  }
  NSRange previousSelection = _lastSelectedRange;
  _lastSelectedRange = newSelection;

  if (_editSession.shouldSuppressSelectionSideEffects) {
    return;
  }

  if (_editSession.isComposing) {
    return;
  }

  BOOL selectionMoved =
      newSelection.location != previousSelection.location || newSelection.length != previousSelection.length;

  if (selectionMoved) {
    [_typingController resetForSelectionChange];
  }

  [self manageSelectionBasedChanges];

  [_inputEventEmitter emitOnChangeSelection];
  [self updateActiveMention];
  [_inputEventEmitter emitOnChangeState];
  [_inputEventEmitter emitCaretRectChangeIfNeeded];
  [self updateEmptyBulletMarker];
}

#else

#pragma mark - RCTBackedTextInputDelegate (macOS)

- (BOOL)textInputShouldBeginEditing
{
  return YES;
}

- (void)textInputDidBeginEditing
{
  [_inputEventEmitter emitOnFocus];
}

- (BOOL)textInputShouldEndEditing
{
  return YES;
}

- (void)textInputDidEndEditing
{
  [self clearActiveMention:nil];
  [_inputEventEmitter emitOnBlur];
}

- (BOOL)textInputShouldReturn
{
  return NO;
}

- (void)textInputDidReturn
{
}

- (BOOL)textInputShouldSubmitOnReturn
{
  return NO;
}

- (nullable NSString *)textInputShouldChangeText:(NSString *)text inRange:(NSRange)range
{
  if (_editSession.shouldSuppressFormatting) {
    return text;
  }
  [_inputEventEmitter emitOnKeyPress:text];
  if ([self handlesEditInRange:range replacementText:text]) {
    return nil;
  }
  _preEditSelectedRange = _lastSelectedRange;
  [self forgetTableLayoutForEditAwayFromSelection:range];
  // Capture the same pre-edit block state the iOS path does — otherwise these
  // ivars carry stale values from a previous edit into reconcileBlockContinuation.
  [self capturePreEditBlockForRange:range];
  _preEditReplacedNewline = [self replacedRangeTouchesNewline:range];
  [_editSession enterPhase:ENRMEditPhaseProcessing];
  [self stripAttachmentTypingAttribute];
  return text;
}

- (void)textInputDidChange
{
  if (_editSession.shouldSuppressFormatting) {
    [_editSession exitPhase];
    return;
  }
  [self handleTextChanged];
  [_editSession exitPhase];
  [_editSession recordTextChange];
  _lastSelectedRange = _textView.selectedRange;
}

- (void)textInputDidChangeSelection
{
  NSRange newSelection = _textView.selectedRange;
  if (!_editSession.shouldSuppressSelectionSideEffects && !_editSession.isComposing) {
    NSRange adjusted = [_formattingStore selectionAdjustedForAtomicLinks:newSelection];
    if (!NSEqualRanges(adjusted, newSelection)) {
      _textView.selectedRange = adjusted;
      return;
    }
  }
  NSRange previousSelection = _lastSelectedRange;
  _lastSelectedRange = newSelection;

  if (_editSession.shouldSuppressSelectionSideEffects) {
    return;
  }

  if (_editSession.isComposing) {
    return;
  }

  BOOL selectionMoved =
      newSelection.location != previousSelection.location || newSelection.length != previousSelection.length;

  if (selectionMoved) {
    [_typingController resetForSelectionChange];
  }
  [self stripAttachmentTypingAttribute];
  [_typingController syncTableRowLayout];

  [_inputEventEmitter emitOnChangeSelection];
  [self updateActiveMention];
  [_inputEventEmitter emitOnChangeState];
  [_inputEventEmitter emitCaretRectChangeIfNeeded];
}

// @required stubs for RCTBackedTextInputDelegate — RCTUITextView's internal adapter
// calls these via textInputDelegate; omitting any causes silent failures or crashes.

- (BOOL)textInputShouldHandleDeleteBackward:(id<RCTBackedTextInputViewProtocol>)sender
{
  return ![self handleBackspaceAtDocumentStart];
}

- (BOOL)textInputShouldHandleDeleteForward:(id<RCTBackedTextInputViewProtocol>)sender
{
  return YES;
}

- (BOOL)textInputShouldHandleKeyEvent:(NSEvent *)event
{
  return YES;
}

- (BOOL)hasKeyDownEventOrKeyUpEvent:(NSString *)key
{
  return NO;
}

- (NSDragOperation)textInputDraggingEntered:(id<NSDraggingInfo>)draggingInfo
{
  return NSDragOperationNone;
}

- (void)textInputDraggingExited:(id<NSDraggingInfo>)draggingInfo
{
}

- (BOOL)textInputShouldHandleDragOperation:(id<NSDraggingInfo>)draggingInfo
{
  return YES;
}

- (void)textInputDidCancel
{
}

- (BOOL)textInputShouldHandlePaste:(id<RCTBackedTextInputViewProtocol>)sender
{
  return YES;
}

- (void)automaticSpellingCorrectionDidChange:(BOOL)enabled
{
}

- (void)continuousSpellCheckingDidChange:(BOOL)enabled
{
}

- (void)grammarCheckingDidChange:(BOOL)enabled
{
}

- (void)submitOnKeyDownIfNeeded:(NSEvent *)event
{
}

#endif

@end

Class<RCTComponentViewProtocol> EnrichedMarkdownTextInputCls(void)
{
  return EnrichedMarkdownTextInput.class;
}
