#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMCodeBlockContent.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/HTMLGenerator.h"
#import "../../ios/utils/LastElementUtils.h"
#import "../../ios/utils/MarkdownASTSerializer.h"
#import "../../ios/utils/MarkdownExtractor.h"
#import <XCTest/XCTest.h>

@interface ENRMClipboardExportTests : XCTestCase
@end

@implementation ENRMClipboardExportTests

- (void)testTableLineBreaksAreExportedAsHTMLBreaks
{
  for (NSString *separator in @[ @"\n", @"\r", @"\r\n", @"\u2028", @"\u2029" ]) {
    NSAttributedString *text =
        [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"first%@second", separator]];
    NSString *html = generateTableHTML(@[ @[ @{@"attributedText" : text} ] ], [[StyleConfig alloc] init]);
    XCTAssertTrue([html containsString:@"first<br>second"], @"%@", html);
    XCTAssertFalse([html containsString:@"<br><br>"], @"%@", html);
  }
}

- (void)testEscapedCharactersAndLineBreaksShareOneRun
{
  NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"a & b\nc <d>"];
  NSString *html = generateTableHTML(@[ @[ @{@"attributedText" : text} ] ], [[StyleConfig alloc] init]);
  XCTAssertTrue([html containsString:@"a &amp; b<br>c &lt;d&gt;"], @"%@", html);
}

- (void)testTableHTMLDeclaresItsEncoding
{
  NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"한글 표"];
  NSString *html = generateTableHTML(@[ @[ @{@"attributedText" : text} ] ], [[StyleConfig alloc] init]);
  XCTAssertTrue([html containsString:@"<meta charset=\"UTF-8\">"], @"%@", html);

  // No NSCharacterEncodingDocumentAttribute: a paste gets only the bytes, so the markup has to name their encoding.
  NSError *error = nil;
  NSAttributedString *pasted =
      [[NSAttributedString alloc] initWithData:[html dataUsingEncoding:NSUTF8StringEncoding]
                                       options:@{NSDocumentTypeDocumentAttribute : NSHTMLTextDocumentType}
                            documentAttributes:nil
                                         error:&error];
  XCTAssertNotNil(pasted, @"%@", error);
  XCTAssertTrue([pasted.string containsString:@"한글 표"], @"%@", pasted.string);
}

- (NSString *)htmlForMarkdown:(NSString *)markdown
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  StyleConfig *config = [[StyleConfig alloc] init];
  ENRMRenderResult *result = ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0);
  return generateHTML(result.attributedText, config);
}

- (void)testHardBreaksStayInsideTheirBlock
{
  NSString *paragraph = [self htmlForMarkdown:@"line one  \nline two\n\npara two"];
  XCTAssertTrue([paragraph containsString:@"line one<br>line two</p>"], @"%@", paragraph);
  XCTAssertFalse([paragraph containsString:@"<br></p>"], @"%@", paragraph);

  NSString *list = [self htmlForMarkdown:@"- item one  \n  item two\n- item three"];
  XCTAssertTrue([list containsString:@"item one<br>item two</li>"], @"%@", list);
  XCTAssertEqual([list componentsSeparatedByString:@"<li"].count, 3u, @"%@", list);
}

- (void)testCodeBlockNewlinesRemainLiteral
{
  NSAttributedString *text = [[NSAttributedString alloc] initWithString:@"first\nsecond"
                                                             attributes:@{CodeBlockAttributeName : @YES}];
  NSString *html = generateHTML(text, [[StyleConfig alloc] init]);
  XCTAssertFalse([html containsString:@"<br>"], @"%@", html);
  XCTAssertTrue([html containsString:@"first\nsecond"], @"%@", html);
}

