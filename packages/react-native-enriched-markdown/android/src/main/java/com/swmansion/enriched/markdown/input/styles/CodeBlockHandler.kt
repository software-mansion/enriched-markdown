package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputCodeBlockSpan

class CodeBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.CODE_BLOCK

  override val continuesOnNewline: Boolean = true

  override val exitsOnlyAtRunEnd: Boolean = true

  override val spanPriority: Int = 1

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> = createSpans(blockRange, style, bodyTextAttributes, startsRun = true, endsRun = true)

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
    startsRun: Boolean,
    endsRun: Boolean,
  ): List<Any> = listOf(InputCodeBlockSpan(style, density, startsRun, endsRun))

  override fun spanClasses(): List<Class<*>> = listOf(InputCodeBlockSpan::class.java)
}
