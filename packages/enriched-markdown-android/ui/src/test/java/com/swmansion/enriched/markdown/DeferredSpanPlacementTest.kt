package com.swmansion.enriched.markdown

import android.text.Spanned
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.spans.BaselineShiftSpan
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleWithBlockMarginTop
import com.swmansion.enriched.markdown.test.TestAstFactory.admonition
import com.swmansion.enriched.markdown.test.TestAstFactory.blockquote
import com.swmansion.enriched.markdown.test.TestAstFactory.document
import com.swmansion.enriched.markdown.test.TestAstFactory.heading
import com.swmansion.enriched.markdown.test.TestAstFactory.lineBreak
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.spoiler
import com.swmansion.enriched.markdown.test.TestAstFactory.superscript
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

@RunWith(AndroidJUnit4::class)
@Config(sdk = [28])
class DeferredSpanPlacementTest {
  private fun inlineContent() = arrayOf(text("a "), superscript(text("sup")), text(" b "), spoiler(text("hidden")), text(" c"))

  private inline fun <reified T> Spanned.textsUnder(): List<String> =
    getSpans(0, length, T::class.java).map { subSequence(getSpanStart(it), getSpanEnd(it)).toString() }

  private fun assertSpansCoverTheirText(
    block: MarkdownASTNode,
    marginTop: Float = 12f,
    blockquotePadding: Float = 0f,
  ) {
    val rendered = render(document(block), styleWithBlockMarginTop(marginTop, blockquotePadding))

    assertEquals(listOf("sup"), rendered.textsUnder<BaselineShiftSpan>())
    assertEquals(listOf("hidden"), rendered.textsUnder<SpoilerSpan>())
  }

  @Test
  fun aParagraphMarginTopKeepsSuperscriptAndSpoilerOnTheirText() {
    assertSpansCoverTheirText(paragraph(*inlineContent()))
  }

  @Test
  fun aHeadingMarginTopKeepsSuperscriptAndSpoilerOnTheirText() {
    assertSpansCoverTheirText(heading(2, *inlineContent()))
  }

  @Test
  fun aBlockquoteMarginTopKeepsSuperscriptAndSpoilerOnTheirText() {
    assertSpansCoverTheirText(blockquote(paragraph(*inlineContent())))
  }

  @Test
  fun aBlockquotePaddingKeepsSuperscriptAndSpoilerOnTheirText() {
    assertSpansCoverTheirText(blockquote(paragraph(*inlineContent())), marginTop = 0f, blockquotePadding = 8f)
  }

  @Test
  fun anAdmonitionHeaderKeepsSuperscriptAndSpoilerOnTheirText() {
    assertSpansCoverTheirText(admonition("note", paragraph(*inlineContent())), marginTop = 0f)
  }

  @Test
  fun aSpoilerEndingTheDocumentWithALineBreakStaysOnItsText() {
    val rendered = render(document(admonition("note", paragraph(spoiler(text("secret"), lineBreak())))), styleWithBlockMarginTop(0f))

    assertEquals(listOf("secret"), rendered.textsUnder<SpoilerSpan>())
  }

  @Test
  fun aSpoilerEndingAParagraphWithAMarginTopAndALineBreakStaysOnItsText() {
    val rendered = render(document(paragraph(spoiler(text("secret"), lineBreak()))), styleWithBlockMarginTop(12f))

    assertEquals(listOf("secret"), rendered.textsUnder<SpoilerSpan>())
  }
}