- (void)testSerializedTablesKeepInlineDelimitersAndBlockStructure
{
  NSString *imageSource = @"![Architecture](https://example.com/a.png)";
  MarkdownASTNode *image = [[[ENRMMarkdownParser alloc] init] parseMarkdown:imageSource
                                                                      flags:[ENRMMd4cFlags defaultFlags]
                                                                      isGFM:YES];
  XCTAssertEqualObjects([markdownFromASTNode(image) stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet],
                        imageSource);
  MarkdownASTNode *plainTable = [[[ENRMMarkdownParser alloc] init]
      parseMarkdown:@"| Name | Age |\n| --- | --- |\n| Alice | [30](https://example.com/age) |"
              flags:[ENRMMd4cFlags defaultFlags]
              isGFM:YES];
  XCTAssertEqualObjects(plainTextFromASTNode(plainTable), @"Name\tAge\nAlice\t30");
  XCTAssertEqualObjects(plainTextWithMarkdownLinksFromASTNode(plainTable),
                        @"Name\tAge\nAlice\t[30](https://example.com/age)");
  MarkdownASTNode *formula = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeLatexMathInline];
  MarkdownASTNode *text = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeText];
  text.content = @"x_1";
  [formula addChild:text];
  MarkdownASTNode *cell = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeTableCell];
  [cell addChild:formula];
  XCTAssertEqualObjects(markdownFromASTNodeChildren(cell), @"$x_1$");

  MarkdownASTNode *display = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeLatexMathDisplay];
  MarkdownASTNode *tex = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeText];
  tex.content = @"\\frac{a_1}{b} + \\sum_{i=1}^n i";
  [display addChild:tex];
  MarkdownASTNode *paragraph = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeParagraph];
  [paragraph addChild:display];
  XCTAssertEqualObjects(markdownFromASTNodeChildren(paragraph), ([NSString stringWithFormat:@"$$%@$$", tex.content]));
  MarkdownASTNode *mathDocument = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeDocument];
  [mathDocument addChild:display];
  XCTAssertEqualObjects(markdownFromASTNode(mathDocument), ([NSString stringWithFormat:@"$$\n%@\n$$\n", tex.content]));

  MarkdownASTNode *strong = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeStrong];
  [strong addChild:formula];
  MarkdownASTNode *nestedCell = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeTableCell];
  [nestedCell addChild:strong];
  XCTAssertEqualObjects(markdownFromASTNodeChildren(nestedCell), @"**$x_1$**");
  for (NSArray<NSString *> *entry in @[
         @[ @"./My Report.pdf", @"<./My Report.pdf>" ], @[ @"./report.pdf", @"./report.pdf" ],
         @[ @"./report(1).pdf", @"./report\\(1\\).pdf" ], @[ @"C:\\work\\report.pdf", @"C:\\\\work\\\\report.pdf" ]
       ]) {
    for (NSNumber *image in @[ @NO, @YES ]) {
      MarkdownASTNode *link =
          [[MarkdownASTNode alloc] initWithType:image.boolValue ? MarkdownNodeTypeImage : MarkdownNodeTypeLink];
      link.attributes = @{@"url" : entry[0], @"alt" : @"Report"};
      MarkdownASTNode *label = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeText];
      label.content = @"Report";
      [link addChild:label];
      NSString *copy = markdownFromASTNode(link);
      NSString *expected = [NSString stringWithFormat:@"%@[Report](%@)", image.boolValue ? @"!" : @"", entry[1]];
      XCTAssertEqualObjects(copy, expected);
      MarkdownASTNode *parsed = [[[ENRMMarkdownParser alloc] init] parseMarkdown:copy
                                                                           flags:[ENRMMd4cFlags defaultFlags]
                                                                           isGFM:YES];
      MarkdownASTNode *roundTrip = parsed.children.firstObject.children.firstObject;
      XCTAssertEqual(roundTrip.type, link.type);
      XCTAssertEqualObjects(roundTrip.attributes[@"url"], entry[0]);
      if (!image.boolValue) {
        NSAttributedString *selected = [[NSAttributedString alloc] initWithString:@"Report"
                                                                       attributes:@{NSLinkAttributeName : entry[0]}];
        XCTAssertEqualObjects(extractMarkdownFromAttributedString(selected, NSMakeRange(0, selected.length)), expected);
        XCTAssertEqualObjects([selected attribute:NSLinkAttributeName atIndex:0 effectiveRange:nil], entry[0]);
      }
    }
  }
  for (NSNumber *code in @[ @NO, @YES ]) {
    MarkdownASTNode *recognized = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeLink];
    recognized.attributes = @{@"recognizedLink" : @"true", @"url" : @"src/main.ts"};
    MarkdownASTNode *child =
        [[MarkdownASTNode alloc] initWithType:code.boolValue ? MarkdownNodeTypeCode : MarkdownNodeTypeText];
    MarkdownASTNode *text = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeText];
    text.content = @"src/main.ts";
    if (code.boolValue)
      [child addChild:text];
    else
      child.content = text.content;
    [recognized addChild:child];
    NSString *copy = markdownFromASTNode(recognized);
    if (code.boolValue)
      XCTAssertEqualObjects(copy, @"`src/main.ts`");
    else {
      XCTAssertFalse([copy containsString:@"]("]);
      MarkdownASTNode *parsed = [[[ENRMMarkdownParser alloc] init] parseMarkdown:copy
                                                                           flags:[ENRMMd4cFlags defaultFlags]
                                                                           isGFM:YES];
      XCTAssertEqualObjects(plainTextFromASTNode(parsed), @"src/main.ts");
    }
  }
  for (NSString *literal in @[ @"*literal*", @"_literal_", @"<literal>", @"1. item", @"a\\b" ]) {
    MarkdownASTNode *node = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeText];
    node.content = literal;
    MarkdownASTNode *parsed = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdownFromASTNode(node)
                                                                         flags:[ENRMMd4cFlags defaultFlags]
                                                                         isGFM:YES];
    XCTAssertEqualObjects(
        [plainTextFromASTNode(parsed) stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet], literal);
  }
  for (NSString *marker in @[ @"`", @"~" ]) {
    for (NSString *code in @[ @"ordinary", @"one\n```\nafter", @"one\n~~~~\nafter", @"    ```\nindented" ]) {
      NSString *copy = ENRMCodeBlockFencedMarkdown(code, @"txt", marker);
      MarkdownASTNode *parsed = [[[ENRMMarkdownParser alloc] init] parseMarkdown:copy
                                                                           flags:[ENRMMd4cFlags defaultFlags]
                                                                           isGFM:YES];
      XCTAssertEqual(parsed.children.firstObject.type, MarkdownNodeTypeCodeBlock);
      XCTAssertEqualObjects(ENRMCodeBlockExtractCode(parsed.children.firstObject), code);
    }
  }
  for (NSString *code in @[ @"a`b", @"`edge`" ]) {
    MarkdownASTNode *span = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeCode];
    MarkdownASTNode *text = [[MarkdownASTNode alloc] initWithType:MarkdownNodeTypeText];
    text.content = code;
    [span addChild:text];
    MarkdownASTNode *parsed = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdownFromASTNode(span)
                                                                         flags:[ENRMMd4cFlags defaultFlags]
                                                                         isGFM:YES];
    XCTAssertEqual(parsed.children.firstObject.children.firstObject.type, MarkdownNodeTypeCode);
    XCTAssertEqualObjects(plainTextFromASTNode(parsed.children.firstObject.children.firstObject), code);
  }
  for (NSString *task in @[ @"", @"[x] ", @"[ ] " ]) {
    NSString *source = [NSString stringWithFormat:@"- %@first\n\n  | H |\n  | --- |\n  | C |", task];
    MarkdownASTNode *document = [[[ENRMMarkdownParser alloc] init] parseMarkdown:source
                                                                           flags:[ENRMMd4cFlags defaultFlags]
                                                                           isGFM:YES];
    for (MarkdownASTNode *node in @[ document, document.children.firstObject ]) {
      NSString *copy = markdownFromASTNode(node);
      NSString *expected = [NSString stringWithFormat:@"- %@first", task];
      XCTAssertTrue([copy containsString:expected], @"%@", copy);
      XCTAssertTrue([copy containsString:@"| H |\n  | --- |"], @"%@", copy);
      XCTAssertTrue([copy containsString:@"| C |"], @"%@", copy);
    }
  }
}

