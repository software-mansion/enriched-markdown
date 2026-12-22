package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputListItemSpacingSpan

/**
 * A block handler owns how its [BlockType] styles its paragraph. Its markdown
 * marker is derived by the shared input core from the range's type, level and
 * ordinal, not by the handler. Mirrors [StyleHandler] for the inline
 * pipeline. Parser recognition is NOT handler-driven: it lives in
 * [com.swmansion.enriched.markdown.input.formatting.InputParser]'s central
 * `nodeTypeToBlockType` map, exactly as `nodeTypeToStyleType` does for inline
 * styles — a new block type adds one entry there plus one handler here.
 *
 * Block spans are paragraph-scoped and applied over the block's whole line range
 * by [com.swmansion.enriched.markdown.input.formatting.InputFormatter]. Unlike
 * inline [StyleHandler.createSpans] (which returns `CharacterStyle`), a block
 * handler returns `List<Any>` so it can mix character spans (a heading's
 * metric/size span) with paragraph spans (a list item's `LeadingMarginSpan` and
 * line-spacing span).
 *
 * These signatures are designed to cover headings AND list items.
 */
interface BlockHandler {
  val blockType: BlockType

  /**
   * Whether Enter continues the block onto the next line (a list item) rather
   * than ending it (a heading). Keeps Enter behavior handler-driven.
   */
  val continuesOnNewline: Boolean
    get() = false

  /** Span priority for this block's spans; a higher one lets inline spans override them. */
  val spanPriority: Int
    get() = 0

  /**
   * Spans to apply over the block's line range. Returned spans are tagged with
   * [com.swmansion.enriched.markdown.input.formatting.MarkdownSpan] so the
   * formatter can clean up only spans it created. A heading raises the font
   * size; a list item sets a leading margin and a marker. May be empty.
   */
  fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any>

  fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
    startsRun: Boolean,
    endsRun: Boolean,
  ): List<Any> = createSpans(blockRange, style, bodyTextAttributes)

  /** Span classes this handler produces, for cleanup/identity (mirrors [StyleHandler.spanClasses]). */
  fun spanClasses(): List<Class<*>>
}

internal fun listItemSpans(
  marker: Any,
  style: InputFormatterStyle,
  density: Float,
): List<Any> {
  val spacingPx = (style.listItemSpacing * density).toInt()
  return if (spacingPx > 0) listOf(marker, InputListItemSpacingSpan(spacingPx)) else listOf(marker)
}
