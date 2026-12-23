package com.swmansion.enriched.markdown

import android.graphics.Typeface
import android.text.DynamicLayout
import android.text.Layout
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.LineHeightSpan
import android.text.style.StyleSpan
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.assertNear
import com.swmansion.enriched.markdown.input.editing.InputEditable
import com.swmansion.enriched.markdown.input.layout.InputTextDirection
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.stampTable
import com.swmansion.enriched.markdown.input.stampedTable
import com.swmansion.enriched.markdown.input.table
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class InputTableLayoutTest {
  private val paint = TextPaint().apply { textSize = 32f }

  @Test
  fun startsTheCellsOfAColumnAtTheSamePlace() {
    val text = table("a\tbb\tc\nlonger cell\t\tf\n\t\t")
    for (layout in listOf(staticLayout(text, WIDE), dynamicLayout(text, WIDE))) {
      val table = text.table()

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
    val table = text.table()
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
  fun startsEveryRowOfARightToLeftTableAtTheRight() {
    val text = table("אב\tג\nab\tcd")
    val table = text.table()

    for (layout in listOf(staticLayout(text, WIDE), dynamicLayout(text, WIDE))) {
      for (row in 0..1) assertEquals(Layout.DIR_RIGHT_TO_LEFT, layout.getParagraphDirection(row))
      assertNear(WIDE - table.contentStart(0), layout.getPrimaryHorizontal(0))
      assertNear(WIDE - table.contentStart(1), layout.getPrimaryHorizontal(3))
      assertNear(WIDE - table.contentStart(0) - paint.measureText("b"), layout.getPrimaryHorizontal(6))
      assertNear(WIDE - table.contentStart(1) - paint.measureText("d"), layout.getPrimaryHorizontal(9))
    }
  }

  @Test
  fun startsARightToLeftRowOfALeftToRightTableAtTheLeft() {
    val text = table("ab\tc\nאב\tגד")
    val layout = dynamicLayout(text, WIDE)
    val table = text.table()

    assertEquals(Layout.DIR_LEFT_TO_RIGHT, layout.getParagraphDirection(1))
    assertNear(table.contentStart(0) + paint.measureText("ב"), layout.getPrimaryHorizontal(6))
    assertNear(table.contentStart(1) + paint.measureText("ד"), layout.getPrimaryHorizontal(9))
  }

  @Test
  fun movesTheOtherRowsWhenTheWidestCellGrows() {
    val text = InputEditable("a\tb\nwidest\td\ne\tf").also(::stamp)
    val layout = dynamicLayout(text, WIDE)
    val before = text.table().contentStart(1)

    text.insert(10, " cell")
    stamp(text)

    assertTrue(text.table().contentStart(1) > before)
    for (cellStart in listOf(2, 16, 20)) assertNear(text.table().contentStart(1), layout.getPrimaryHorizontal(cellStart))
  }

  @Test
  fun laysOutOnlyTheLineThatChanged() {
    var laidOut = 0
    val counter = LineHeightSpan { _, _, _, _, _, _ -> laidOut++ }
    val text = InputEditable("text\n\nbold")
    text.setSpan(StyleSpan(Typeface.BOLD), 6, 10, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
    text.setSpan(counter, 6, 10, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
    val layout = dynamicLayout(text, WIDE)
    laidOut = 0

    text.insert(4, "\nx")

    assertEquals(0, laidOut)
    assertEquals(4, layout.lineCount)
    assertEquals(8, layout.getLineStart(3))
    assertEquals(dynamicLayout(text, WIDE).height, layout.height)
  }

  @Test
  fun wrapsTheRowsOfATableWiderThanTheView() {
    val text = table("one two three four five\tsix seven eight nine ten\na\tb", width = NARROW)
    val layout = dynamicLayout(text, NARROW)

    assertTrue(text.table().wraps)
    assertTrue(layout.lineCount > 2)
    for (line in 0 until layout.lineCount) assertTrue(layout.getLineWidth(line) <= NARROW)
    assertNear(BORDER + PADDING_HORIZONTAL, layout.getPrimaryHorizontal(0))
    val secondRow = layout.getLineForOffset(text.indexOf("\na") + 1)
    assertNear(
      BORDER + PADDING_HORIZONTAL + paint.measureText("a") + BORDER + 2 * PADDING_HORIZONTAL,
      layout.getPrimaryHorizontal(layout.getLineStart(secondRow) + 2),
    )
  }

  @Test
  fun givesOnlyTheRowsOfATableItsDirection() {
    val text = table("א\tב\na\tb").insert(0, "intro\n\n").append("\n\na\tb\nend")
    for (layout in listOf(staticLayout(text, WIDE), dynamicLayout(text, WIDE))) {
      assertEquals(listOf(1, 1, -1, -1, 1, 1, 1), (0 until layout.lineCount).map { layout.getParagraphDirection(it) })
    }
  }

  @Test
  fun startsAgainAtTheTopForTheNextLayout() {
    val text = table("א\tב\na\tb").insert(0, "a\tb\n\n")
    val direction = direction(text)

    staticLayout(text, WIDE, direction)
    val again = staticLayout(text, WIDE, direction)

    assertEquals(listOf(1, 1, -1, -1), (0 until again.lineCount).map { again.getParagraphDirection(it) })
  }

  @Test
  fun looksUpTheTablesOfALongTextOnce() {
    val lines = List(500) { "line $it" }.joinToString("\n")
    val text = table("א\tב\na\tb").insert(0, "$lines\n").append("\n$lines")
    var lookups = 0
    val counted =
      object : Spanned by text {
        override fun <T> getSpans(
          start: Int,
          end: Int,
          type: Class<T>,
        ): Array<T> {
          if (end - start == length) lookups++
          return text.getSpans(start, end, type)
        }
      }
    val direction = direction(counted)

    val layout = staticLayout(text, WIDE, direction)
    StaticLayout.Builder
      .obtain(text, lines.length / 2, text.length, paint, WIDE)
      .setTextDirection(direction)
      .build()

    assertEquals(-1, layout.getParagraphDirection(501))
    assertEquals(1, layout.getParagraphDirection(502))
    assertTrue("$lookups lookups", lookups <= 2)
  }

  private fun table(
    text: String,
    alignments: String = "",
    width: Int = WIDE,
  ): SpannableStringBuilder = stampedTable(text, alignments, width, style(), paint, 1f)

  private fun stamp(text: Spannable) = stampTable(text, "", WIDE, style(), paint, 1f)

  private fun staticLayout(
    text: Spanned,
    width: Int,
    direction: InputTextDirection = direction(text),
  ): Layout =
    StaticLayout.Builder
      .obtain(text, 0, text.length, paint, width)
      .setTextDirection(direction)
      .build()

  private fun dynamicLayout(
    text: Spanned,
    width: Int,
  ): Layout =
    DynamicLayout.Builder
      .obtain(text, paint, width)
      .setTextDirection(direction(text))
      .build()

  private fun direction(text: Spanned) = InputTextDirection(TextDirectionHeuristics.FIRSTSTRONG_LTR) { text }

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
