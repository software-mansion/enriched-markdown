package com.swmansion.enriched.markdown

import android.graphics.BlendModeColorFilter
import android.graphics.Color
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import androidx.core.view.children
import com.swmansion.enriched.markdown.input.EnrichedMarkdownTextInputManager
import com.swmansion.enriched.markdown.input.EnrichedMarkdownTextInputView
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.segments.MarkdownSegmentRenderer
import com.swmansion.enriched.markdown.segments.splitASTIntoSegments
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
class SelectionColorResetTest {
  private val context = RuntimeEnvironment.getApplication()

  @Test
  fun removingTheColorsRestoresTheDefaultsInNestedQuotes() {
    val view = EnrichedMarkdown(context)
    view.setMarkdownStyle(MarkdownRenderTestSupport.exportStyleMap())
    view.setSelectionColor(Color.RED)
    view.setSelectionHandleColor(Color.GREEN)

    val outer = paragraph(text("outer"))
    val inner = quote(paragraph(text("inner")))
    render(view, paragraph(text("plain")), quote(outer, inner))
    assertEquals(List(3) { listOf(Color.RED, Color.GREEN, Color.GREEN, Color.GREEN) }, colorsIn(view))

    view.setSelectionColor(null)
    view.setSelectionHandleColor(null)
    val default = listOf(EnrichedMarkdownInternalText(context).highlightColor, null, null, null)
    assertEquals(List(3) { default }, colorsIn(view))

    render(view, paragraph(text("plain")), quote(outer, inner, paragraph(text("added"))))
    assertEquals(List(4) { default }, colorsIn(view))
    view.cleanup()
  }

  @Test
  fun removingTheColorsRestoresTheDefaultsInTheCommonMarkView() {
    val view = EnrichedMarkdownText(context)
    val default = colorsOf(view)

    view.setSelectionColor(Color.RED)
    view.setSelectionHandleColor(Color.GREEN)
    assertEquals(listOf(Color.RED, Color.GREEN, Color.GREEN, Color.GREEN), colorsOf(view))

    view.setSelectionColor(null)
    view.setSelectionHandleColor(null)
    assertEquals(default, colorsOf(view))
    view.cleanup()
  }

  @Test
  fun removingTheColorRestoresTheDefaultInTheInput() {
    val view = EnrichedMarkdownTextInputView(context)
    val default = view.highlightColor
    val manager = EnrichedMarkdownTextInputManager()

    manager.setSelectionColor(view, Color.RED)
    assertEquals(Color.RED, view.highlightColor)

    manager.setSelectionColor(view, null)
    assertEquals(default, view.highlightColor)
  }

  private fun quote(vararg children: MarkdownASTNode) = MarkdownASTNode(NodeType.Blockquote, children = children.toList())

  private fun colorsOf(view: TextView): List<Int?> =
    listOf(view.highlightColor) +
      listOf(view.textSelectHandleLeft, view.textSelectHandle, view.textSelectHandleRight)
        .map { (it!!.colorFilter as BlendModeColorFilter?)?.color }

  private fun colorsIn(view: View): List<List<Int?>> =
    when (view) {
      is EnrichedMarkdownInternalText -> listOf(colorsOf(view))
      is ViewGroup -> view.children.flatMap(::colorsIn).toList()
      else -> emptyList()
    }

  private fun render(
    view: EnrichedMarkdown,
    vararg blocks: MarkdownASTNode,
  ) {
    val segments = splitASTIntoSegments(MarkdownASTNode(NodeType.Document, children = blocks.toList()))
    view.applyRenderedSegments(
      MarkdownSegmentRenderer.render(segments, view.markdownStyle!!, context, null, null),
      false,
      emptySet(),
      "",
    )
  }
}
