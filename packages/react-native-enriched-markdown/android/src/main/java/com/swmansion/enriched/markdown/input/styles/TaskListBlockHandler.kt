package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputListItemSpacingSpan
import com.swmansion.enriched.markdown.input.spans.InputTaskListMarkerSpan

class TaskListBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.TASK_LIST_ITEM

  override val continuesOnNewline: Boolean = true

  override val spanPriority: Int = 1

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> {
    val spans = mutableListOf<Any>(InputTaskListMarkerSpan(blockRange.level, blockRange.checked, style, density))
    val spacingPx = (style.listItemSpacing * density).toInt()
    if (spacingPx > 0) {
      spans.add(InputListItemSpacingSpan(spacingPx))
    }
    return spans
  }

  override fun spanClasses(): List<Class<*>> = listOf(InputTaskListMarkerSpan::class.java, InputListItemSpacingSpan::class.java)
}
