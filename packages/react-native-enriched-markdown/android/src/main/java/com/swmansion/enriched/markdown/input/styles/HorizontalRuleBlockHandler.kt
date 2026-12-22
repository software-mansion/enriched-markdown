package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputHorizontalRuleSpan
import kotlin.math.roundToInt

class HorizontalRuleBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.HORIZONTAL_RULE

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> {
    val height = style.thematicBreakHeight * density
    return listOf(
      InputHorizontalRuleSpan(
        style.thematicBreakColor,
        if (height > 0f) height.coerceAtLeast(1f) else 0f,
        (style.thematicBreakMarginTop * density).roundToInt(),
        (style.thematicBreakMarginBottom * density).roundToInt(),
      ),
    )
  }

  override fun spanClasses(): List<Class<*>> = listOf(InputHorizontalRuleSpan::class.java)
}
