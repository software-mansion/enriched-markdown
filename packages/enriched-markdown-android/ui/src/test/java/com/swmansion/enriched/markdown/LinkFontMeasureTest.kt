package com.swmansion.enriched.markdown

import android.graphics.Typeface
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.MetricAffectingSpan
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.swmansion.enriched.markdown.spans.LinkFontSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.defaultStyle
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleWithLink
import com.swmansion.enriched.markdown.test.TestAstFactory.document
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

@RunWith(AndroidJUnit4::class)
@Config(sdk = [28])
class LinkFontMeasureTest {
  private fun typeface(
    text: Spanned,
    index: Int,
    measuring: Boolean,
  ): Typeface? {
    val paint = TextPaint()
    if (measuring) {
      text.getSpans(index, index + 1, MetricAffectingSpan::class.java).forEach { it.updateMeasureState(paint) }
    } else {
      text.getSpans(index, index + 1, CharacterStyle::class.java).forEach { it.updateDrawState(paint) }
    }
    return paint.typeface
  }

  private fun renderLink(fontFamily: String): Spanned =
    render(
      document(paragraph(text("see "), link("https://x.dev", text("reference")))),
      styleWithLink(defaultStyle.linkStyle.copy(fontFamily = fontFamily)),
    )

  @Test
  fun aLinkFontFamilyIsUsedWhileMeasuring() {
    val rendered = renderLink("monospace")
    val index = rendered.indexOf("reference")

    assertNotEquals(typeface(rendered, 0, measuring = true), typeface(rendered, index, measuring = true))
    assertEquals(typeface(rendered, index, measuring = false), typeface(rendered, index, measuring = true))
  }

  @Test
  fun aLinkWithoutItsOwnFontKeepsTheParagraphMeasuring() {
    val rendered = renderLink("")

    assertTrue(rendered.getSpans(0, rendered.length, LinkFontSpan::class.java).isEmpty())
  }
}
