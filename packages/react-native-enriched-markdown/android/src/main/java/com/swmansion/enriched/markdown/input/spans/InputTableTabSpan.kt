package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.text.style.ReplacementSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

class InputTableTabSpan(
  val width: Int,
  private val barWidth: Int = 0,
  private val barColor: Int = 0,
) : ReplacementSpan(),
  MarkdownSpan {
  override fun getSize(
    paint: Paint,
    text: CharSequence?,
    start: Int,
    end: Int,
    fm: Paint.FontMetricsInt?,
  ): Int {
    // A row of empty cells has no text run to take its line height from.
    if (fm != null) paint.getFontMetricsInt(fm)
    return width
  }

  override fun draw(
    canvas: Canvas,
    text: CharSequence?,
    start: Int,
    end: Int,
    x: Float,
    top: Int,
    y: Int,
    bottom: Int,
    paint: Paint,
  ) {
    if (barWidth <= 0) return
    val left = x + (width - barWidth) / 2f
    barPaint.color = barColor
    canvas.drawRect(left, top.toFloat(), left + barWidth, bottom.toFloat(), barPaint)
  }

  fun sameAs(other: InputTableTabSpan): Boolean = width == other.width && barWidth == other.barWidth && barColor == other.barColor

  private companion object {
    val barPaint = Paint()
  }
}
