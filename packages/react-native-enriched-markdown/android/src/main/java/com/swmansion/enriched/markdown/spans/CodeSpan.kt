package com.swmansion.enriched.markdown.spans

import android.graphics.Typeface
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import com.swmansion.enriched.markdown.renderer.BlockStyle
import com.swmansion.enriched.markdown.renderer.SpanStyleCache
import com.swmansion.enriched.markdown.utils.text.extensions.setLetterSpacingPixels

class CodeSpan(
  private val styleCache: SpanStyleCache,
  private val blockStyle: BlockStyle,
) : MetricAffectingSpan() {
  override fun updateDrawState(tp: TextPaint) {
    applyMonospacedFont(tp)
    tp.color = styleCache.codeColor
  }

  override fun updateMeasureState(tp: TextPaint) {
    applyMonospacedFont(tp)
  }

  private fun applyMonospacedFont(paint: TextPaint) {
    paint.textSize = if (styleCache.codeFontSize > 0) styleCache.codeFontSize else blockStyle.fontSize
    // Inline code text gets no TextSpan, so it takes the block's letter spacing here.
    paint.setLetterSpacingPixels(blockStyle.letterSpacing)
    val preservedStyle = (paint.typeface?.style ?: 0) and (Typeface.BOLD or Typeface.ITALIC)
    paint.typeface =
      if (styleCache.codeFontFamily.isNotEmpty()) {
        styleCache.getTypeface(styleCache.codeFontFamily, preservedStyle)
      } else {
        SpanStyleCache.getMonospaceTypeface(preservedStyle)
      }
  }
}
