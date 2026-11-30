package com.swmansion.enriched.markdown

import android.text.Layout
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import com.swmansion.enriched.markdown.spans.TextSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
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
    const val HEADLINE = "Get paid up to 2 days early"
    const val HEADLINE_LINE_HEIGHT = 40
    const val IMAGE_HEIGHT = 100
  }
}
