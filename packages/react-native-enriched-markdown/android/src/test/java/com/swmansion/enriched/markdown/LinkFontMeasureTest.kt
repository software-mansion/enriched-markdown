package com.swmansion.enriched.markdown

import android.graphics.Typeface
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.MetricAffectingSpan
import com.swmansion.enriched.markdown.spans.LinkFontSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class LinkFontMeasureTest {
  private fun measuredTypeface(
    text: Spanned,
    index: Int,
  ): Typeface? {
    val paint = TextPaint()
    text.getSpans(index, index + 1, MetricAffectingSpan::class.java).forEach { it.updateMeasureState(paint) }
    return paint.typeface
  }

  private fun drawnTypeface(
    text: Spanned,
    index: Int,
  ): Typeface? {
    val paint = TextPaint()
    text.getSpans(index, index + 1, CharacterStyle::class.java).forEach { it.updateDrawState(paint) }
    return paint.typeface
  }

  private fun renderLink(
    url: String,
    linkFontFamily: String,
  ): Spanned =
    render(
      styleConfig(elements = mapOf("link" to mapOf("fontFamily" to linkFontFamily))),
      paragraph(text("see "), link(url, text("reference"))),
    )

  @Test
  fun aLinkVariantFontIsUsedWhileMeasuring() {
    val rendered = renderLink("ref:x", "")
    val index = rendered.indexOf("reference")

    assertEquals(Typeface.create("monospace", Typeface.NORMAL), measuredTypeface(rendered, index))
    assertEquals(drawnTypeface(rendered, index), measuredTypeface(rendered, index))
  }

  @Test
  fun aLinkFontFamilyIsUsedWhileMeasuring() {
    val rendered = renderLink("https://x.dev", "serif")
    val index = rendered.indexOf("reference")

    assertEquals(Typeface.create("serif", Typeface.NORMAL), measuredTypeface(rendered, index))
    assertEquals(drawnTypeface(rendered, index), measuredTypeface(rendered, index))
  }

  @Test
  fun aLinkWithoutItsOwnFontKeepsTheParagraphMeasuring() {
    val rendered = renderLink("https://x.dev", "")

    assertTrue(rendered.getSpans(0, rendered.length, LinkFontSpan::class.java).isEmpty())
  }
}
