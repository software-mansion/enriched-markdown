package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputBlockquoteSpan
import kotlin.math.roundToInt

class BlockquoteBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.BLOCKQUOTE

  override val continuesOnNewline: Boolean = true

  override val spanPriority: Int = 1

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> =
    listOf(
      InputBlockquoteSpan(
        style.blockquoteBorderColor,
        (style.blockquoteBorderWidth * density).roundToInt(),
        (style.blockquoteGapWidth * density).roundToInt(),
        style.blockquoteColor,
      ),
    )

  override fun spanClasses(): List<Class<*>> = listOf(InputBlockquoteSpan::class.java)
}
