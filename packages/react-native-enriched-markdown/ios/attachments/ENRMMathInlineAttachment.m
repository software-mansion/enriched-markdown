#import "ENRMImageDownloader.h"
#import "ENRMMathFallback.h"
#import "ENRMMathInlineAttachmentShared.h"

#if ENRICHED_MARKDOWN_MATH

#if SWIFT_PACKAGE
@import ReactNativeEnrichedMarkdownMath;
#elif __has_include("ReactNativeEnrichedMarkdown-Swift.h")
#import "ReactNativeEnrichedMarkdown-Swift.h"
#elif __has_include(<ReactNativeEnrichedMarkdown/ReactNativeEnrichedMarkdown-Swift.h>)
#import <ReactNativeEnrichedMarkdown/ReactNativeEnrichedMarkdown-Swift.h>
#endif

#if !TARGET_OS_OSX

// An image of a parsed formula at a screen scale. Parsed formulas are shared (ENRMRaTeXBridge), so one
// is the same object in every text showing it, and is compared as such.
@interface ENRMMathImageKey : NSObject <NSCopying>
@end

@implementation ENRMMathImageKey {
  ENRMRaTeXRenderResult *_result;
  CGFloat _scale;
}

- (instancetype)initWithResult:(ENRMRaTeXRenderResult *)result scale:(CGFloat)scale
{
  if ((self = [super init])) {
    _result = result;
    _scale = scale;
  }
  return self;
}

- (id)copyWithZone:(NSZone *)zone
{
  return self;
}

- (BOOL)isEqual:(id)object
{
  if (![object isKindOfClass:[ENRMMathImageKey class]])
    return NO;
  ENRMMathImageKey *other = object;
  return other->_result == _result && other->_scale == _scale;
}

- (NSUInteger)hash
{
  return ((NSUInteger)(__bridge void *)_result) ^ (NSUInteger)(_scale * 31);
}

@end

// Inline formulas drawn into images, shared by the attachments showing the same formula. TextKit asks an
// attachment for its image whenever the text around it is drawn: on every mount, every streamed chunk,
// and each time a long text's tiles are drawn again as it scrolls. Each time it drew the formula anew,
// glyph by glyph, on the main thread. An image is never changed once drawn. Bounded by the bytes of
// pixels, and emptied when the app is asked to free memory (the parsed formulas empty themselves).
static NSCache<ENRMMathImageKey *, UIImage *> *ENRMMathImages(void)
{
  static NSCache *cache;
  static id observer;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    cache = [[NSCache alloc] init];
    // An inline formula at 3x is about 150 KB (250 by 20 points): this holds about a hundred.
    cache.totalCostLimit = 16 * 1024 * 1024;
    observer =
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *note) { [cache removeAllObjects]; }];
  });
  return cache;
}

#endif

@implementation ENRMMathInlineAttachment

- (CGFloat)boxHeight
{
#if !TARGET_OS_OSX
  [self prepareIfNeeded];
#endif
  return _cachedSize.height;
}

- (void)reportLatexErrorIfNeeded
{
  if (_parseFailed && !_didReportError && self.onLatexError) {
    _didReportError = YES;
    self.onLatexError(self.latex, _parseMessage ?: @"", self.displayMode);
  }
}

#if !TARGET_OS_OSX

- (void)prepareIfNeeded
{
  if (_renderResult || _fallbackSource)
    return;

  RCTUIColor *color = self.mathTextColor ?: [RCTUIColor blackColor];
  NSError *error = nil;
  ENRMRaTeXRenderResult *result = [ENRMRaTeXBridge parse:self.latex
                                             displayMode:self.displayMode
                                                fontSize:self.fontSize
                                                   color:color
                                                   error:&error];
  if (!result) {
    _parseFailed = YES;
    _parseMessage = error.localizedDescription ?: @"";
    [self reportLatexErrorIfNeeded];
    _fallbackSource = ENRMMathFallbackString(self.latex, @"$", self.fontSize, color);
    UIFont *font = [_fallbackSource attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    CGRect bounds = [_fallbackSource boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)
                                                  options:NSStringDrawingUsesLineFragmentOrigin
                                                  context:nil];
    _mathAscent = font.ascender;
    _mathDescent = -font.descender;
    _cachedSize = CGSizeMake(ceil(bounds.size.width), ceil(_mathAscent + _mathDescent));
    return;
  }

  _renderResult = result;
  _mathAscent = result.ascent;
  _mathDescent = result.descent;
  _cachedSize = CGSizeMake(ceil(result.width), ceil(result.totalHeight));
}

- (CGRect)attachmentBoundsForTextContainer:(NSTextContainer *)textContainer
                      proposedLineFragment:(CGRect)lineFragment
                             glyphPosition:(CGPoint)position
                            characterIndex:(NSUInteger)characterIndex
{
  [self prepareIfNeeded];
  return CGRectMake(0, -_mathDescent, _cachedSize.width, _cachedSize.height);
}

- (UIImage *)imageForBounds:(CGRect)imageBounds
              textContainer:(NSTextContainer *)textContainer
             characterIndex:(NSUInteger)characterIndex
{
  [self prepareIfNeeded];
  if (!_renderResult && !_fallbackSource)
    return nil;

  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.opaque = NO;

  ENRMMathImageKey *key = nil;
  if (_renderResult) {
    key = [[ENRMMathImageKey alloc] initWithResult:_renderResult scale:format.scale];
    UIImage *drawn = [ENRMMathImages() objectForKey:key];
    if (drawn)
      return drawn;
  }

  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:_cachedSize format:format];

  UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
    if (_renderResult) {
      CGContextRef ctx = rendererContext.CGContext;
      CGContextSaveGState(ctx);
      [_renderResult drawIn:ctx];
      CGContextRestoreGState(ctx);
    } else {
      [_fallbackSource drawWithRect:CGRectMake(0, 0, _cachedSize.width, _cachedSize.height)
                            options:NSStringDrawingUsesLineFragmentOrigin
                            context:nil];
    }
  }];
  if (key) {
    [ENRMMathImages() setObject:image forKey:key cost:ENRMImageByteCost(image)];
  }
  return image;
}

+ (void)clearMathCachesForTesting
{
  [ENRMMathImages() removeAllObjects];
  [ENRMRaTeXBridge clearCache];
}

#endif

@end

#endif
