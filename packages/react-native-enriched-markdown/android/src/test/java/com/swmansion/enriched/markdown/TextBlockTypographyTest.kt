package com.swmansion.enriched.markdown

import android.graphics.Paint
import android.text.Layout
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.spans.LineHeightSpan
import com.swmansion.enriched.markdown.spans.TextSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.code
import com.swmansion.enriched.markdown.test.TestAstFactory.heading
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.listItem
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.test.TestAstFactory.unorderedList
import com.swmansion.enriched.markdown.utils.text.span.prepareWidthAwareSpans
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
class TextBlockTypographyTest {
  // React Native Text's CustomLineHeightSpan makes every line lineHeight tall, even below the font's height.
  @Test
  fun exactLinesAreTheirLineHeightTall() {
    val layout = layout(render(headline("exact"), heading(1, text(HEADLINE))))

    val lines = textLines(layout)
    assertTrue(lines.size > 1)
    for (line in lines) assertEquals("line $line", HEADLINE_LINE_HEIGHT, lineHeight(layout, line))
  }

  @Test
  fun minimumLinesGrowToTheFont() {
    val layout = layout(render(headline("minimum"), heading(1, text(HEADLINE))))

    for (line in textLines(layout)) assertTrue("line $line", lineHeight(layout, line) > HEADLINE_LINE_HEIGHT)
  }

  @Test
  fun listItemsTakeTheListsMode() {
    val style = styleConfig(list = mapOf("fontSize" to 40.0, "lineHeight" to 24.0, "lineHeightMode" to "exact"))
    val layout = layout(render(style, unorderedList(listItem(paragraph(text("one"))), listItem(paragraph(text("two"))))))

    val lines = textLines(layout)
    assertEquals(2, lines.size)
    for (line in lines) assertEquals("line $line", 24, lineHeight(layout, line))
  }

  // As on iOS, where the container's paragraph style replaces the heading's.
  @Test
  fun aHeadingInAnExactListOrQuoteTakesItsLineHeight() {
    val exact = mapOf("lineHeight" to 30.0, "lineHeightMode" to "exact")
    val style =
      styleConfig(
        list = exact,
        blockquote = exact,
        elements = mapOf("h1" to mapOf("fontSize" to 20.0, "lineHeight" to 10.0, "lineHeightMode" to "exact")),
      )
    val quote = MarkdownASTNode(MarkdownASTNode.NodeType.Blockquote, children = listOf(heading(1, text("quoted"))))

    for (container in listOf(unorderedList(listItem(heading(1, text("listed")))), quote)) {
      val layout = layout(render(style, container))
      assertEquals(30, lineHeight(layout, textLines(layout).single()))
    }
  }

  // A block image is left out of its paragraph's line height range, but StaticLayout applies the
  // spans of the text after it to the image's line too.
  @Test
  fun aParagraphOpeningWithAnImageKeepsTheFloor() {
    val style = styleConfig(elements = mapOf("paragraph" to mapOf("lineHeight" to 30.0, "lineHeightMode" to "exact")))
    val layout = layout(render(style, paragraph(image(), text(" words")), paragraph(text("plain"))))

    assertEquals(IMAGE_HEIGHT, lineHeight(layout, 0))
    val plainLine = (0 until layout.lineCount).single { lineText(layout, it) == "plain" }
    assertEquals(30, lineHeight(layout, plainLine))
  }

  @Test
  fun letterSpacingIsInEmsOfItsBlocksFont() {
    val style =
      styleConfig(
        elements =
          mapOf(
            "h1" to mapOf("fontSize" to 40.0, "letterSpacing" to -0.8),
            "paragraph" to mapOf("fontSize" to 16.0, "letterSpacing" to 1.6),
          ),
      )
    val rendered = render(style, heading(1, text("Title")), paragraph(text("Body")))

    assertEquals(-0.02f, letterSpacingAt(rendered, "Title"), 0.0001f)
    assertEquals(0.1f, letterSpacingAt(rendered, "Body"), 0.0001f)
  }

