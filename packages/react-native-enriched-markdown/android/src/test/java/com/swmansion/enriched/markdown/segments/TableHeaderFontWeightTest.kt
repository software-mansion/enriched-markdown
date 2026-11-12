package com.swmansion.enriched.markdown.segments

import android.graphics.Typeface
import android.text.Layout
import com.facebook.react.bridge.JavaOnlyMap
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.utils.text.conversion.HTMLGenerator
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
class TableHeaderFontWeightTest {
  private val context = RuntimeEnvironment.getApplication()

  @Test
  fun unsetHeaderWeightKeepsTheBoldHeader() {
    assertEquals(Typeface.DEFAULT_BOLD, styleConfig(emptyMap()).tableHeaderTypeface)
  }

  @Test
  fun headerWeightAppliesToTheHeaderCells() {
    val style = styleConfig(mapOf("headerFontWeight" to "500"))
    assertEquals(500, style.tableHeaderTypeface?.weight)
    assertEquals("500", style.tableCellParagraphStyle(style.tableStyle, isHeader = true).fontWeight)
    assertEquals("normal", style.tableCellParagraphStyle(style.tableStyle, isHeader = false).fontWeight)
  }

  @Test
  fun headerWeightAppliesToAnExplicitHeaderFamily() {
    // Without a weight, an explicit header family keeps its own weight, as before.
    assertFalse(styleConfig(mapOf("headerFontFamily" to "serif")).tableHeaderTypeface!!.isBold)
    assertTrue(styleConfig(mapOf("headerFontFamily" to "serif", "headerFontWeight" to "bold")).tableHeaderTypeface!!.isBold)
  }

  @Test
  fun copiedHtmlUsesTheHeaderWeight() {
    assertTrue(tableHtml("500").contains("font-weight: 500;"))
    assertTrue(tableHtml("").contains("font-weight: 700;"))
  }

  @Test
  fun copiedHtmlRejectsAHeaderWeightThatIsNotAFontWeight() {
    val html = tableHtml("500;\" onmouseover=\"alert(1)")
    assertFalse(html, html.contains("onmouseover"))
    assertFalse(html, html.contains("font-weight: 500"))
  }

  private fun tableHtml(headerFontWeight: String): String {
    val style = MarkdownRenderTestSupport.exportStyleMap()
    (style.getMap("table") as JavaOnlyMap).putString("headerFontWeight", headerFontWeight)
    val rows =
      listOf(
        listOf(Triple<CharSequence, Boolean, Layout.Alignment>("h", true, Layout.Alignment.ALIGN_NORMAL)),
        listOf(Triple<CharSequence, Boolean, Layout.Alignment>("b", false, Layout.Alignment.ALIGN_NORMAL)),
      )
    return HTMLGenerator.generateTableHTML(rows, StyleConfig(style, context, false, 0f))
  }

  private fun styleConfig(table: Map<String, Any>) = MarkdownRenderTestSupport.tableStyleConfig(table = table)
}
