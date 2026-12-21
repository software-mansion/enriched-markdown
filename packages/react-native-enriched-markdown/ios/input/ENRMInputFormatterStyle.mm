#import "ENRMInputFormatterStyle.h"
#import "FontUtils.h"

// RCTFont only knows "normal", "bold" and "100"-"900", and resolves any other name ("semibold", "medium", ...) to
// regular, so hand it the weight ENRMFontWeightFromString settled on, as a number.
static NSString *ENRMNumericFontWeight(NSString *weightString)
{
  const UIFontWeight weights[] = {UIFontWeightUltraLight, UIFontWeightThin,   UIFontWeightLight,
                                  UIFontWeightRegular,    UIFontWeightMedium, UIFontWeightSemibold,
                                  UIFontWeightBold,       UIFontWeightHeavy,  UIFontWeightBlack};
  UIFontWeight weight = ENRMFontWeightFromString(weightString);
  for (NSUInteger i = 0; i < sizeof(weights) / sizeof(weights[0]); i++) {
    if (weights[i] == weight) {
      return [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1) * 100];
    }
  }
  return @"400";
}

static const CGFloat kENRMDefaultInlineImageSize = 20.0;
static const CGFloat kENRMTaskListCheckboxFontSizeRatio = 0.9;
static const CGFloat kENRMInputAdmonitionHeaderLineHeightRatio = 1.2;
static const CGFloat kENRMInputAdmonitionHeaderGapRatio = 0.4;

@implementation ENRMInputLinkVariantStyle
@end

@implementation ENRMInputFormatterStyle {
  NSMutableDictionary<NSNumber *, UIFont *> *_fontCache;
  UIFont *_lastBaseFont;
  CGFloat _headingFontSizes[7];
  NSString *_headingFontWeights[7];
  RCTUIColor *_headingColors[7];
  UIFont *_headingFontCache[7];
  UIFont *_codeBlockFontCache;
  NSMutableDictionary<NSNumber *, RCTUIColor *> *_codeBlockSyntaxColors;
  RCTUIColor *_admonitionColors[kENRMInputAdmonitionKindCount];
  RCTUIColor *_admonitionBackgroundColors[kENRMInputAdmonitionKindCount];
  NSString *_admonitionTitles[kENRMInputAdmonitionKindCount];
}

- (instancetype)init
{
  if (self = [super init]) {
    _baseFont = [UIFont systemFontOfSize:16.0];
    _baseTextColor = [RCTUIColor labelColor];
    _linkVariants = @[];
    _inlineImageSize = kENRMDefaultInlineImageSize;
    _writingDirectionMode = ENRMWritingDirectionModeFirstStrong;
    _layoutDirection = ENRMParagraphIsRTL(nil) ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
    _tableBorderColor = [RCTUIColor colorWithRed:0xE5 / 255.0 green:0xE7 / 255.0 blue:0xEB / 255.0 alpha:1];
    _tableBorderWidth = 1;
    _tableHeaderBackgroundColor = [RCTUIColor colorWithRed:0x9C / 255.0
                                                     green:0xA3 / 255.0
                                                      blue:0xAF / 255.0
                                                     alpha:0x1F / 255.0];
    _tableCellPaddingHorizontal = 12;
    _tableCellPaddingVertical = 8;
    _fontCache = [NSMutableDictionary dictionary];
    _codeBlockSyntaxColors = [NSMutableDictionary dictionary];
    for (NSInteger level = 0; level <= 6; level++) {
      _headingFontSizes[level] = 0.0;
      _headingFontWeights[level] = nil;
      _headingColors[level] = nil;
    }
  }
  return self;
}

