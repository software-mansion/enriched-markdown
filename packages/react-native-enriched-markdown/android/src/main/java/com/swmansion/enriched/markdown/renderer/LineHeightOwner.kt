package com.swmansion.enriched.markdown.renderer

import com.swmansion.enriched.markdown.styles.BaseBlockStyle
import com.swmansion.enriched.markdown.styles.LineHeightMode
import com.swmansion.enriched.markdown.styles.StyleConfig

/*
 * Which block's line height nested text takes, as on iOS: a github quote's, else the innermost
 * list's, else a quote's, else the block's own. A quote without a line height doesn't count.
 */

private fun BlockStyleContext.quoteContainer(style: StyleConfig): BaseBlockStyle? =
  style.blockquoteStyle.takeIf { isInQuoteContainer && it.lineHeight > 0f }

/** The block whose line height replaces a list's, or null if the list keeps its own. */
fun BlockStyleContext.listLineHeightOwner(style: StyleConfig): BaseBlockStyle? = quoteContainer(style)

/** The block whose line height replaces that of a quote in the current block, or null. */
fun BlockStyleContext.quoteLineHeightOwner(style: StyleConfig): BaseBlockStyle? =
  quoteContainer(style) ?: style.listStyle.takeIf { listDepth > 0 }

/** The block whose line height replaces that of a heading in the current block, or null. */
fun BlockStyleContext.headingLineHeightOwner(style: StyleConfig): BaseBlockStyle? =
  quoteLineHeightOwner(style) ?: style.blockquoteStyle.takeIf { blockquoteDepth > 0 && it.lineHeight > 0f }

/**
 * Whether a block sets its own line height inside (or around) its [owner]. Two minimum line
 * heights are both floors, so they can overlap. Overlapping spans have no reliable order, so an
 * exact line height must be the only one on its lines: if either is exact, only the owner's is set.
 */
fun BaseBlockStyle.setsLineHeightUnder(owner: BaseBlockStyle?): Boolean =
  owner == null || (lineHeightMode == LineHeightMode.MINIMUM && owner.lineHeightMode == LineHeightMode.MINIMUM)
