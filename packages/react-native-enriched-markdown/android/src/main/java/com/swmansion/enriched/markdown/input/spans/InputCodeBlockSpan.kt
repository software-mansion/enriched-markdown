package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.LeadingMarginSpan
import android.text.style.LineBackgroundSpan
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import androidx.core.graphics.withSave
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import kotlin.math.roundToInt

class InputCodeBlockSpan(
  private val style: InputFormatterStyle,
  density: Float,
  val startsRun: Boolean,
  val endsRun: Boolean,
) : MetricAffectingSpan(),
  LeadingMarginSpan,
  LineHeightSpan,
  LineBackgroundSpan,
  MarkdownSpan {
  private val paddingPx = (style.codeBlockPadding * density).roundToInt()
  private val borderWidthPx = style.codeBlockBorderWidth * density
  private val borderRadiusPx = style.codeBlockBorderRadius * density

  override fun updateDrawState(tp: TextPaint) {
    applyFont(tp)
    style.codeBlockColor?.let { tp.color = it }
  }

  override fun updateMeasureState(tp: TextPaint) = applyFont(tp)

  private fun applyFont(tp: TextPaint) {
    style.codeBlockTypeface?.let { tp.typeface = it }
    style.codeBlockFontSizePx?.let { tp.textSize = it }
  }

  override fun getLeadingMargin(first: Boolean): Int = paddingPx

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
  ) = Unit

  override fun chooseHeight(
    text: CharSequence?,
    start: Int,
    end: Int,
    spanstartv: Int,
    lineHeight: Int,
    fm: Paint.FontMetricsInt?,
  ) {
    if (fm == null || paddingPx <= 0 || text !is Spanned) return
    if (startsRun && start == text.getSpanStart(this)) {
      fm.ascent -= paddingPx
      fm.top -= paddingPx
    }
    if (endsRun && end >= text.getSpanEnd(this)) {
      fm.descent += paddingPx
      fm.bottom += paddingPx
    }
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
    if (text !is Spanned) return
    val roundsTop = startsRun && start == text.getSpanStart(this)
    val roundsBottom = endsRun && end >= text.getSpanEnd(this)

    val inset = borderWidthPx / 2f
    val radius = (borderRadiusPx - inset).coerceAtLeast(0f)
    val overflow = borderRadiusPx + borderWidthPx
    val boxLeft = left + inset
    val boxRight = right - inset
    val boxTop = if (roundsTop) top + inset else top - overflow
    val boxBottom = if (roundsBottom) bottom - inset else bottom + overflow

    canvas.withSave {
      clipRect(left, top, right, bottom)
      boxPaint.style = Paint.Style.FILL
      boxPaint.color = style.codeBlockBackgroundColor
      drawRoundRect(boxLeft, boxTop, boxRight, boxBottom, radius, radius, boxPaint)
      if (borderWidthPx > 0f) {
        boxPaint.style = Paint.Style.STROKE
        boxPaint.strokeWidth = borderWidthPx
        boxPaint.color = style.codeBlockBorderColor
        drawRoundRect(boxLeft, boxTop, boxRight, boxBottom, radius, radius, boxPaint)
      }
    }
  }

  companion object {
    private val boxPaint = Paint(Paint.ANTI_ALIAS_FLAG)
  }
}