  // Letter spacing is a length, as NSKernAttributeName is on iOS, so it doesn't shrink with a smaller run.
  @Test
  fun inlineRunsInAnotherSizeKeepTheBlocksLetterSpacing() {
    val style =
      styleConfig(
        elements =
          mapOf(
            "paragraph" to mapOf("fontSize" to 16.0, "letterSpacing" to 1.6),
            "code" to mapOf("fontSize" to 12.0),
          ),
      )
    val superscript = MarkdownASTNode(MarkdownASTNode.NodeType.Superscript, children = listOf(text("sup")))
    val rendered = render(style, paragraph(text("Body "), code("code"), text(" "), superscript))

    val body = paintAt(rendered, "Body")
    assertTrue(body.letterSpacing > 0f)
    for (word in listOf("code", "sup")) {
      val paint = paintAt(rendered, word)
      assertTrue(word, paint.textSize < body.textSize)
      assertEquals(word, body.letterSpacing * body.textSize, paint.letterSpacing * paint.textSize, 0.0001f)
    }
  }

  @Test
  fun exactModeKeepsBlockMargins() {
    val style =
      styleConfig(
        elements = mapOf("paragraph" to mapOf("lineHeight" to 30.0, "lineHeightMode" to "exact", "marginBottom" to 12.0)),
      )
    val layout = layout(render(style, paragraph(text("one")), paragraph(text("two"))))

    val one = (0 until layout.lineCount).single { lineText(layout, it) == "one" }
    val two = (0 until layout.lineCount).single { lineText(layout, it) == "two" }
    assertEquals(30 + 12, layout.getLineTop(two) - layout.getLineTop(one))
    assertEquals(30, lineHeight(layout, two))
  }

  // Line heights arrive in pixels converted from floating point dp, a hair over a whole pixel.
  @Test
  fun lineHeightRoundsUpButNotPastFloatError() {
    assertEquals(55, chosenHeight(LineHeightSpan(55.00001f, exact = true)))
    assertEquals(55, chosenHeight(LineHeightSpan(54.6f, exact = true)))
  }

  @Test
  fun aZeroLineHeightKeepsTheNaturalHeightInExactMode() {
    assertEquals(50, chosenHeight(LineHeightSpan(0f, exact = true)))
  }

  private fun chosenHeight(span: LineHeightSpan): Int {
    val fm =
      Paint.FontMetricsInt().apply {
        ascent = -40
        descent = 10
      }
    span.chooseHeight("x", 0, 1, 0, 0, fm)
    return fm.descent - fm.ascent
  }

  // As TextLine measures a run: its metric affecting spans, in getSpans order.
  private fun paintAt(
    text: Spanned,
    word: String,
  ): TextPaint {
    val index = text.indexOf(word)
    assertTrue(word, index >= 0)
    val paint = TextPaint()
    text.getSpans(index, index + 1, MetricAffectingSpan::class.java).forEach { it.updateMeasureState(paint) }
    return paint
  }

  private fun headline(mode: String) =
    styleConfig(
      elements = mapOf("h1" to mapOf("fontSize" to 40.0, "lineHeight" to HEADLINE_LINE_HEIGHT.toDouble(), "lineHeightMode" to mode)),
    )

  private fun letterSpacingAt(
    text: Spanned,
    word: String,
  ): Float {
    val index = text.indexOf(word)
    val spans = text.getSpans(index, index + 1, TextSpan::class.java)
    assertTrue(word, spans.isNotEmpty())
    val paint = TextPaint()
    spans.forEach { it.updateMeasureState(paint) }
    return paint.letterSpacing
  }

  // As MeasurementStore lays text out.
  private fun layout(text: CharSequence): Layout {
    prepareWidthAwareSpans(text, WIDTH)
    return StaticLayout.Builder
      .obtain(text, 0, text.length, TextPaint(), WIDTH)
      .setIncludePad(false)
      .build()
  }

  private fun textLines(layout: Layout): List<Int> = (0 until layout.lineCount).filter { lineText(layout, it).isNotEmpty() }

  private fun lineHeight(
    layout: Layout,
    line: Int,
  ): Int = layout.getLineBottom(line) - layout.getLineTop(line)

  private fun lineText(
    layout: Layout,
    line: Int,
  ): String =
    layout.text
      .subSequence(layout.getLineStart(line), layout.getLineEnd(line))
      .toString()
      .trim()

  private companion object {
    const val WIDTH = 200
    const val HEADLINE = "Display headlines sit on a tight grid"
    const val HEADLINE_LINE_HEIGHT = 40
    const val IMAGE_HEIGHT = 100
  }
}
