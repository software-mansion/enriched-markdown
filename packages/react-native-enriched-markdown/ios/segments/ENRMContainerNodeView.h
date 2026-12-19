#pragma once

#import "ENRMUIKit.h"
#import "RenderedMarkdownSegment.h"
#import "SegmentViewRegistry.h"
#import "StyleConfig.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * Reusable host view for an AST branch node that holds a vertical stack of block
 * children (currently every blockquote; the analogue of Android's
 * ContainerNodeView). It owns the machinery shared by such hosts: reconciling a
 * list of ENRMRenderedSegment into real child views by signature via
 * ENRMSegmentReconciler + a per-kind ENRMSegmentViewRegistry the subclass
 * supplies, stacking them vertically with per-segment margins, and reporting the
 * total height (including its own content insets).
 *
 * Layout honors contentInsets so a subclass can inset its children (e.g. a
 * blockquote's border/gap/padding): children are laid out at width minus the
 * horizontal insets, starting at (insets.left, insets.top). Per-kind margins are
 * read from the config exactly as the root view's layout applies them.
 *
 * Streaming inside a container is treated as static: no fade/tail animation and
 * no pending-code-fence sync. A content change re-signs the whole subtree, so
 * the outer reconciler still reuses the container view by signature.
 */
@interface ENRMContainerNodeView : RCTUIView

@property (nonatomic, strong) StyleConfig *config;

// Set by a subclass before applySegments:reset:. The reconcile/layout loop is
// identical across hosts; only the child view construction varies per registry.
@property (nonatomic, strong) ENRMSegmentViewRegistry *segmentViewRegistry;

// Inset applied to all children. A plain container leaves this zero.
@property (nonatomic, assign) UIEdgeInsets contentInsets;

// The width this container will be laid out at, set before its first children when it is known (0
// otherwise). New text children are sized to the content width before their first text, so that text
// is laid out once. A hint: a wrong width costs one more layout pass, never a wrong layout.
@property (nonatomic, assign) CGFloat preparedOuterWidth;

// The width new text children will be measured at: the bounds width, or preparedOuterWidth before the
// container is framed, less the content insets. 0 when neither is known, or the insets take it all.
@property (nonatomic, readonly) CGFloat preparedContentWidth;

// Whether the last child contributes its trailing bottom margin.
@property (nonatomic, assign) BOOL allowTrailingMargin;

// The current child views in document order.
@property (nonatomic, readonly) NSArray<RCTUIView *> *segmentViews;

// Reconciles the current child views against renderedSegments, attaching and
// removing subviews as needed. Requests a re-layout.
- (void)applySegments:(NSArray<ENRMRenderedSegment *> *)renderedSegments reset:(BOOL)reset;

// Total laid-out height for the current children at contentWidth (inner width,
// i.e. bounds width minus horizontal insets), including the vertical insets.
- (CGFloat)computeContentHeightForWidth:(CGFloat)contentWidth;

// Frames the children in the current bounds now, and those of nested containers, as the next layout
// pass would: for a host that moves what they draw before that pass (EnrichedMarkdown's
// updateDrawnSegments after a width change).
- (void)frameChildren;

@end

__BEGIN_DECLS
NSArray<RCTUIView *> *ENRMDescendantSegmentViews(NSArray<RCTUIView *> *segments);
__END_DECLS

NS_ASSUME_NONNULL_END
