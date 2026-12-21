package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.LineHeightSpan
import android.text.style.UpdateLayout
import com.swmansion.enriched.markdown.input.model.AdmonitionKind
import com.swmansion.enriched.markdown.input.model.InputAdmonitionStyle
import com.swmansion.enriched.markdown.segments.AdmonitionIcons
import kotlin.math.ceil
import kotlin.math.roundToInt

class InputAdmonitionSpan(
  val kind: AdmonitionKind,
  private val colors: InputAdmonitionStyle,
  borderWidthPx: Int,
  gapWidthPx: Int,
  textColor: Int?,
  private val title: String,
  private val fontSizePx: Float,
  val startsRun: Boolean,
) : InputBlockquoteSpan(colors.color, borderWidthPx, gapWidthPx, textColor),
  LineHeightSpan,
  UpdateLayout {
  private val iconSidePx = ceil(fontSizePx).toInt()
  private val headerLineHeightPx = ceil(fontSizePx * HEADER_LINE_HEIGHT_RATIO).toInt()

  val headerHeightPx: Int = headerLineHeightPx + (fontSizePx * HEADER_SPACING_RATIO).roundToInt()

  private var raisedAscent = 0
  private var raisedTop = 0

  override fun chooseHeight(
    text: CharSequence?,
    start: Int,
    end: Int,
    spanstartv: Int,
    lineHeight: Int,
    fm: Paint.FontMetricsInt?,
  ) {
    if (fm == null || !startsRun) return
    if (startsHeaderLine(text, start)) {
      fm.ascent -= headerHeightPx
      fm.top -= headerHeightPx
      raisedAscent = fm.ascent
      raisedTop = fm.top
    } else {
      if (fm.ascent == raisedAscent) fm.ascent += headerHeightPx
      if (fm.top == raisedTop) fm.top += headerHeightPx
    }
  }

  fun drawBackground(
    canvas: Canvas,
    text: Spanned,
    layout: Layout,
  ) {
    if (Color.alpha(colors.backgroundColor) == 0) return
    val start = text.getSpanStart(this)
    val end = text.getSpanEnd(this)
    if (start < 0) return
    val top = layout.getLineTop(layout.getLineForOffset(start))
    val bottom = layout.getLineBottom(layout.getLineForOffset(maxOf(start, end - 1)))
    shapePaint.color = colors.backgroundColor
    canvas.drawRect(0f, top.toFloat(), layout.width.toFloat(), bottom.toFloat(), shapePaint)
  }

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
    super.drawLeadingMargin(canvas, paint, x, dir, top, baseline, bottom, text, start, end, first, layout)
    if (!startsHeaderLine(text, start)) return
    val rightToLeft = dir < 0
    val textEdge = (x + dir * getLeadingMargin(true)).toFloat()
    shapePaint.color = colors.color
    titlePaint.set(paint)
    titlePaint.typeface = Typeface.create(paint.typeface, Typeface.BOLD)
    titlePaint.textSize = fontSizePx
    titlePaint.color = colors.color
    AdmonitionIcons.drawHeader(
      canvas,
      kind.jsName,
      title,
      iconSidePx,
      left = if (rightToLeft) 0f else textEdge,
      top = top.toFloat(),
      right = if (rightToLeft) textEdge else (layout?.width ?: canvas.width).toFloat(),
      height = headerLineHeightPx.toFloat(),
      rightToLeft,
      shapePaint,
      titlePaint,
    )
  }

  private fun startsHeaderLine(
    text: CharSequence?,
    lineStart: Int,
  ): Boolean = startsRun && text is Spanned && lineStart == text.getSpanStart(this)

  companion object {
    private const val HEADER_LINE_HEIGHT_RATIO = 1.2f
    private const val HEADER_SPACING_RATIO = 0.4f

    private val shapePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG)
  }
}
