#import "ENRMTextTiles.h"
#import "ENRMCapture.h"
#import "TextViewLayoutManager.h"
#import <QuartzCore/QuartzCore.h>

#if !TARGET_OS_OSX
// A fading line redraws its tile and every tile below it, many times a second: a smaller tile redraws
// less text and fewer images. Smaller still, each tile's fixed cost and overdraw outweigh it.
static const CGFloat kENRMTextTileHeight = 256;
// Backgrounds can reach past the lines they belong to (a code block's padding below its last line):
// a tile looks this far beyond its rect for the glyphs to draw, and an edit redraws from this far
// above it.
static const CGFloat kENRMTextTileOverdraw = 64;
static void *kENRMCanvasBoundsContext = &kENRMCanvasBoundsContext;

/// One tile of the text: draws the glyphs in its rect with the text view's layout manager, as the
/// text view's own canvas does.
@interface ENRMTextTileView : UIView
@property (nonatomic, weak) UITextView *textView;
@property (nonatomic, weak) ENRMStreamingEffects *effects;
@end

// The display link's target: it would retain the tiles.
@interface ENRMEffectsTicker : NSObject
@property (nonatomic, weak) ENRMTextTiles *tiles;
@end

// Draws the text view's text in `rect` of `view`'s space into the current context, as its canvas does.
static void ENRMDrawText(UITextView *textView, ENRMStreamingEffects *effects, UIView *view, CGRect rect);

@implementation ENRMTextTileView

- (instancetype)initWithFrame:(CGRect)frame
{
  if (self = [super initWithFrame:frame]) {
    self.opaque = NO;
    self.backgroundColor = [UIColor clearColor];
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.contentMode = UIViewContentModeTopLeft;
  }
  return self;
}

- (void)drawRect:(CGRect)rect
{
  UITextView *textView = self.textView;
  if (textView != nil) {
    ENRMDrawText(textView, self.effects, self, rect);
  }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
  // UIKit redraws its own canvas on a dark mode change, not these.
  [super traitCollectionDidChange:previousTraitCollection];
  if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
    [self setNeedsDisplay];
  }
}

@end

static void ENRMDrawObject(NSLayoutManager *layoutManager, NSUInteger index, CGPoint origin, CGFloat opacity)
{
  NSRange glyphs = [layoutManager glyphRangeForCharacterRange:NSMakeRange(index, 1) actualCharacterRange:NULL];
  if (opacity <= 0 || glyphs.length == 0) {
    return;
  }
  if (opacity >= 1) {
    [layoutManager drawGlyphsForGlyphRange:glyphs atPoint:origin];
    return;
  }
  CGRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:NULL];
  CGFloat left = CGRectGetMinX(line) + [layoutManager locationForGlyphAtIndex:glyphs.location].x;
  CGSize size = [layoutManager attachmentSizeForGlyphAtIndex:glyphs.location];
  CGRect bounds = CGRectMake(left, CGRectGetMinY(line), size.width, CGRectGetHeight(line));
  bounds = CGRectOffset(ENRMDrawnRect(layoutManager, bounds), origin.x, origin.y);
  CGContextRef context = UIGraphicsGetCurrentContext();
  CGContextSaveGState(context);
  CGContextClipToRect(context, CGRectIntegral(CGRectInset(bounds, 0, -MAX(0, size.height))));
  CGContextSetAlpha(context, opacity);
  CGContextBeginTransparencyLayer(context, NULL);
  [layoutManager drawGlyphsForGlyphRange:glyphs atPoint:origin];
  CGContextEndTransparencyLayer(context);
  CGContextRestoreGState(context);
}

