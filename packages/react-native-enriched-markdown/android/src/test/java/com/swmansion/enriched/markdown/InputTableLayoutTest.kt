package com.swmansion.enriched.markdown

import android.text.DynamicLayout
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.StaticLayout
import android.text.TextPaint
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.spans.InputTableRowSpan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.abs

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class InputTableLayoutTest {
  private val paint = TextPaint().apply { textSize = 32f }

  @Test
  fun startsTheCellsOfAColumnAtTheSamePlace() {
    val text = table("a\tbb\tc\nlonger cell\t\tf\n\t\t")
    for (layout in listOf(staticLayout(text, WIDE), dynamicLayout(text, WIDE))) {
      val table = text.rowSpan(0).table

      assertEquals(3, layout.lineCount)
      assertNear(table.contentStart(0), layout.getPrimaryHorizontal(0))
      for (cellStart in listOf(2, 19, 23)) assertNear(table.contentStart(1), layout.getPrimaryHorizontal(cellStart))
      for (cellStart in listOf(5, 20, 24)) assertNear(table.contentStart(2), layout.getPrimaryHorizontal(cellStart))
      assertNear(table.contentStart(0) + paint.measureText("longer cell"), layout.getPrimaryHorizontal(18))
    }
  }

  @Test
  fun putsAlignedTextInTheMiddleOrAtTheRightOfItsColumn() {
    val text = table("wide cell\twide cell\tx\na\tb\tc", alignments = "cr-")
    val layout = dynamicLayout(text, WIDE)
    val table = text.rowSpan(0).table
    val letter = paint.measureText("a")

    assertNear(table.contentStart(0) + (table.columnWidth(0) - letter) / 2f, layout.getPrimaryHorizontal(22))
    assertNear(table.contentStart(1) + table.columnWidth(1), layout.getPrimaryHorizontal(25))
    assertNear(table.contentStart(2), layout.getPrimaryHorizontal(26))
  }

  @Test
  fun givesEveryRowTheSameHeightAroundItsText() {
    val text = table("a\tb\n\t\nc\td")
    val layout = dynamicLayout(text, WIDE)
    val metrics = paint.fontMetricsInt
    val textHeight = metrics.descent - metrics.ascent

    fun height(line: Int) = layout.getLineBottom(line) - layout.getLineTop(line)

    assertEquals(textHeight + BORDER + 2 * PADDING_VERTICAL, height(1))
    assertEquals(height(1) + BORDER + metrics.bottom - metrics.descent, height(2))
  }

  @Test
  fun startsARightToLeftRowAtTheRight() {
    val text = table("אב\tג\nab\tc")
    val layout = dynamicLayout(text, WIDE)
    val table = text.rowSpan(0).table

    assertEquals(Layout.DIR_RIGHT_TO_LEFT, layout.getParagraphDirection(0))
    assertNear(WIDE - table.contentStart(0), layout.getPrimaryHorizontal(0))
    assertNear(WIDE - table.contentStart(1), layout.getPrimaryHorizontal(3))
  }

  @Test
  fun wrapsTheRowsOfATableWiderThanTheView() {
    val text = table("one two three four five\tsix seven eight nine ten\na\tb", width = NARROW)
    val layout = dynamicLayout(text, NARROW)

    assertTrue(text.rowSpan(0).table.wraps)
    assertTrue(layout.lineCount > 2)
    for (line in 0 until layout.lineCount) assertTrue(layout.getLineWidth(line) <= NARROW)
    assertNear(BORDER + PADDING_HORIZONTAL, layout.getPrimaryHorizontal(0))
    val secondRow = layout.getLineForOffset(text.indexOf("\na") + 1)
    assertNear(
      BORDER + PADDING_HORIZONTAL + paint.measureText("a") + BORDER + 2 * PADDING_HORIZONTAL,
      layout.getPrimaryHorizontal(layout.getLineStart(secondRow) + 2),
    )
  }

  private fun table(
    text: String,
    alignments: String = "",
    width: Int = WIDE,
  ): SpannableStringBuilder {
    val spannable = SpannableStringBuilder(text)
    val formatter = InputFormatter(1f)
    formatter.updateStyle(style())
    formatter.textPaint = paint
    formatter.contentWidth = width
    var lineStart = 0
    val rows =
      text.split('\n').map { line ->
        BlockRange(BlockType.TABLE_ROW, lineStart, lineStart + line.length, alignments = alignments).also { lineStart += line.length + 1 }
      }
    formatter.applyBlockFormatting(spannable, rows)
    return spannable
  }

  private fun SpannableStringBuilder.rowSpan(row: Int) =
    getSpans(0, length, InputTableRowSpan::class.java).sortedBy { getSpanStart(it) }[row]

  private fun staticLayout(
    text: CharSequence,
    width: Int,
  ): Layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, width).build()

  private fun dynamicLayout(
    text: CharSequence,
    width: Int,
  ): Layout = DynamicLayout.Builder.obtain(text, paint, width).build()

  private fun assertNear(
    expected: Number,
    actual: Number,
  ) = assertTrue("expected $expected, got $actual", abs(expected.toFloat() - actual.toFloat()) <= 1f)

  private fun style() =
    InputFormatterStyle(
      boldColor = null,
      italicColor = null,
      linkColor = 0,
      linkUnderline = true,
      linkBackgroundColor = 0,
      linkVariants = emptyList(),
      spoilerColor = 0,
      spoilerBackgroundColor = 0,
      headings = List(6) { InputHeadingStyle(null, ReactConstants.UNSET, null) },
      tableBorderWidth = BORDER.toFloat(),
      tableCellPaddingHorizontal = PADDING_HORIZONTAL.toFloat(),
      tableCellPaddingVertical = PADDING_VERTICAL.toFloat(),
    )

  private companion object {
    const val WIDE = 2000
    const val NARROW = 300
    const val BORDER = 2
    const val PADDING_HORIZONTAL = 12
    const val PADDING_VERTICAL = 8
  }
}