- (id)copyWithZone:(NSZone *)zone
{
  ENRMInputFormatterStyle *copy = [[ENRMInputFormatterStyle allocWithZone:zone] init];
  copy.baseFont = _baseFont;
  copy.baseTextColor = _baseTextColor;
  copy.baseLineHeight = _baseLineHeight;
  copy.boldColor = _boldColor;
  copy.italicColor = _italicColor;
  copy.linkColor = _linkColor;
  copy.linkUnderline = _linkUnderline;
  copy.linkBackgroundColor = _linkBackgroundColor;
  copy.linkVariants = [_linkVariants copy];
  copy.spoilerColor = _spoilerColor;
  copy.spoilerBackgroundColor = _spoilerBackgroundColor;
  copy.listItemSpacing = _listItemSpacing;
  copy.blockquoteBorderColor = _blockquoteBorderColor;
  copy.blockquoteBorderWidth = _blockquoteBorderWidth;
  copy.blockquoteGapWidth = _blockquoteGapWidth;
  copy.blockquoteColor = _blockquoteColor;
  copy.codeBlockColor = _codeBlockColor;
  copy.codeBlockBackgroundColor = _codeBlockBackgroundColor;
  copy.codeBlockBorderColor = _codeBlockBorderColor;
  copy.codeBlockBorderWidth = _codeBlockBorderWidth;
  copy.codeBlockBorderRadius = _codeBlockBorderRadius;
  copy.codeBlockPadding = _codeBlockPadding;
  copy.codeBlockFontFamily = _codeBlockFontFamily;
  copy.codeBlockFontSize = _codeBlockFontSize;
  copy->_codeBlockSyntaxColors = [_codeBlockSyntaxColors mutableCopy];
  copy.taskListCheckedColor = _taskListCheckedColor;
  copy.taskListBorderColor = _taskListBorderColor;
  copy.taskListCheckmarkColor = _taskListCheckmarkColor;
  copy.taskListCheckboxSize = _taskListCheckboxSize;
  copy.taskListCheckboxBorderRadius = _taskListCheckboxBorderRadius;
  copy.taskListCheckedTextColor = _taskListCheckedTextColor;
  copy.taskListCheckedStrikethrough = _taskListCheckedStrikethrough;
  copy.tableBorderColor = _tableBorderColor;
  copy.tableBorderWidth = _tableBorderWidth;
  copy.tableHeaderBackgroundColor = _tableHeaderBackgroundColor;
  copy.tableHeaderTextColor = _tableHeaderTextColor;
  copy.tableCellPaddingHorizontal = _tableCellPaddingHorizontal;
  copy.tableCellPaddingVertical = _tableCellPaddingVertical;
  for (NSInteger kind = 0; kind < kENRMInputAdmonitionKindCount; kind++) {
    copy->_admonitionColors[kind] = _admonitionColors[kind];
    copy->_admonitionBackgroundColors[kind] = _admonitionBackgroundColors[kind];
    copy->_admonitionTitles[kind] = _admonitionTitles[kind];
  }
  copy.inlineImageSize = _inlineImageSize;
  copy.writingDirectionMode = _writingDirectionMode;
  copy.layoutDirection = _layoutDirection;
  for (NSInteger level = 1; level <= 6; level++) {
    [copy setHeadingFontSize:_headingFontSizes[level] forLevel:level];
    [copy setHeadingFontWeight:_headingFontWeights[level] forLevel:level];
    [copy setHeadingColor:_headingColors[level] forLevel:level];
  }
  return copy;
}

- (BOOL)isValidHeadingLevel:(NSInteger)level
{
  return level >= 1 && level <= 6;
}

- (void)setHeadingFontSize:(CGFloat)fontSize forLevel:(NSInteger)level
{
  if ([self isValidHeadingLevel:level]) {
    _headingFontSizes[level] = fontSize;
    _headingFontCache[level] = nil;
  }
}

- (void)setHeadingFontWeight:(nullable NSString *)fontWeight forLevel:(NSInteger)level
{
  if ([self isValidHeadingLevel:level]) {
    _headingFontWeights[level] = [fontWeight copy];
    _headingFontCache[level] = nil;
  }
}

- (void)setHeadingColor:(nullable RCTUIColor *)color forLevel:(NSInteger)level
{
  if ([self isValidHeadingLevel:level]) {
    _headingColors[level] = color;
  }
}

- (RCTUIColor *)headingColorForLevel:(NSInteger)level
{
  return [self isValidHeadingLevel:level] ? _headingColors[level] : nil;
}

- (UIFont *)headingFontForLevel:(NSInteger)level
{
  if (![self isValidHeadingLevel:level]) {
    return _baseFont;
  }

  [self invalidateCacheIfNeeded];

  UIFont *cached = _headingFontCache[level];
  if (cached) {
    return cached;
  }

  CGFloat size = _headingFontSizes[level];
  if (size <= 0.0) {
    size = _baseFont.pointSize;
  }

  NSString *weightString = _headingFontWeights[level];
  UIFont *font;
  if (weightString.length > 0) {
    // Resolve the weight within the base font's family, as the renderer does: a custom font's descriptor names
    // its exact face, so adding a weight trait to it is ignored.
    font = ENRMUpdateFont(_baseFont, nil, @(size), ENRMNumericFontWeight(weightString), nil, 1.0);
  } else {
    font = [_baseFont fontWithSize:size];
  }
  _headingFontCache[level] = font;
  return font;
}

- (CGFloat)derivedLineHeightForHeadingLevel:(NSInteger)level
{
  if (_baseLineHeight <= 0 || ![self isValidHeadingLevel:level]) {
    return 0;
  }

  // Use the font the heading is actually drawn with, so this can't drift from
  // headingFontForLevel's own size fallback.
  CGFloat headingFontSize = [self headingFontForLevel:level].pointSize;
  return headingFontSize + (_baseLineHeight - _baseFont.pointSize);
}

- (void)setCodeBlockFontFamily:(NSString *)codeBlockFontFamily
{
  _codeBlockFontFamily = [codeBlockFontFamily copy];
  _codeBlockFontCache = nil;
}

- (void)setCodeBlockFontSize:(CGFloat)codeBlockFontSize
{
  _codeBlockFontSize = codeBlockFontSize;
  _codeBlockFontCache = nil;
}

- (nullable RCTUIColor *)codeBlockSyntaxColorForToken:(NSInteger)tokenType
{
  return _codeBlockSyntaxColors[@(tokenType)];
}

- (void)setCodeBlockSyntaxColor:(nullable RCTUIColor *)color forToken:(NSInteger)tokenType
{
  _codeBlockSyntaxColors[@(tokenType)] = color;
}