// The animated characters in the effects' colors, consecutive ones of one color in one go. A color is
// found once for each stretch of one look and one own color (a chunk's words), not for each character.
static void ENRMDrawAnimatedGlyphs(UITextView *textView, ENRMStreamingEffects *effects, NSRange glyphs, CGPoint origin,
                                   CFTimeInterval time)
{
  TextViewLayoutManager *layoutManager = (TextViewLayoutManager *)textView.layoutManager;
  NSTextStorage *storage = textView.textStorage;
  NSString *string = storage.string;
  NSRange characters = [layoutManager characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
  CGContextRef context = UIGraphicsGetCurrentContext();
  NSUInteger runStart = characters.location;
  UIColor *runColor = nil;
  NSUInteger index = characters.location;
  while (index <= NSMaxRange(characters)) {
    UIColor *color = nil;
    BOOL isObject = NO;
    BOOL isHidden = NO;
    NSRange stretch = NSMakeRange(index, 0);
    if (index < NSMaxRange(characters)) {
      NSRange ownRange;
      UIColor *own = [storage attribute:NSForegroundColorAttributeName atIndex:index effectiveRange:&ownRange]
                         ?: UIColor.labelColor;
      NSRange attachmentRange;
      isObject = [storage attribute:NSAttachmentAttributeName atIndex:index effectiveRange:&attachmentRange] != nil;
      NSUInteger end = MIN(NSMaxRange(ownRange), [effects lookEndForCharacterAtIndex:index]);
      end = MIN(end, NSMaxRange(attachmentRange));
      // A character sequence stays whole, in the look of its first character.
      end = MAX(end, NSMaxRange([string rangeOfComposedCharacterSequenceAtIndex:MAX(end, index + 1) - 1]));
      if (isObject) {
        end = index + 1;
        isHidden = CGColorGetAlpha(own.CGColor) <= 0;
      } else {
        color = [effects colorForCharacterAtIndex:index ownColor:own time:time];
      }
      stretch = NSMakeRange(index, end - index);
    }
    if (runColor != nil && ![color isEqual:runColor]) {
      CGFloat alpha = 0;
      [runColor getRed:NULL green:NULL blue:NULL alpha:&alpha];
      NSRange runGlyphs = [layoutManager glyphRangeForCharacterRange:NSMakeRange(runStart, index - runStart)
                                                actualCharacterRange:NULL];
      if (alpha > 0 && runGlyphs.length > 0) {
        CGContextSaveGState(context);
        CGContextSetAlpha(context, alpha);
        [layoutManager drawGlyphsForGlyphRange:runGlyphs atPoint:origin color:[runColor colorWithAlphaComponent:1]];
        CGContextRestoreGState(context);
      }
      runColor = nil;
    }
    if (isObject && !isHidden) {
      ENRMDrawObject(layoutManager, index, origin, [effects objectOpacityAtIndex:index time:time]);
    }
    if (runColor == nil) {
      runStart = index;
      runColor = color;
    }
    if (stretch.length == 0) {
      break;
    }
    // A stretch reaching past the range still ends the last run.
    index = MIN(NSMaxRange(stretch), NSMaxRange(characters));
  }
}

static void ENRMDrawText(UITextView *textView, ENRMStreamingEffects *effects, UIView *view, CGRect rect)
{
  NSLayoutManager *layoutManager = textView.layoutManager;
  CGPoint viewOrigin = [view convertPoint:CGPointZero toView:textView];
  CGPoint origin =
      CGPointMake(textView.textContainerInset.left - viewOrigin.x, textView.textContainerInset.top - viewOrigin.y);
  CGRect lookup = CGRectInset(rect, 0, -kENRMTextTileOverdraw);
  NSRange glyphs = [layoutManager glyphRangeForBoundingRect:CGRectOffset(lookup, -origin.x, -origin.y)
                                            inTextContainer:textView.textContainer];
  if (glyphs.length == 0) {
    return;
  }
  CFTimeInterval now = CACurrentMediaTime();
  if ([layoutManager isKindOfClass:[TextViewLayoutManager class]]) {
    [(TextViewLayoutManager *)layoutManager drawBackgroundForGlyphRange:glyphs atPoint:origin effects:effects time:now];
  } else {
    [layoutManager drawBackgroundForGlyphRange:glyphs atPoint:origin];
  }
  NSRange animated = effects != nil ? [effects animatedRangeAt:now] : NSMakeRange(NSNotFound, 0);
  NSRange shown = animated.location == NSNotFound || ![layoutManager isKindOfClass:[TextViewLayoutManager class]]
                      ? NSMakeRange(NSNotFound, 0)
                      : NSIntersectionRange(glyphs, [layoutManager glyphRangeForCharacterRange:animated
                                                                          actualCharacterRange:NULL]);
  if (shown.location == NSNotFound || shown.length == 0) {
    [layoutManager drawGlyphsForGlyphRange:glyphs atPoint:origin];
    return;
  }
  if (shown.location > glyphs.location) {
    [layoutManager drawGlyphsForGlyphRange:NSMakeRange(glyphs.location, shown.location - glyphs.location)
                                   atPoint:origin];
  }
  if (NSMaxRange(glyphs) > NSMaxRange(shown)) {
    [layoutManager drawGlyphsForGlyphRange:NSMakeRange(NSMaxRange(shown), NSMaxRange(glyphs) - NSMaxRange(shown))
                                   atPoint:origin];
  }
  ENRMDrawAnimatedGlyphs(textView, effects, shown, origin, now);
}

/// The view the tiles sit in. A capture that renders the layer tree as it is (renderInContext:) would
/// find text only near the screen: its layer draws the whole text into the capture instead.
@interface ENRMTextTileHostView : UIView
@property (nonatomic, weak) UITextView *textView;
@property (nonatomic, weak) ENRMStreamingEffects *effects;
@end

@interface ENRMTextTileHostLayer : CALayer
@end

@implementation ENRMTextTileHostView

+ (Class)layerClass
{
  return [ENRMTextTileHostLayer class];
}

@end

@implementation ENRMTextTileHostLayer

- (void)renderInContext:(CGContextRef)context
{
  ENRMTextTileHostView *view = (ENRMTextTileHostView *)self.delegate;
  UITextView *textView = [view isKindOfClass:[ENRMTextTileHostView class]] ? view.textView : nil;
  // TextKit is main thread only: elsewhere the capture gets the tiles as they are.
  if (textView == nil || !NSThread.isMainThread) {
    [super renderInContext:context];
    return;
  }
  CGRect rect = CGRectIntersection(self.bounds, CGContextGetClipBoundingBox(context));
  if (self.hidden || CGRectIsNull(rect) || CGRectIsEmpty(rect)) {
    return;
  }
  // In the view's appearance, as drawRect: draws, not the caller's.
  [view.traitCollection performAsCurrentTraitCollection:^{
    UIGraphicsPushContext(context);
    ENRMDrawText(textView, view.effects, view, rect);
    UIGraphicsPopContext();
  }];
}

@end

@implementation ENRMEffectsTicker

- (void)tick:(CADisplayLink *)link
{
  [self.tiles streamingEffectsChanged];
}

@end

@interface ENRMTextTiles () <ENRMCaptureParticipant>
@end

@implementation ENRMTextTiles {
  ENRMStreamingEffects *_streamingEffects;
  CADisplayLink *_effectsLink;
  // The first character the last frame animated, redrawn once more as it settles.
  NSUInteger _animatedFrom;
  __weak UITextView *_textView;
  // UIKit's text container view, and the canvas in it.
  __weak UIView *_containerView;
  __weak UIView *_canvas;
  CALayer *_observedCanvasLayer;
  // The tiles sit in the container view, above the canvas: where the canvas draws, under UIKit's
  // selection and highlight views.
  UIView *_tileHost;
  NSMutableDictionary<NSNumber *, ENRMTextTileView *> *_tiles;
  CGFloat _tileWidth;
  CGRect _drawnRect;
  // What to redraw from, found once the text storage is done editing (layout).
  NSUInteger _redrawFromCharacter;
  NSUInteger _redrawFromGlyph;
  // The part of the text a hooked capture shows (ENRMCapture; the text view's space), CGRectNull
  // when none: the tiles cover it as well while the capture is in progress.
  CGRect _capturedRect;
  NSInteger _captures;
  BOOL _hasDrawnRect;
}

- (instancetype)initWithTextView:(UITextView *)textView
{
  if (self = [super init]) {
    _textView = textView;
    _redrawFromCharacter = NSNotFound;
    _redrawFromGlyph = NSNotFound;
    _streamingEffects = [[ENRMStreamingEffects alloc] init];
    _animatedFrom = NSNotFound;
    _capturedRect = CGRectNull;
  }
  return self;
}

- (ENRMStreamingEffects *)streamingEffects
{
  return _streamingEffects;
}

- (void)streamingEffectsChanged
{
  UITextView *textView = _textView;
  NSRange animated = [_streamingEffects animatedRangeAt:CACurrentMediaTime()];
  NSUInteger from = MIN(animated.location, _animatedFrom);
  _animatedFrom = animated.location;
  NSUInteger length = textView.textStorage.length;
  if (from != NSNotFound && length > 0) {
    NSUInteger glyph = [textView.layoutManager glyphIndexForCharacterAtIndex:MIN(from, length - 1)];
    // A frame with no edit pending redraws the tiles at once, without laying the text view out.
    BOOL editPending = _redrawFromCharacter != NSNotFound || _redrawFromGlyph != NSNotFound;
    CGFloat y = editPending ? -1 : [self laidOutYForGlyphAtIndex:glyph];
    if (y >= 0) {
      [self setTilesNeedDisplayFromY:y];
    } else {
      [self setNeedsDisplayFromGlyphIndex:glyph];
    }
  }
  // Off a window nothing is seen: the text view starts the link again when it is back on one.
  if (![_streamingEffects changesOverTimeAt:CACurrentMediaTime()] || textView.window == nil) {
    [_effectsLink invalidate];
    _effectsLink = nil;
  } else if (_effectsLink == nil) {
    ENRMEffectsTicker *ticker = [[ENRMEffectsTicker alloc] init];
    ticker.tiles = self;
    _effectsLink = [CADisplayLink displayLinkWithTarget:ticker selector:@selector(tick:)];
    // A fade or a settling gradient looks the same at 60 Hz, and ProMotion would redraw twice as often.
    _effectsLink.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    [_effectsLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
  }
}

- (void)dealloc
{
  [_effectsLink invalidate];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [_observedCanvasLayer removeObserver:self forKeyPath:@"bounds" context:kENRMCanvasBoundsContext];
}

// UIKit sizes the canvas to the frame again whenever it lays it out, so its bounds are observed.
// Only the canvas: UIKit maps touches (dragging a selection handle) and places the edit menu through
// the container view around it, and its selection geometry is empty while the container is hidden.
- (void)collapseCanvas
{
  UIView *canvas = _canvas;
  if (canvas != nil && canvas.superview == _containerView && canvas.frame.size.height != 0) {
    CGRect frame = canvas.frame;
    frame.size.height = 0;
    canvas.frame = frame;
  }
}

// The canvas is found by private class name, so an app can turn the tiles off without a release
// of this library if a future iOS draws differently: set EnrichedMarkdownDisableTextTiles to YES in
// its Info.plist, and text views draw their whole text as UIKit does.
static BOOL ENRMTextTilesDisabled(void)
{
  static BOOL disabled;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    disabled = [[[NSBundle mainBundle] objectForInfoDictionaryKey:@"EnrichedMarkdownDisableTextTiles"] boolValue];
  });
  return disabled;
}

