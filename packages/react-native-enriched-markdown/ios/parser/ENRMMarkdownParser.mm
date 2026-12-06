#import "ENRMMarkdownParser.h"
#import "ENRMLinkRegexConfig.h"
#import "ENRMUTF8.h"
#import "MarkdownASTNode.h"

extern MarkdownASTNode *parseMarkdownWithCppParser(NSString *markdown, ENRMMd4cFlags *flags, BOOL isGFM);
extern MarkdownASTNode *parseMarkdownWithCppParser(NSString *markdown, ENRMMd4cFlags *flags, BOOL isGFM,
                                                   ENRMLinkRegexConfig *textRegex, ENRMLinkRegexConfig *codeRegex);
extern MarkdownASTNode *parseMarkdownWithCppParser(NSString *markdown, ENRMMd4cFlags *flags, BOOL isGFM,
                                                   ENRMLinkRegexConfig *textRegex, ENRMLinkRegexConfig *codeRegex,
                                                   NSSet<NSString *> *activeBlockSlotIds, BOOL annotateImages);

@implementation ENRMMd4cFlags

- (instancetype)init
{
  if (self = [super init]) {
    _underline = NO;
    _latexMath = YES;
    _superscript = NO;
    _subscript = NO;
    _strikethrough = NO;
    _highlight = NO;
    _hardSoftBreaks = NO;
    _preserveBlankLines = NO;
    _admonitions = YES;
  }
  return self;
}

+ (instancetype)defaultFlags
{
  return [[ENRMMd4cFlags alloc] init];
}

- (id)copyWithZone:(NSZone *)zone
{
  ENRMMd4cFlags *copy = [[ENRMMd4cFlags allocWithZone:zone] init];
  copy.underline = self.underline;
  copy.latexMath = self.latexMath;
  copy.superscript = self.superscript;
  copy.subscript = self.subscript;
  copy.strikethrough = self.strikethrough;
  copy.highlight = self.highlight;
  copy.hardSoftBreaks = self.hardSoftBreaks;
  copy.preserveBlankLines = self.preserveBlankLines;
  copy.admonitions = self.admonitions;
  return copy;
}

@end

@implementation ENRMMarkdownParser

- (NSUInteger)taskMarkerOffsetInMarkdown:(NSString *)markdown
                                   index:(NSInteger)index
                                   flags:(ENRMMd4cFlags *)flags
                                   isGFM:(BOOL)isGFM
{
  if (index < 0)
    return NSNotFound;
  std::string source = ENRMUTF8String(markdown);
  std::vector<size_t> offsets;
  Markdown::MD4CParser parser;
  parser.parse(source, ENRMCoreMd4cFlags(flags), isGFM, &offsets);
  if ((NSUInteger)index >= offsets.size() || offsets[index] >= source.size())
    return NSNotFound;
  NSString *prefix = [[NSString alloc] initWithBytes:source.data() length:offsets[index] encoding:NSUTF8StringEncoding];
  return prefix ? prefix.length : NSNotFound;
}

- (MarkdownASTNode *)parseMarkdown:(NSString *)markdown
{
  return [self parseMarkdown:markdown flags:[ENRMMd4cFlags defaultFlags]];
}

- (MarkdownASTNode *)parseMarkdown:(NSString *)markdown flags:(ENRMMd4cFlags *)flags
{
  return [self parseMarkdown:markdown flags:flags isGFM:YES];
}

- (MarkdownASTNode *)parseMarkdown:(NSString *)markdown flags:(ENRMMd4cFlags *)flags isGFM:(BOOL)isGFM
{
  return parseMarkdownWithCppParser(markdown, flags, isGFM);
}

- (MarkdownASTNode *)parseMarkdown:(NSString *)markdown
                             flags:(ENRMMd4cFlags *)flags
                             isGFM:(BOOL)isGFM
                         linkRegex:(ENRMLinkRegexConfig *)linkRegex
               inlineCodeLinkRegex:(ENRMLinkRegexConfig *)inlineCodeLinkRegex
{
  return parseMarkdownWithCppParser(markdown, flags, isGFM, linkRegex, inlineCodeLinkRegex);
}

- (MarkdownASTNode *)parseMarkdown:(NSString *)markdown
                             flags:(ENRMMd4cFlags *)flags
                             isGFM:(BOOL)isGFM
                         linkRegex:(ENRMLinkRegexConfig *)linkRegex
               inlineCodeLinkRegex:(ENRMLinkRegexConfig *)inlineCodeLinkRegex
                activeBlockSlotIds:(NSSet<NSString *> *)activeBlockSlotIds
                    annotateImages:(BOOL)annotateImages
{
  return parseMarkdownWithCppParser(markdown, flags, isGFM, linkRegex, inlineCodeLinkRegex, activeBlockSlotIds,
                                    annotateImages);
}

@end
