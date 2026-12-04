#pragma once
#import "ENRMUIKit.h"
#import "StyleConfig.h"

typedef NS_ENUM(NSInteger, ENRMSpoilerOverlay) {
  ENRMSpoilerOverlayParticles = 0,
  ENRMSpoilerOverlaySolid,
};

#ifdef __cplusplus
extern "C" {
#endif

ENRMSpoilerOverlay ENRMSpoilerOverlayFromString(NSString *_Nullable string);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_BEGIN

#if !TARGET_OS_OSX
@interface ENRMSpoilerOverlayView : UIView
#else
@interface ENRMSpoilerOverlayView : NSView
#endif

@property (nonatomic, readonly) NSRange charRange;
@property (nonatomic, readonly) BOOL revealing;
@property (nonatomic, strong, nullable) RCTUIColor *underlyingBackgroundColor;

- (instancetype)initWithCharRange:(NSRange)charRange;

- (CGColorRef)resolveBackgroundCGColor;

- (void)animateRevealWithCompletion:(nullable dispatch_block_t)completion;

/// Set while the overlay is far from the screen (out of the part of its text view's text drawn now): it keeps covering
/// its text but stops animating, as nobody sees it. A particle overlay hides its emitter, whose
/// particles Core Animation would otherwise keep moving.
@property (nonatomic) BOOL paused;

#pragma mark - Subclass hooks

- (void)didAttachToSuperview;
- (void)didLayoutOverlay;
- (void)prepareRevealAnimation;
- (void)didChangePaused;

+ (ENRMSpoilerOverlayView *)overlayWithMode:(ENRMSpoilerOverlay)mode
                                     config:(StyleConfig *)config
                                  charRange:(NSRange)charRange;

@end

NS_ASSUME_NONNULL_END