- (BOOL)prepareTiles
{
  if (ENRMTextTilesDisabled()) {
    return NO;
  }
  UITextView *textView = _textView;
  if (_canvas != nil && _containerView.superview == textView && _canvas.superview == _containerView) {
    return YES;
  }
  _containerView = nil;
  _canvas = nil;
  Class containerClass = NSClassFromString(@"_UITextContainerView");
  Class canvasClass = NSClassFromString(@"_UITextViewCanvasView");
#if DEBUG
  static dispatch_once_t missingClassOnce;
  dispatch_once(&missingClassOnce, ^{
    if (containerClass == nil || canvasClass == nil) {
      NSLog(@"[EnrichedMarkdown] UIKit has no _UITextContainerView or _UITextViewCanvasView: long texts draw whole.");
    }
  });
#endif
  for (UIView *subview in textView.subviews) {
    if (containerClass != nil && [subview isKindOfClass:containerClass]) {
      _containerView = subview;
      break;
    }
  }
  for (UIView *subview in _containerView.subviews) {
    if (canvasClass != nil && [subview isKindOfClass:canvasClass]) {
      _canvas = subview;
      break;
    }
  }
  if (_canvas == nil) {
    return NO;
  }
  [self collapseCanvas];
  if (_observedCanvasLayer != _canvas.layer) {
    [_observedCanvasLayer removeObserver:self forKeyPath:@"bounds" context:kENRMCanvasBoundsContext];
    _observedCanvasLayer = _canvas.layer;
    [_observedCanvasLayer addObserver:self forKeyPath:@"bounds" options:0 context:kENRMCanvasBoundsContext];
  }
  if (_tiles == nil) {
    ENRMCaptureAddParticipant(self);
    _tiles = [NSMutableDictionary dictionary];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(textStorageDidProcessEditing:)
                                                 name:NSTextStorageDidProcessEditingNotification
                                               object:textView.textStorage];
  }
  return YES;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context
{
  if (context != kENRMCanvasBoundsContext) {
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    return;
  }
  [self collapseCanvas];
}

