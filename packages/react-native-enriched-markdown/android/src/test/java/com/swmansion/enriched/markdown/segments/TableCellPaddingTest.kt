package com.swmansion.enriched.markdown.segments

import android.view.View
import android.view.ViewGroup
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.ceil

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TableCellPaddingTest {
  private val context get() = RuntimeEnvironment.getApplication()
  private val density get() = context.resources.displayMetrics.density

  @Test
  fun startAndEndPaddingWidenTheColumnByTheirSum() {
    val unpadded = grid(start = 0.0, end = 0.0).layoutParams.width
    val padded = grid(start = 4.0, end = 20.0).layoutParams.width
    assertEquals(unpadded + ceil(24 * density).toInt(), padded)
  }

  @Test
  fun textStartsAfterTheStartPadding() {
    assertEquals(ceil(30 * density).toInt(), firstCellTextLeftMargin(start = 30.0, end = 0.0))
  }

  @Test
  fun startPaddingIsOnTheRightInARightToLeftLayout() {
    RuntimeEnvironment.setQualifiers("+ldrtl")
    assertEquals(View.LAYOUT_DIRECTION_RTL, context.resources.configuration.layoutDirection)
    assertEquals(0, firstCellTextLeftMargin(start = 30.0, end = 0.0))
    assertEquals(ceil(30 * density).toInt(), firstCellTextLeftMargin(start = 0.0, end = 30.0))
  }

  private fun grid(
    start: Double,
    end: Double,
  ): ViewGroup {
    fun row(type: NodeType) =
      MarkdownASTNode(NodeType.TableRow, children = listOf(MarkdownASTNode(type, children = listOf(text("WWWWWWW")))))

    val node =
      MarkdownASTNode(
        NodeType.Table,
        children =
          listOf(
            MarkdownASTNode(NodeType.TableHead, children = listOf(row(NodeType.TableHeaderCell))),
            MarkdownASTNode(NodeType.TableBody, children = listOf(row(NodeType.TableCell))),
          ),
      )
    val style = MarkdownRenderTestSupport.tableStyleConfig(table = mapOf("cellPaddingStart" to start, "cellPaddingEnd" to end))
    val view = TableContainerView(context, style)
    view.applyTableNode(node)
    return (view.getChildAt(0) as ViewGroup).getChildAt(0) as ViewGroup
  }

  // The grid's children are row accessibility overlays and cell backgrounds; a cell background holds its text view.
  private fun firstCellTextLeftMargin(
    start: Double,
    end: Double,
  ): Int {
    val grid = grid(start, end)
    val cell = (0 until grid.childCount).map { grid.getChildAt(it) }.first { it is ViewGroup && it.childCount > 0 } as ViewGroup
    return (cell.getChildAt(0).layoutParams as ViewGroup.MarginLayoutParams).leftMargin
  }
}
