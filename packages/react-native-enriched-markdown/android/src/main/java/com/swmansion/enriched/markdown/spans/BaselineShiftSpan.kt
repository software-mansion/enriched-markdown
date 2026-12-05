package com.swmansion.enriched.markdown.spans

import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import com.swmansion.enriched.markdown.utils.text.extensions.setTextSizeKeepingLetterSpacing
import kotlin.math.roundToInt

class BaselineShiftSpan(
  private val fontScale: Float,
  private val baselineOffsetScale: Float,
  val spanType: SpanType,
) : MetricAffectingSpan() {
  enum class SpanType { SUPERSCRIPT, SUBSCRIPT }

  override fun updateDrawState(tp: TextPaint) {
    applyShift(tp)
  }

  override fun updateMeasureState(tp: TextPaint) {
    applyShift(tp)
  }

  private fun applyShift(tp: TextPaint) {
    val originalTextSize = tp.textSize
    tp.setTextSizeKeepingLetterSpacing(originalTextSize * fontScale)
    tp.baselineShift -= (originalTextSize * baselineOffsetScale).roundToInt()
  }
}