- (ENRMCaptureCoverage)beginCaptureOfView:(UIView *)view
{
  UITextView *textView = _textView;
  // Nil only when the tiles are off: a text past the margin has none, and a capture of it draws some.
  if (_tiles == nil || textView.window != view.window || ![textView isDescendantOfView:view]) {
    return ENRMCaptureCoverageNone;
  }
  CGRect shown = CGRectIntersection([view convertRect:view.bounds toView:textView], textView.bounds);
  if (CGRectIsEmpty(shown)) {
    return ENRMCaptureCoverageNone;
  }
  _captures++;
  _capturedRect = CGRectUnion(_capturedRect, shown);
  BOOL added = [self layoutTiles];
  added = [self notifyShownRectChanged] || added;
  return added ? ENRMCaptureCoverageAdded : ENRMCaptureCoverageDrawn;
}

// A capture inside another one (a view capturing itself as it draws) ends with the outer one.
- (void)endCapture
{
  if (--_captures == 0) {
    _capturedRect = CGRectNull;
    [self layoutTiles];
    [self notifyShownRectChanged];
  }
}

- (void)setDrawnRect:(CGRect)rect
{
  _drawnRect = rect;
  _hasDrawnRect = YES;
  [self layoutTiles];
  [self notifyShownRectChanged];
}

