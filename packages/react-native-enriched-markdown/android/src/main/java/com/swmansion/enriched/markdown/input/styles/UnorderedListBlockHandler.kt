package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputBulletSpan
import com.swmansion.enriched.markdown.input.spans.InputListItemSpacingSpan

/**
 * Block handler for unordered (bullet) list items. One instance serves every
 * nesting depth — the 0-based depth rides in [BlockRange.level] and drives the
 * indent and marker glyph.
 */
class UnorderedListBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.UNORDERED_LIST_ITEM

  override val continuesOnNewline: Boolean = true

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> = listItemSpans(InputBulletSpan(blockRange.level, density), style, density)

  override fun spanClasses(): List<Class<*>> = listOf(InputBulletSpan::class.java, InputListItemSpacingSpan::class.java)
}