- (void)testSerializedTableCellsKeepLineEndingEntities
{
  // Literal pipes and decoded line endings must not introduce table boundaries.
  NSArray<NSArray<NSString *> *> *cases = @[
    @[ @"one&#10;two", @"one&#10;two" ],
    @[ @"one&NewLine;two", @"one&#10;two" ],
    @[ @"one&#13;two", @"one&#13;two" ],
    @[ @"one&#13;&#10;two", @"one&#13;&#10;two" ],
    @[ @"a\\\\&#10;b", @"a\\\\&#10;b" ],
    @[ @"one<br>two", @"one\\<br\\>two" ],
    @[ @"left\\|right", @"left\\|right" ],
    @[ @"**left\\|right**", @"**left\\|right**" ],
    @[ @"`left\\|right`", @"`left\\|right`" ],
    @[ @"[left\\|right](https://example.com)", @"[left\\|right](https://example.com)" ],
  ];
  NSMutableString *markdown = [NSMutableString stringWithString:@"| h |\n|---|\n"];
  for (NSArray<NSString *> *pair in cases)
    [markdown appendFormat:@"| %@ |\n", pair[0]];
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  MarkdownASTNode *table = ast.children.firstObject;
  XCTAssertEqual(table.type, MarkdownNodeTypeTable);
  NSArray<MarkdownASTNode *> *rows = table.children.lastObject.children;
  XCTAssertEqual(rows.count, cases.count);
  for (NSUInteger i = 0; i < MIN(rows.count, cases.count); i++)
    XCTAssertEqualObjects(markdownFromTableCellNode(rows[i].children.firstObject), cases[i][1], @"%@", cases[i][0]);
}

@end
