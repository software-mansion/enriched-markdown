package com.swmansion.enriched.markdown

import android.text.Spannable
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.spans.BaselineShiftSpan
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.spoiler
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class DeferredSpanTrimmedEndTest {
  private fun lineBreak() = MarkdownASTNode(NodeType.LineBreak)

  private inline fun <reified T> Spannable.textsUnder(): List<String> =
    getSpans(0, length, T::class.java).map { subSequence(getSpanStart(it), getSpanEnd(it)).toString() }

  @Test
  fun aSpoilerEndingTheTextWithALineBreakStaysOnItsText() {
    val rendered = render(styleConfig(), paragraph(spoiler(text("secret"), lineBreak())))

    assertEquals(listOf("secret"), rendered.textsUnder<SpoilerSpan>())
  }

  @Test
  fun aSpoilerEndingAPaddedQuoteWithALineBreakStaysOnItsText() {
    val quote = MarkdownASTNode(NodeType.Blockquote, children = listOf(paragraph(spoiler(text("secret"), lineBreak()))))

    val rendered = render(styleConfig(blockquote = mapOf("padding" to 8.0)), quote)

    assertEquals(listOf("secret"), rendered.textsUnder<SpoilerSpan>())
  }

  @Test
  fun aSuperscriptEndingTheTextWithALineBreakStaysOnItsText() {
    val superscript = MarkdownASTNode(NodeType.Superscript, children = listOf(text("up"), lineBreak()))

    val rendered = render(styleConfig(), paragraph(text("x"), superscript))

    assertEquals(listOf("up"), rendered.textsUnder<BaselineShiftSpan>())
  }
}
