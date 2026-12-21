package com.swmansion.enriched.markdown.renderer

import android.graphics.Color
import android.graphics.Typeface
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.spans.CodeSpan
import com.swmansion.enriched.markdown.spans.EmphasisSpan
import com.swmansion.enriched.markdown.spans.LinkSpan
import com.swmansion.enriched.markdown.spans.StrongSpan
import com.swmansion.enriched.markdown.spans.TextSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.code
import com.swmansion.enriched.markdown.test.TestAstFactory.heading
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

// Text runs that touch, in the same block style, share one TextSpan: every span in the builder makes each
// later edit of it slower. The spans of bold, italic, code and links still cover their own text, and paint
// over the shared span as they did over separate ones.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
class TextSpanMergeTest {
  private fun strong(t: String) = MarkdownASTNode(NodeType.Strong, children = listOf(text(t)))

  private fun em(t: String) = MarkdownASTNode(NodeType.Emphasis, children = listOf(text(t)))

  @Test
  fun aParagraphWithInlineStylesSharesItsTextSpans() {
    val rendered =
      render(
        styleConfig(),
        paragraph(text("Plain "), strong("bold"), text(" and "), em("italic"), text(" and "), code("code"), text(" end.")),
      )
    // Inline code is drawn by its own spans, with no text span, so the text after it starts a new one.
    assertEquals(listOf("Plain bold and italic and ", " end."), rendered.spansOf(TextSpan::class.java).map { rendered.covered(it) })
    assertEquals("bold", rendered.covered(rendered.spansOf(StrongSpan::class.java).single()))
    assertEquals("italic", rendered.covered(rendered.spansOf(EmphasisSpan::class.java).single()))
    assertEquals("code", rendered.covered(rendered.spansOf(CodeSpan::class.java).single()))
  }

  @Test
  fun boldAndItalicTextStillPaintsBoldAndItalicOverTheSharedSpan() {
    val rendered = render(styleConfig(), paragraph(text("Plain "), strong("bold"), text(" then "), em("italic"), text(" plain")))

    assertEquals(Typeface.BOLD, rendered.typefaceStyleAt("bold"))
    assertEquals(Typeface.ITALIC, rendered.typefaceStyleAt("italic"))
    for (word in listOf("Plain", "then", "plain")) assertEquals(word, Typeface.NORMAL, rendered.typefaceStyleAt(word))
  }

  @Test
  fun styledTextFirstOrNestedStillPaintsOverTheSharedSpan() {
    val style = styleConfig(elements = mapOf("strong" to mapOf("color" to Color.RED)))
    // The shared span is created inside the bold text, then extended past it.
    val boldFirst = render(style, paragraph(strong("bold"), text(" tail")))
    assertEquals(listOf("bold tail"), boldFirst.spansOf(TextSpan::class.java).map { boldFirst.covered(it) })
    assertEquals(Typeface.BOLD, boldFirst.typefaceStyleAt("bold"))
    assertEquals(Color.RED, boldFirst.paintAt(boldFirst.indexOf("bold")).color)
    assertEquals(Typeface.NORMAL, boldFirst.typefaceStyleAt("tail"))
    assertNotEquals(Color.RED, boldFirst.paintAt(boldFirst.indexOf("tail")).color)

    // Bold inside italic: italic around, bold and italic inside.
    val nested =
      render(
        style,
        paragraph(MarkdownASTNode(NodeType.Emphasis, children = listOf(text("outer "), strong("inner"), text(" outer")))),
      )
    assertEquals(1, nested.spansOf(TextSpan::class.java).size)
    assertEquals(Typeface.ITALIC, nested.typefaceStyleAt("outer"))
    assertEquals(Typeface.BOLD_ITALIC, nested.typefaceStyleAt("inner"))
  }

  @Test
  fun aLinkKeepsItsOwnSpanInsideTheSharedOne() {
    val rendered = render(styleConfig(), paragraph(text("See "), link("https://example.com", text("the docs")), text(" here.")))

    assertEquals(listOf("See the docs here."), rendered.spansOf(TextSpan::class.java).map { rendered.covered(it) })
    assertEquals(listOf("the docs"), rendered.spansOf(LinkSpan::class.java).map { rendered.covered(it) })
  }

  @Test
  fun eachBlockKeepsItsTextSpanToItsTextWhenMarginLinesAreInsertedBeforeIt() {
    // A block with a top margin, and a quote with padding, insert a line before their text once it rendered.
    val style =
      styleConfig(
        blockquote = mapOf("padding" to 8.0),
        elements = mapOf("paragraph" to mapOf("marginTop" to 12.0)),
      )
    val rendered =
      render(
        style,
        paragraph(text("One "), strong("two")),
        MarkdownASTNode(NodeType.Blockquote, children = listOf(paragraph(text("Quoted "), em("text")))),
        paragraph(text("Three "), link("https://example.com", text("four"))),
      )

    assertEquals(
      listOf("One two", "Quoted text", "Three four"),
      rendered.spansOf(TextSpan::class.java).map { rendered.covered(it) },
    )
  }

  @Test
  fun aRendererUsedAgainStartsNewTextSpans() {
    val renderer = Renderer().apply { configure(styleConfig(), RuntimeEnvironment.getApplication()) }
    val first = renderer.renderContent(listOf(paragraph(text("First "), strong("render"))))
    val second = renderer.renderContent(listOf(paragraph(text("Second "), strong("render"))))

    assertEquals(listOf("First render"), first.spansOf(TextSpan::class.java).map { first.covered(it) })
    assertEquals(listOf("Second render"), second.spansOf(TextSpan::class.java).map { second.covered(it) })
    assertTrue(first.spansOf(TextSpan::class.java).none { span -> second.spansOf(TextSpan::class.java).any { it === span } })
  }

  @Test
  fun blocksAndTextAroundAnImageKeepTheirOwnSpans() {
    val rendered =
      render(
        styleConfig(elements = mapOf("h1" to mapOf("fontSize" to 30.0))),
        heading(1, text("Title")),
        paragraph(text("First "), strong("paragraph")),
        paragraph(text("Second paragraph")),
        paragraph(text("Before "), image(), text(" after")),
      )
    val covered = rendered.spansOf(TextSpan::class.java).map { rendered.covered(it) }

    assertEquals(listOf("Title", "First paragraph", "Second paragraph", "Before ", " after"), covered)
    // The heading's span is a different style from the paragraphs'.
    assertNotEquals(rendered.paintAt(rendered.indexOf("Title")).textSize, rendered.paintAt(rendered.indexOf("First")).textSize)
  }

  // Only the bold and italic bits: Robolectric reports a weighted typeface's weight in the rest.
  private fun Spanned.typefaceStyleAt(text: String): Int = (paintAt(indexOf(text)).typeface?.style ?: 0) and Typeface.BOLD_ITALIC

  private fun <T> Spanned.spansOf(type: Class<T>): List<T> = getSpans(0, length, type).sortedBy { getSpanStart(it) }

  private fun Spanned.covered(span: Any): String = subSequence(getSpanStart(span), getSpanEnd(span)).toString()

  private fun Spanned.indexOf(text: String): Int = toString().indexOf(text).also { assertTrue("$text is rendered", it >= 0) }

  // The paint a character draws with: its character styles applied in the order the text line applies them.
  private fun Spanned.paintAt(index: Int): TextPaint {
    val paint = TextPaint()
    getSpans(index, index + 1, CharacterStyle::class.java).forEach { it.updateDrawState(paint) }
    return paint
  }
}