- (CGRect)shownRect
{
  // Without tiles (turned off, or no canvas to find) the text view draws all of its text, and a
  // capture can't widen this: everything counts as shown.
  if (!_hasDrawnRect || _tiles == nil) {
    return CGRectInfinite;
  }
  CGRect drawn = CGRectIsEmpty(_drawnRect) ? CGRectNull : _drawnRect;
  return CGRectUnion(drawn, _capturedRect);
}

- (BOOL)notifyShownRectChanged
{
  return _shownRectChanged != nil && _shownRectChanged();
}

- (void)layout
{
  // UIKit may make its canvas only after the first drawn rect, or make a new one.
  BOOL hadTiles = _tiles != nil;
  [self layoutTiles];
  if (!hadTiles && _tiles != nil) {
    [self notifyShownRectChanged];
  }
  [self redrawEditedTiles];
  // Effects that began before the text view was in a window animate once it is.
  if (_effectsLink == nil && [_streamingEffects changesOverTimeAt:CACurrentMediaTime()]) {
    [self streamingEffectsChanged];
  }
}

// Tiles for the drawn rect, in tile height steps: kept while it moves, made as it reaches them.
// Returns whether a tile was made or moved.
- (BOOL)layoutTiles
{
  if (![self prepareTiles]) {
    return NO;
  }
  BOOL changed = NO;
  UITextView *textView = _textView;
  if (_tileHost == nil) {
    ENRMTextTileHostView *host = [[ENRMTextTileHostView alloc] init];
    host.textView = textView;
    host.effects = _streamingEffects;
    host.userInteractionEnabled = NO;
    host.accessibilityElementsHidden = YES;
    _tileHost = host;
  }
  if (_tileHost.superview != _containerView) {
    [_containerView insertSubview:_tileHost aboveSubview:_canvas];
  }
  _tileHost.frame = _containerView.bounds;
  CGFloat width = textView.bounds.size.width;
  if (width != _tileWidth) {
    for (ENRMTextTileView *tile in _tiles.allValues) {
      [tile removeFromSuperview];
    }
    [_tiles removeAllObjects];
    _tileWidth = width;
  }
  CGFloat height = textView.bounds.size.height;
  // Bounding the drawn and captured rects, the tiles also fill a gap between them.
  CGRect drawn = CGRectIsEmpty(_drawnRect) ? CGRectNull : _drawnRect;
  CGRect rect = CGRectIntersection(CGRectUnion(drawn, _capturedRect), CGRectMake(0, 0, width, height));
  NSInteger first = 0;
  NSInteger end = 0;
  if (!CGRectIsNull(rect) && rect.size.height > 0 && width > 0) {
    first = (NSInteger)floor(CGRectGetMinY(rect) / kENRMTextTileHeight);
    end = (NSInteger)ceil(CGRectGetMaxY(rect) / kENRMTextTileHeight);
  }
  for (NSNumber *index in _tiles.allKeys) {
    if (index.integerValue < first || index.integerValue >= end) {
      [_tiles[index] removeFromSuperview];
      [_tiles removeObjectForKey:index];
    }
  }
  for (NSInteger index = first; index < end; index++) {
    // In the text view's space; the last tile ends with the text, and a growing text grows it.
    CGFloat tileTop = index * kENRMTextTileHeight;
    CGRect frame = [textView convertRect:CGRectMake(0, tileTop, width, MIN(kENRMTextTileHeight, height - tileTop))
                                  toView:_tileHost];
    ENRMTextTileView *tile = _tiles[@(index)];
    if (tile == nil) {
      tile = [[ENRMTextTileView alloc] initWithFrame:frame];
      tile.textView = textView;
      tile.effects = _streamingEffects;
      [_tileHost addSubview:tile];
      _tiles[@(index)] = tile;
      changed = YES;
    } else if (!CGRectEqualToRect(tile.frame, frame)) {
      tile.frame = frame;
      [tile setNeedsDisplay];
      changed = YES;
    }
  }
  return changed;
}

