package com.swmansion.enriched.markdown.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.text.Layout
import android.text.Spanned
import com.swmansion.enriched.markdown.spoiler.spoilerTextAlpha
import com.swmansion.enriched.markdown.styles.StyleConfig
import kotlin.math.max
import kotlin.math.min

/** Marks inline code; [TextBackgroundDrawer] draws its background from the text's layout. */
class CodeBackgroundSpan(
  private val styleConfig: StyleConfig,
  density: Float = 1f,
) {
  companion object {
    private const val CORNER_RADIUS_DP = 4.0f
    private const val PADDING_H_DP = 2.0f
    private const val BORDER_WIDTH = 1.0f
    private val ROUND_NONE = FloatArray(8)

    private val sharedBackgroundPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val sharedBorderPaint =
      Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = BORDER_WIDTH
        strokeJoin = Paint.Join.ROUND
        strokeCap = Paint.Cap.ROUND
      }
  }

  private val cornerRadius = CORNER_RADIUS_DP * density
  private val paddingH = PADDING_H_DP * density
  private val roundBoth = FloatArray(8) { cornerRadius }
  private val roundLeft = floatArrayOf(cornerRadius, cornerRadius, 0f, 0f, 0f, 0f, cornerRadius, cornerRadius)
  private val roundRight = floatArrayOf(0f, 0f, cornerRadius, cornerRadius, cornerRadius, cornerRadius, 0f, 0f)

  // Reusable drawing objects per instance
  private val rect = RectF()
  private val path = Path()

  /** Draws this span's background, from [spanStart] to [spanEnd], on [line] of [layout], from [lineStart] to [lineEnd]. */
  internal fun drawLine(
    canvas: Canvas,
    drawer: TextBackgroundDrawer,
    layout: Layout,
    line: Int,
    lineStart: Int,
    lineEnd: Int,
    spanStart: Int,
    spanEnd: Int,
    text: Spanned,
  ) {
    if (spanEnd <= lineStart || spanStart >= lineEnd) return

    // A background under a concealed spoiler would outline the hidden code, so it fades in with
    // the text instead.
    val spoilerVisibility = text.spoilerTextAlpha(maxOf(spanStart, lineStart), minOf(spanEnd, lineEnd))
    if (spoilerVisibility <= 0f) return

    val rightToLeft = layout.getParagraphDirection(line) == Layout.DIR_RIGHT_TO_LEFT
    val top = layout.getLineTop(line)
    val bottom = adjustBottomForMargin(text, lineEnd, layout.getLineTop(line + 1))

    // Keep CodeSpan and this background span intact for semantic extraction. Draw only
    // portions outside replacement pills, including code surrounding a partially covered run.
    fun drawUncoveredRange(
      rangeStart: Int,
      rangeEnd: Int,
    ) {
      if (max(rangeStart, lineStart) >= min(rangeEnd, lineEnd)) return
      val isFirst = rangeStart >= lineStart
      val isLast = rangeEnd <= lineEnd
      val startX = drawer.x(layout, line, lineStart, lineEnd, if (isFirst) rangeStart else lineStart)
      val endX = drawer.x(layout, line, lineStart, lineEnd, if (isLast) rangeEnd else lineEnd)
      // A right-to-left line starts on the right, so the span's first fragment is closed there.
      val closedLeft = if (rightToLeft) isLast else isFirst
      val closedRight = if (rightToLeft) isFirst else isLast
      // Closed ends stand paddingH off the text, within the line.
      val boxLeft = min(startX, endX).let { if (closedLeft) max(0f, it - paddingH) else it }
      val boxRight = max(startX, endX).let { if (closedRight) min(layout.width.toFloat(), it + paddingH) else it }
      rect.set(boxLeft, top.toFloat(), boxRight, bottom.toFloat())

      // A streaming effect's characters take their box with them, as does a revealing spoiler.
      val visibility = streamingVisibility(text, max(rangeStart, lineStart), min(rangeEnd, lineEnd)) * spoilerVisibility
      if (visibility <= 0f) return
      val codeStyle = styleConfig.codeStyle
      sharedBackgroundPaint.color = codeStyle.backgroundColor.withVisibility(visibility)
      sharedBorderPaint.color = codeStyle.borderColor.withVisibility(visibility)
      drawShapes(canvas, closedLeft, closedRight)
    }

    val pills = if (styleConfig.hasLinkPills) text.getSpans(spanStart, spanEnd, LinkPillSpan::class.java) else emptyArray()
    if (pills.isEmpty()) {
      drawUncoveredRange(spanStart, spanEnd)
      return
    }
    if (pills.size > 1) pills.sortBy { text.getSpanStart(it) }
    var cursor = spanStart
    for (pill in pills) {
      val coveredStart = max(spanStart, text.getSpanStart(pill))
      val coveredEnd = min(spanEnd, text.getSpanEnd(pill))
      if (coveredStart >= coveredEnd) continue
      if (cursor < coveredStart) drawUncoveredRange(cursor, coveredStart)
      cursor = max(cursor, coveredEnd)
    }
    drawUncoveredRange(cursor, spanEnd)
  }

  private fun Int.withVisibility(visibility: Float): Int =
    if (visibility >= 1f) this else (((this ushr 24) * visibility).toInt() shl 24) or (this and 0xFFFFFF)

  // Rounds and closes the [closedLeft] and [closedRight] sides of [rect].
  private fun drawShapes(
    canvas: Canvas,
    closedLeft: Boolean,
    closedRight: Boolean,
  ) {
    path.reset()
    path.addRoundRect(rect, radii(closedLeft, closedRight), Path.Direction.CW)
    canvas.drawPath(path, sharedBackgroundPaint)

    if (closedLeft && closedRight) {
      canvas.drawPath(path, sharedBorderPaint)
    } else {
      drawOpenBorders(canvas, closedLeft, closedRight)
    }
  }

  private fun drawOpenBorders(
    canvas: Canvas,
    closedLeft: Boolean,
    closedRight: Boolean,
  ) {
    val r = cornerRadius
    path.reset()

    if (closedLeft) {
      path.moveTo(rect.right, rect.top)
      path.lineTo(rect.left + r, rect.top)
      path.quadTo(rect.left, rect.top, rect.left, rect.top + r)
      path.lineTo(rect.left, rect.bottom - r)
      path.quadTo(rect.left, rect.bottom, rect.left + r, rect.bottom)
      path.lineTo(rect.right, rect.bottom)
    } else if (closedRight) {
      path.moveTo(rect.left, rect.top)
      path.lineTo(rect.right - r, rect.top)
      path.quadTo(rect.right, rect.top, rect.right, rect.top + r)
      path.lineTo(rect.right, rect.bottom - r)
      path.quadTo(rect.right, rect.bottom, rect.right - r, rect.bottom)
      path.lineTo(rect.left, rect.bottom)
    } else {
      path.moveTo(rect.left, rect.top)
      path.lineTo(rect.right, rect.top)
      path.moveTo(rect.left, rect.bottom)
      path.lineTo(rect.right, rect.bottom)
    }
    canvas.drawPath(path, sharedBorderPaint)
  }

  private fun radii(
    closedLeft: Boolean,
    closedRight: Boolean,
  ) = when {
    closedLeft && closedRight -> roundBoth
    closedLeft -> roundLeft
    closedRight -> roundRight
    else -> ROUND_NONE
  }

  private fun adjustBottomForMargin(
    text: Spanned,
    lineEnd: Int,
    bottom: Int,
  ): Int {
    if (lineEnd <= 0 || lineEnd > text.length || text[lineEnd - 1] != '\n') return bottom
    val marginSpans = text.getSpans(lineEnd - 1, lineEnd, MarginBottomSpan::class.java)
    var adjusted = bottom
    for (span in marginSpans) {
      if (text.getSpanEnd(span) == lineEnd) adjusted -= span.marginBottom.toInt()
    }
    return adjusted
  }
}
