package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.LeadingMarginSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import kotlin.math.roundToInt

class InputTaskListMarkerSpan(
  val depth: Int,
  val checked: Boolean,
  private val style: InputFormatterStyle,
  density: Float,
  textSizePx: Float,
) : CharacterStyle(),
  LeadingMarginSpan,
  MarkdownSpan {
  private val markerGap = LIST_MARKER_GAP_DP * density
  private val checkboxSize =
    if (style.taskListCheckboxSize > 0f) {
      style.taskListCheckboxSize * density
    } else {
      (textSizePx / density * DEFAULT_SIZE_RATIO).roundToInt() * density
    }
  private val slotStart = depth * LIST_INDENT_PER_DEPTH_DP * density
  private val checkboxEnd = slotStart + maxOf(LIST_MARKER_WIDTH_DP * density - markerGap, checkboxSize)
  private val cornerRadius = style.taskListCheckboxBorderRadius * density
  private val tapSlop = TAP_SLOP_DP * density

  override fun updateDrawState(tp: TextPaint) {
    if (!checked) return
    style.taskListCheckedTextColor?.let { tp.color = it }
    if (style.taskListCheckedStrikethrough) tp.isStrikeThruText = true
  }

  override fun getLeadingMargin(first: Boolean): Int = (checkboxEnd + markerGap).toInt()

  fun isInCheckboxTapArea(distanceFromLeadingEdge: Float): Boolean =
    distanceFromLeadingEdge >= slotStart - tapSlop && distanceFromLeadingEdge < checkboxEnd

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
    if (!first) return
    if (text is Spanned && text.getSpanStart(this) != start) return

    val size = checkboxSize
    val trailingEdge = x + checkboxEnd * dir
    val leadingEdge = trailingEdge - size * dir
    val centerY = baseline + paint.ascent() * CAP_HEIGHT_RATIO / 2f
    box.set(minOf(leadingEdge, trailingEdge), centerY - size / 2f, maxOf(leadingEdge, trailingEdge), centerY + size / 2f)

    if (checked) {
      boxPaint.style = Paint.Style.FILL
      boxPaint.color = style.taskListCheckedColor
      canvas.drawRoundRect(box, cornerRadius, cornerRadius, boxPaint)

      val inset = size * CHECKMARK_INSET_RATIO
      checkmark.reset()
      checkmark.moveTo(box.left + inset, box.centerY())
      checkmark.lineTo(box.centerX() - size * CHECKMARK_MID_OFFSET_RATIO, box.bottom - inset)
      checkmark.lineTo(box.right - inset, box.top + inset)
      boxPaint.style = Paint.Style.STROKE
      boxPaint.color = style.taskListCheckmarkColor
      boxPaint.strokeWidth = maxOf(CHECKMARK_MIN_STROKE_WIDTH, size * CHECKMARK_STROKE_RATIO)
      canvas.drawPath(checkmark, boxPaint)
    } else {
      boxPaint.style = Paint.Style.STROKE
      boxPaint.color = style.taskListBorderColor
      boxPaint.strokeWidth = maxOf(BORDER_MIN_STROKE_WIDTH, size * BORDER_STROKE_RATIO)
      val halfStroke = boxPaint.strokeWidth / 2f
      box.inset(halfStroke, halfStroke)
      canvas.drawRoundRect(box, cornerRadius, cornerRadius, boxPaint)
    }
  }

  companion object {
    private const val TAP_SLOP_DP = 8f
    private const val DEFAULT_SIZE_RATIO = 0.9f
    private const val CAP_HEIGHT_RATIO = 0.72f
    private const val BORDER_MIN_STROKE_WIDTH = 1f
    private const val BORDER_STROKE_RATIO = 0.09f
    private const val CHECKMARK_MIN_STROKE_WIDTH = 1.5f
    private const val CHECKMARK_STROKE_RATIO = 0.12f
    private const val CHECKMARK_INSET_RATIO = 0.22f
    private const val CHECKMARK_MID_OFFSET_RATIO = 0.05f

    private val box = RectF()
    private val checkmark = Path()
    private val boxPaint =
      Paint(Paint.ANTI_ALIAS_FLAG).apply {
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
      }
  }
}