// Redraws the tiles from `y` (the text view's space) down: an edit moves the text below it.
- (void)setTilesNeedDisplayFromY:(CGFloat)y
{
  UITextView *textView = _textView;
  for (ENRMTextTileView *tile in _tiles.allValues) {
    if (CGRectGetMaxY([_tileHost convertRect:tile.frame toView:textView]) > y - kENRMTextTileOverdraw) {
      [tile setNeedsDisplay];
    }
  }
}

// Where the line holding `glyphIndex` starts in the text view, if it is laid out; -1 when it is not.
- (CGFloat)laidOutYForGlyphAtIndex:(NSUInteger)glyphIndex
{
  UITextView *textView = _textView;
  NSLayoutManager *layoutManager = textView.layoutManager;
  if (glyphIndex >= layoutManager.numberOfGlyphs) {
    return -1;
  }
  CGRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyphIndex
                                                effectiveRange:NULL
                                       withoutAdditionalLayout:YES];
  return CGRectIsEmpty(line) ? -1 : CGRectGetMinY(line) + textView.textContainerInset.top;
}

// Called while the text storage edits too: the tiles are found in layout, where glyphs can be made.
- (void)setNeedsDisplayFromGlyphIndex:(NSUInteger)glyphIndex
{
  if (_tiles.count > 0) {
    _redrawFromGlyph = MIN(_redrawFromGlyph, glyphIndex);
    [_textView setNeedsLayout];
  }
}

- (void)setNeedsDisplayFromCharacterIndex:(NSUInteger)characterIndex
{
  if (_tiles.count > 0) {
    _redrawFromCharacter = MIN(_redrawFromCharacter, characterIndex);
    [_textView setNeedsLayout];
  }
}

- (void)textStorageDidProcessEditing:(NSNotification *)notification
{
  [self setNeedsDisplayFromCharacterIndex:((NSTextStorage *)notification.object).editedRange.location];
}

// Redraws what edits and display invalidations touched since the last layout: from the first line
// either touched, or the first one the layout dropped, down.
- (void)redrawEditedTiles
{
  if (_redrawFromCharacter == NSNotFound && _redrawFromGlyph == NSNotFound) {
    return;
  }
  UITextView *textView = _textView;
  NSLayoutManager *layoutManager = textView.layoutManager;
  NSUInteger length = textView.textStorage.length;
  NSUInteger glyph = _redrawFromGlyph;
  if (_redrawFromCharacter != NSNotFound && length > 0) {
    glyph = MIN(glyph, [layoutManager glyphIndexForCharacterAtIndex:MIN(_redrawFromCharacter, length - 1)]);
  }
  _redrawFromCharacter = NSNotFound;
  _redrawFromGlyph = NSNotFound;
  CGFloat y = glyph != NSNotFound ? [self laidOutYForGlyphAtIndex:glyph] : -1;
  NSUInteger firstUnlaid = layoutManager.firstUnlaidGlyphIndex;
  if (firstUnlaid < layoutManager.numberOfGlyphs) {
    CGFloat unlaidY = firstUnlaid > 0 ? [self laidOutYForGlyphAtIndex:firstUnlaid - 1] : 0;
    y = y < 0 ? unlaidY : MIN(y, MAX(unlaidY, 0));
  }
  [self setTilesNeedDisplayFromY:MAX(y, 0)];
}

@end
#endif
