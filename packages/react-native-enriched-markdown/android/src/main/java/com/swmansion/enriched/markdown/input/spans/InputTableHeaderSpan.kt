package com.swmansion.enriched.markdown.input.spans

import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

class InputTableHeaderSpan(
  val textColor: Int?,
) : MetricAffectingSpan(),
  MarkdownSpan {
  override fun updateDrawState(tp: TextPaint) {
    applyFont(tp)
    textColor?.let { tp.color = it }
  }

  override fun updateMeasureState(tp: TextPaint) = applyFont(tp)

  companion object {
    fun applyFont(paint: Paint) {
      val italic = (paint.typeface?.style ?: 0) and Typeface.ITALIC
      paint.typeface = Typeface.create(paint.typeface, italic or Typeface.BOLD)
    }
  }
}
