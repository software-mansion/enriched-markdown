package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.text.Layout
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.LeadingMarginSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

open class InputBlockquoteSpan(
  private val borderColor: Int,
  private val borderWidthPx: Int,
  private val gapWidthPx: Int,
  private val textColor: Int?,
) : CharacterStyle(),
  LeadingMarginSpan,
  MarkdownSpan {
  override fun updateDrawState(tp: TextPaint) {
    textColor?.let { tp.color = it }
  }

  override fun getLeadingMargin(first: Boolean): Int = borderWidthPx + gapWidthPx

  override fun drawLeadingMargin(
    canvas: Canvas,
    paint: Paint,
    x: Int,
    dir: Int,
    top: Int,
    baseline: Int,
    bottom: Int,
    text: CharSequence?,
    start: Int,
    end: Int,
    first: Boolean,
    layout: Layout?,
  ) {
    if (borderWidthPx <= 0) return
    val originalStyle = paint.style
    val originalColor = paint.color
    paint.style = Paint.Style.FILL
    paint.color = borderColor
    val left = if (dir < 0) x - borderWidthPx else x
    canvas.drawRect(left.toFloat(), top.toFloat(), (left + borderWidthPx).toFloat(), bottom.toFloat(), paint)
    paint.style = originalStyle
    paint.color = originalColor
  }
}
