package com.swmansion.enriched.markdown

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.text.Layout
import android.text.SpannableString
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.ForegroundColorSpan
import android.text.style.StrikethroughSpan
import android.widget.TextView
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.spans.BaseListSpan
import com.swmansion.enriched.markdown.spans.BlockquoteSpan
import com.swmansion.enriched.markdown.spans.ListItemSpacingSpan
import com.swmansion.enriched.markdown.spans.MarginBottomSpan
import com.swmansion.enriched.markdown.spans.TextBackgroundDrawer
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.listItem
import com.swmansion.enriched.markdown.test.TestAstFactory.orderedList
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.taskListItem
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.test.TestAstFactory.unorderedList
import com.swmansion.enriched.markdown.utils.text.interaction.TaskListTapUtils
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ListBlockquoteRenderingTest {
  private class RectRecorder : Canvas(Bitmap.createBitmap(1000, 1000, Bitmap.Config.ARGB_8888)) {
    val rectsByColor = mutableListOf<Pair<Int, RectF>>()

    override fun drawRect(
      left: Float,
      top: Float,
      right: Float,
      bottom: Float,
      paint: Paint,
    ) {
      if (paint.style == Paint.Style.FILL) {
        rectsByColor.add(paint.color to RectF(left, top, right, bottom))
      }
    }
  }

  @Test
  fun blockquoteInsideListItemKeepsOwnLineHeightAndSpacerHeights() {
    val style =
      styleConfig(
        list = mapOf("lineHeight" to 40.0),
        blockquote =
          mapOf(
            "lineHeight" to 22.0,
            "marginTop" to 7.0,
            "padding" to 6.0,
            "marginBottom" to 11.0,
          ),
      )
    val ast =
      unorderedList(
        listItem(
          paragraph(text("before")),
          blockquote(paragraph(text("quote"))),
          paragraph(text("after")),
        ),
        listItem(paragraph(text("last"))),
      )
    val rendered = render(style, ast)

    for (copy in listOf<CharSequence>(rendered, SpannableString(rendered))) {
      val laidOut = buildLayout(copy)
      // Quote marginTop spacer, top padding spacer, and marginBottom spacer.
      assertEquals(copy.javaClass.simpleName, listOf(7, 6, 11), spacerHeights(laidOut))

      val quoteOffset = copy.indexOf("quote")
      val quoteLine = laidOut.getLineForOffset(quoteOffset)
      // Quote line height (22) plus bottom boundary padding (6), not list lineHeight (40).
      assertEquals(copy.javaClass.simpleName, 28, laidOut.getLineBottom(quoteLine) - laidOut.getLineTop(quoteLine))
    }
  }

  @Test
  fun blockquoteInsideListItemInheritsListIndentForBorderAndBackground() {
    val style =
      styleConfig(
        blockquote =
          mapOf(
            "backgroundColor" to Color.RED,
            "borderColor" to Color.BLUE,
            "borderWidth" to 4.0,
            "gapWidth" to 10.0,
            "padding" to 0.0,
          ),
      )
    val ast =
      orderedList(
        listItem(
          paragraph(text("before")),
          blockquote(paragraph(text("quote"))),
          paragraph(text("after")),
        ),
      )
    val rendered = render(style, ast)
    val listSpan = rendered.getSpans(0, rendered.indexOf("before") + 1, BaseListSpan::class.java).single()
    val listIndent = listSpan.getLeadingMargin(false)
    assertTrue(listIndent > 0)

    val quoteStart = rendered.indexOf("quote")
    val quoteEnd = quoteStart + "quote".length
    assertTrue(rendered.getSpans(quoteStart, quoteEnd, BaseListSpan::class.java).isEmpty())

    val quoteSpan = rendered.getSpans(quoteStart, quoteEnd, BlockquoteSpan::class.java).single()
    assertEquals(listIndent, quoteSpan.leadingIndent)
    assertEquals(listIndent + 14, quoteSpan.getLeadingMargin(false))

    val width = 400
    val ltrLayout = buildLayout(rendered, width = width, rightToLeft = false)
    val ltrBg = RectRecorder().also { TextBackgroundDrawer().draw(it, ltrLayout, rendered, 0f, 0f) }
    val ltrFill = ltrBg.rectsByColor.single { it.first == Color.RED }.second
    assertEquals(listIndent.toFloat(), ltrFill.left, 0.5f)
    assertEquals(width.toFloat(), ltrFill.right, 0.5f)

    val ltrBorders = RectRecorder().also { ltrLayout.draw(it) }.rectsByColor.filter { it.first == Color.BLUE }
    assertEquals(1, ltrBorders.size)
    assertEquals(listIndent.toFloat(), ltrBorders[0].second.left, 0.5f)
    assertEquals((listIndent + 4).toFloat(), ltrBorders[0].second.right, 0.5f)

    val rtlLayout = buildLayout(rendered, width = width, rightToLeft = true)
    val rtlBg = RectRecorder().also { TextBackgroundDrawer().draw(it, rtlLayout, rendered, 0f, 0f) }
    val rtlFill = rtlBg.rectsByColor.single { it.first == Color.RED }.second
    assertEquals(0f, rtlFill.left, 0.5f)
    assertEquals((width - listIndent).toFloat(), rtlFill.right, 0.5f)

    val rtlBorders = RectRecorder().also { rtlLayout.draw(it) }.rectsByColor.filter { it.first == Color.BLUE }
    assertEquals(1, rtlBorders.size)
    assertEquals((width - listIndent - 4).toFloat(), rtlBorders[0].second.left, 0.5f)
    assertEquals((width - listIndent).toFloat(), rtlBorders[0].second.right, 0.5f)
  }

  @Test
  fun nestedBlockquoteInsideListItemOffsetsBothLevelsFromListIndent() {
    val style =
      styleConfig(
        blockquote =
          mapOf(
            "borderColor" to Color.BLUE,
            "borderWidth" to 4.0,
            "gapWidth" to 10.0,
            "padding" to 0.0,
          ),
      )
    val ast =
      orderedList(
        listItem(
          paragraph(text("before")),
          blockquote(
            paragraph(text("outer")),
            blockquote(paragraph(text("inner"))),
          ),
        ),
      )
    val rendered = render(style, ast)
    val listIndent =
      rendered.getSpans(0, rendered.indexOf("before") + 1, BaseListSpan::class.java).single().getLeadingMargin(false)

    val innerStart = rendered.indexOf("inner")
    val innerSpans = rendered.getSpans(innerStart, innerStart + 1, BlockquoteSpan::class.java).sortedBy { it.depth }
    assertEquals(2, innerSpans.size)
    assertEquals(listIndent, innerSpans[0].leadingIndent)
    assertEquals(0, innerSpans[1].leadingIndent)

    val laidOut = buildLayout(rendered)
    val innerLine = laidOut.getLineForOffset(innerStart)
    assertEquals(listIndent + 28, laidOut.getParagraphLeft(innerLine))
  }

  @Test
  fun listEndingInBlockquoteCollapsesTrailingMarginAndItemSpacing() {
    val style =
      styleConfig(
        list = mapOf("itemSpacing" to 4.0, "marginBottom" to 16.0),
        blockquote = mapOf("marginBottom" to 12.0, "padding" to 0.0),
      )
    val rendered =
      render(
        style,
        orderedList(
          listItem(paragraph(text("one")), blockquote(paragraph(text("q1")))),
          listItem(paragraph(text("two")), blockquote(paragraph(text("q2")))),
        ),
        paragraph(text("after")),
      )

    val twoStart = rendered.indexOf("two")
    assertTrue(rendered.getSpans(twoStart - 1, twoStart, ListItemSpacingSpan::class.java).isEmpty())

    val laidOut = buildLayout(rendered)
    // One spacer between item 1 (q1) and item 2 (12px), and one collapsed spacer between list and "after" (16px).
    assertEquals(listOf(12, 16), spacerHeights(laidOut))
  }

  @Test
  fun topLevelCommonMarkBlockquotePreservesOuterMarginSpacer() {
    val style =
      styleConfig(
        blockquote = mapOf("marginBottom" to 16.0, "padding" to 0.0),
        elements = mapOf("paragraph" to mapOf("marginBottom" to 14.0)),
      )
    val rendered =
      render(
        style,
        blockquote(paragraph(text("quote"))),
        paragraph(text("after")),
      )

    val afterStart = rendered.indexOf("after")
    assertTrue(afterStart >= 2)
    assertEquals('\n', rendered[afterStart - 1])
    assertTrue(rendered.getSpans(afterStart - 1, afterStart, BlockquoteSpan::class.java).isEmpty())
    val outerSpacers = rendered.getSpans(afterStart - 1, afterStart, MarginBottomSpan::class.java)
    assertEquals(1, outerSpacers.size)
    assertEquals(16f, outerSpacers[0].marginBottom, 0.01f)
  }

  @Test
  fun checkedTaskItemPreservesNestedBlockquoteTextStyle() {
    val style =
      styleConfig(
        blockquote = mapOf("color" to Color.MAGENTA),
        taskList =
          mapOf(
            "checkedTextColor" to Color.GRAY,
            "checkedStrikethrough" to true,
          ),
      )
    val rendered =
      render(
        style,
        unorderedList(
          taskListItem(
            checked = true,
            paragraph(text("done")),
            blockquote(paragraph(text("quoted"))),
          ),
        ),
      )

    val quoteStart = rendered.indexOf("quoted")
    val quoteEnd = quoteStart + "quoted".length
    assertTrue(rendered.getSpans(quoteStart, quoteEnd, StrikethroughSpan::class.java).isEmpty())
    assertFalse(
      rendered.getSpans(quoteStart, quoteEnd, ForegroundColorSpan::class.java).any { it.foregroundColor == Color.GRAY },
    )

    val textView = TextView(RuntimeEnvironment.getApplication())
    textView.setText(rendered, TextView.BufferType.SPANNABLE)
    assertTrue(TaskListTapUtils.updateTaskListItemCheckedState(textView, 0, false, style))
    assertTrue(TaskListTapUtils.updateTaskListItemCheckedState(textView, 0, true, style))

    val updated = textView.text as android.text.Spanned
    val updatedStart = updated.indexOf("quoted")
    val updatedEnd = updatedStart + "quoted".length
    assertTrue(updated.getSpans(updatedStart, updatedEnd, StrikethroughSpan::class.java).isEmpty())
    assertFalse(
      updated.getSpans(updatedStart, updatedEnd, ForegroundColorSpan::class.java).any { it.foregroundColor == Color.GRAY },
    )
  }

  private fun blockquote(vararg children: MarkdownASTNode): MarkdownASTNode =
    MarkdownASTNode(NodeType.Blockquote, children = children.toList())

  private fun buildLayout(
    text: CharSequence,
    width: Int = 400,
    rightToLeft: Boolean = false,
  ): Layout =
    StaticLayout.Builder
      .obtain(text, 0, text.length, TextPaint(), width)
      .setTextDirection(if (rightToLeft) TextDirectionHeuristics.RTL else TextDirectionHeuristics.LTR)
      .build()

  private fun spacerHeights(layout: Layout): List<Int> =
    (0 until layout.lineCount)
      .filter { line ->
        val start = layout.getLineStart(line)
        layout.getLineEnd(line) - start == 1 && layout.text[start] == '\n'
      }.map { layout.getLineBottom(it) - layout.getLineTop(it) }
}
