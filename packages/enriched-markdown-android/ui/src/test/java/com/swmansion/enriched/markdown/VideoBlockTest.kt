@file:OptIn(InternalPluginApi::class)

package com.swmansion.enriched.markdown

import android.content.ClipboardManager
import android.content.Context
import android.text.Selection
import android.text.Spannable
import android.view.View
import androidx.appcompat.view.menu.MenuBuilder
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.plugin.InternalPluginApi
import com.swmansion.enriched.markdown.segments.TableContainerView
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.renderSegmentsOf
import com.swmansion.enriched.markdown.test.TestAstFactory.blockquote
import com.swmansion.enriched.markdown.test.TestAstFactory.document
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.table
import com.swmansion.enriched.markdown.test.TestAstFactory.tableBody
import com.swmansion.enriched.markdown.test.TestAstFactory.tableCell
import com.swmansion.enriched.markdown.test.TestAstFactory.tableRow
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.test.TestAstFactory.video
import com.swmansion.enriched.markdown.utils.text.conversion.MarkdownExtractor
import com.swmansion.enriched.markdown.utils.text.view.createSelectionActionModeCallback
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

/** There is no video player yet: the video shows nothing and the text around it stays. */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [28, 35])
class VideoBlockTest {
  private val context = ApplicationProvider.getApplicationContext<Context>()
  private val clip = video("https://example.com/a.mp4")
  private val withVideo = document(paragraph(text("Before")), clip, paragraph(text("After")))
  private val withoutVideo = document(paragraph(text("Before")), paragraph(text("After")))

  @Test
  fun textAroundAVideoLooksAsWithoutIt() {
    val container = container(withVideo)
    val expected = container(withoutVideo)

    assertEquals(
      "Before\nAfter",
      container
        .onlyText()
        .text
        .lines()
        .filter { it.isNotBlank() }
        .joinToString("\n"),
    )
    assertEquals(expected.onlyText().text.toString(), container.onlyText().text.toString())
    assertEquals(expected.measuredHeight, container.measuredHeight)
  }

  @Test
  fun videoLeavesNoEmptyLine() {
    fun cells() = table(body = tableBody(tableRow(tableCell("default", text("Cell")))))

    val betweenTables = container(document(cells(), clip, cells()))
    assertEquals(2, betweenTables.childCount)
    assertTrue(betweenTables.getChildAt(1) is TableContainerView)

    assertEquals(0, container(document(clip)).childCount)
    assertEquals(
      container(document(paragraph(text("Before")))).measuredHeight,
      container(document(paragraph(text("Before")), clip)).measuredHeight,
    )
  }

  @Test
  fun videoInAQuoteKeepsTheQuote() {
    val text = container(document(blockquote(paragraph(text("Quoted")), clip, paragraph(text("End"))))).onlyText().text.toString()

    assertTrue(text, text.contains("Quoted"))
    assertTrue(text, text.contains("End"))
  }

  @Test
  fun copiesTheTextAroundAVideo() {
    val view = container(withVideo).onlyText()
    Selection.selectAll(view.text as Spannable)

    val markdown = requireNotNull(MarkdownExtractor.getMarkdownForSelection(view))
    assertEquals(listOf("Before", "After"), markdown.lines().filter { it.isNotBlank() })

    val menu = MenuBuilder(context)
    menu.add(0, android.R.id.copy, 0, "Copy")
    createSelectionActionModeCallback(view).onActionItemClicked(null, menu.findItem(android.R.id.copy))
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    val plain = requireNotNull(clipboard.primaryClip).getItemAt(0).text.toString()
    assertEquals(listOf("Before", "After"), plain.lines().filter { it.isNotBlank() })
  }

  @Test
  fun screenReaderReadsOnlyTheTextAroundAVideo() {
    val view = container(withVideo).onlyText()
    view.accessibilityHelper.invalidateAccessibilityItems()
    val provider = requireNotNull(view.accessibilityHelper.getAccessibilityNodeProvider(view))

    val root = requireNotNull(provider.createAccessibilityNodeInfo(View.NO_ID))
    assertEquals(2, root.childCount)
    assertEquals(
      listOf("Before", "After"),
      (0 until 2).map { requireNotNull(provider.createAccessibilityNodeInfo(it)).contentDescription.toString() },
    )
  }

  private fun container(document: MarkdownASTNode): EnrichedMarkdown =
    EnrichedMarkdown(context).apply {
      applyRenderedSegments(renderSegmentsOf(document))
      measure(
        View.MeasureSpec.makeMeasureSpec(600, View.MeasureSpec.EXACTLY),
        View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
      )
      layout(0, 0, measuredWidth, measuredHeight)
    }

  private fun EnrichedMarkdown.onlyText(): EnrichedMarkdownInternalText {
    assertEquals(1, childCount)
    return getChildAt(0) as EnrichedMarkdownInternalText
  }
}
