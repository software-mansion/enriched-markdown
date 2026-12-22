package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.text.Spanned
import android.text.style.LineBackgroundSpan
import android.text.style.LineHeightSpan
import android.text.style.ReplacementSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

/**
 * Draws a rule across the whole line in place of its placeholder, which itself
 * takes no width and draws nothing. The line keeps the body font's metrics and
 * gains [marginTopPx] above and [marginBottomPx] below; the rule is centered in
 * what is left.
 */
class InputHorizontalRuleSpan(
  private val color: Int,
  private val thicknessPx: Float,
  private val marginTopPx: Int,
  private val marginBottomPx: Int,
) : ReplacementSpan(),
  LineHeightSpan,
  LineBackgroundSpan,
  MarkdownSpan {
  override fun getSize(
    paint: Paint,
    text: CharSequence?,
    start: Int,
    end: Int,
    fm: Paint.FontMetricsInt?,
  ): Int {
    // StaticLayout hands a replacement span stale metrics; reset them to the body font's.
    if (fm != null) paint.getFontMetricsInt(fm)
    return 0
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
  ) = Unit

  override fun chooseHeight(
    text: CharSequence?,
    start: Int,
    end: Int,
    spanstartv: Int,
    lineHeight: Int,
    fm: Paint.FontMetricsInt?,
  ) {
    if (fm == null || !isOnLine(text, start, end)) return
    fm.ascent -= marginTopPx
    fm.top -= marginTopPx
    fm.descent += marginBottomPx
    fm.bottom += marginBottomPx
  }

  override fun drawBackground(
    canvas: Canvas,
    paint: Paint,
    left: Int,
    right: Int,
    top: Int,
    baseline: Int,
    bottom: Int,
    text: CharSequence,
    start: Int,
    end: Int,
    lineNumber: Int,
  ) {
    if (thicknessPx <= 0f || !isOnLine(text, start, end)) return
    val center = (top + marginTopPx + bottom - marginBottomPx) / 2f
    rulePaint.color = color
    canvas.drawRect(left.toFloat(), center - thicknessPx / 2f, right.toFloat(), center + thicknessPx / 2f, rulePaint)
  }

  private fun isOnLine(
    text: CharSequence?,
    start: Int,
    end: Int,
  ): Boolean {
    if (text !is Spanned) return false
    val spanStart = text.getSpanStart(this)
    return spanStart in start until end
  }

  private companion object {
    val rulePaint = Paint(Paint.ANTI_ALIAS_FLAG)
  }
}