- (UIFont *)codeBlockFont
{
  [self invalidateCacheIfNeeded];
  if (_codeBlockFontCache == nil) {
    CGFloat size = _codeBlockFontSize > 0 ? _codeBlockFontSize : _baseFont.pointSize;
    UIFont *font = _codeBlockFontFamily.length > 0 ? [UIFont fontWithName:_codeBlockFontFamily size:size] : nil;
    _codeBlockFontCache = font ?: [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightRegular];
  }
  return _codeBlockFontCache;
}

- (CGFloat)codeBlockInset
{
  return MAX(_codeBlockPadding, 0) + MAX(_codeBlockBorderWidth, 0);
}

- (BOOL)isValidAdmonitionKind:(NSInteger)kind
{
  return kind >= 0 && kind < kENRMInputAdmonitionKindCount;
}

- (nullable RCTUIColor *)admonitionColorForKind:(NSInteger)kind
{
  RCTUIColor *color = [self isValidAdmonitionKind:kind] ? _admonitionColors[kind] : nil;
  return color ?: _blockquoteBorderColor;
}

- (void)setAdmonitionColor:(nullable RCTUIColor *)color forKind:(NSInteger)kind
{
  if ([self isValidAdmonitionKind:kind]) {
    _admonitionColors[kind] = color;
  }
}

- (nullable RCTUIColor *)admonitionBackgroundColorForKind:(NSInteger)kind
{
  return [self isValidAdmonitionKind:kind] ? _admonitionBackgroundColors[kind] : nil;
}

- (void)setAdmonitionBackgroundColor:(nullable RCTUIColor *)color forKind:(NSInteger)kind
{
  if ([self isValidAdmonitionKind:kind]) {
    _admonitionBackgroundColors[kind] = color;
  }
}

- (NSString *)admonitionTitleForKind:(NSInteger)kind
{
  NSString *title = [self isValidAdmonitionKind:kind] ? _admonitionTitles[kind] : nil;
  return title ?: @"";
}

- (void)setAdmonitionTitle:(nullable NSString *)title forKind:(NSInteger)kind
{
  if ([self isValidAdmonitionKind:kind]) {
    _admonitionTitles[kind] = [title copy];
  }
}

- (CGFloat)admonitionIconSize
{
  return ceil(_baseFont.pointSize);
}

- (CGFloat)admonitionHeaderLineHeight
{
  return kENRMInputAdmonitionHeaderLineHeightRatio * _baseFont.pointSize;
}

- (CGFloat)admonitionHeaderHeight
{
  return self.admonitionHeaderLineHeight + round(kENRMInputAdmonitionHeaderGapRatio * _baseFont.pointSize);
}

- (CGFloat)effectiveTaskListCheckboxSize
{
  return _taskListCheckboxSize > 0 ? _taskListCheckboxSize
                                   : round(kENRMTaskListCheckboxFontSizeRatio * _baseFont.pointSize);
}

- (CGFloat)listIndentForType:(ENRMInputBlockType)type depth:(NSInteger)depth
{
  CGFloat markerWidth = kENRMListIndentPerDepth;
  if (type == ENRMInputBlockTypeTaskListItem) {
    markerWidth = MAX(markerWidth, self.effectiveTaskListCheckboxSize + kENRMListCheckboxGap);
  }
  return depth * kENRMListIndentPerDepth + markerWidth;
}

- (void)clearHeadingFontCache
{
  _codeBlockFontCache = nil;
  for (NSInteger level = 0; level <= 6; level++) {
    _headingFontCache[level] = nil;
  }
}

- (void)invalidateCacheIfNeeded
{
  if (_lastBaseFont != _baseFont) {
    [_fontCache removeAllObjects];
    [self clearHeadingFontCache];
    _lastBaseFont = _baseFont;
  }
}

- (void)invalidateFontCache
{
  [_fontCache removeAllObjects];
  [self clearHeadingFontCache];
  _lastBaseFont = nil;
}

- (UIFont *)fontForTraits:(UIFontDescriptorSymbolicTraits)traits
{
  [self invalidateCacheIfNeeded];

  if (traits == 0) {
    return _baseFont;
  }

  NSNumber *key = @(traits);
  UIFont *cached = _fontCache[key];
  if (cached) {
    return cached;
  }

  UIFontDescriptor *descriptor =
      [_baseFont.fontDescriptor fontDescriptorWithSymbolicTraits:_baseFont.fontDescriptor.symbolicTraits | traits];
  UIFont *derived = descriptor ? [UIFont fontWithDescriptor:descriptor size:0] : _baseFont;
  _fontCache[key] = derived;
  return derived;
}

- (BOOL)emptyLineIsRightToLeft
{
  switch (_writingDirectionMode) {
    case ENRMWritingDirectionModeLTR:
      return NO;
    case ENRMWritingDirectionModeRTL:
      return YES;
    case ENRMWritingDirectionModeFirstStrong:
      return _layoutDirection == NSWritingDirectionRightToLeft;
    case ENRMWritingDirectionModeAuto:
    default:
      return ENRMParagraphIsRTL(nil);
  }
}

@end
