package com.swmansion.enriched.markdown

import android.text.Spannable
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.spans.BaselineShiftSpan
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.heading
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
class MarginTopDeferredSpansTest {
  private fun superscript(vararg children: MarkdownASTNode) = MarkdownASTNode(NodeType.Superscript, children = children.toList())

  private fun blockquote(vararg children: MarkdownASTNode) = MarkdownASTNode(NodeType.Blockquote, children = children.toList())

  private fun inlineContent() = arrayOf(text("a "), superscript(text("sup")), text(" b "), spoiler(text("hidden")), text(" c"))

  private inline fun <reified T> Spannable.textsUnder(): List<String> =
    getSpans(0, length, T::class.java).map { subSequence(getSpanStart(it), getSpanEnd(it)).toString() }

  private fun assertSpansCoverTheirText(rendered: Spannable) {
    assertEquals(listOf("sup"), rendered.textsUnder<BaselineShiftSpan>())
    assertEquals(listOf("hidden"), rendered.textsUnder<SpoilerSpan>())
  }

  @Test
  fun aParagraphMarginTopKeepsSuperscriptAndSpoilerOnTheirText() {
    val style = styleConfig(elements = mapOf("paragraph" to mapOf("marginTop" to 12.0)))

    assertSpansCoverTheirText(render(style, paragraph(*inlineContent())))
  }

  @Test
  fun aHeadingMarginTopKeepsSuperscriptAndSpoilerOnTheirText() {
    val style = styleConfig(elements = mapOf("h2" to mapOf("marginTop" to 12.0)))

    assertSpansCoverTheirText(render(style, heading(2, *inlineContent())))
  }

  @Test
  fun aBlockquoteMarginTopKeepsSuperscriptAndSpoilerOnTheirText() {
    val style = styleConfig(blockquote = mapOf("marginTop" to 12.0))

    assertSpansCoverTheirText(render(style, blockquote(paragraph(*inlineContent()))))
  }

  @Test
  fun aParagraphMarginTopInsideABlockquoteKeepsSuperscriptAndSpoilerOnTheirText() {
    val style = styleConfig(elements = mapOf("paragraph" to mapOf("marginTop" to 12.0)))

    assertSpansCoverTheirText(render(style, blockquote(paragraph(*inlineContent()))))
  }

  @Test
  fun aParagraphMarginTopKeepsASpoilerEndingTheTextWithALineBreakOnItsText() {
    val style = styleConfig(elements = mapOf("paragraph" to mapOf("marginTop" to 12.0)))

    val rendered = render(style, paragraph(spoiler(text("hidden"), MarkdownASTNode(NodeType.LineBreak))))

    assertEquals(listOf("hidden"), rendered.textsUnder<SpoilerSpan>())
  }
}
