#import "ENRMUIKit.h"
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

// GitHub admonition/alert header assets shared with Android and web.
//
// The `d` path strings live in ENRMAdmonitionIcons.m and are taken verbatim from
// @primer/octicons (16x16 viewBox); they MUST stay byte-identical across:
//   - iOS:     this file
//   - Android: android/.../segments/AdmonitionIcons.kt
//   - Web:     src/web/renderers/admonitionIcons.ts
extern const CGFloat ENRMAdmonitionIconViewBox;

// CGPath for the octicon of the given admonition type ("note", "tip",
// "important", "warning", "caution"), in the 16x16 icon space. NULL for unknown
// types. The returned path is cached and owned by the module; do not release.
CGPathRef _Nullable ENRMAdmonitionIconPath(NSString *type);

// Draws an admonition's header in `rect`, in `tint`: the icon of `type` at the
// leading edge and `title` after it, both centered vertically. The title is one
// line, cut at its end, and is skipped when empty.
void ENRMDrawAdmonitionHeader(NSString *type, NSString *_Nullable title, RCTUIColor *tint, UIFont *titleFont,
                              CGFloat iconSize, CGRect rect, BOOL rtl);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
