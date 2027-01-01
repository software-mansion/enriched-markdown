package com.swmansion.enriched.markdown.segments

import android.view.ViewGroup
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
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
class TableColumnWidthTest {
  private val context = RuntimeEnvironment.getApplication()
  private val density get() = context.resources.displayMetrics.density
  private val longCell = "word ".repeat(40).trim()

  @Test
  fun minColumnWidthWidensShortColumns() {
    val width = tableWidth(table(listOf("a", "b"), listOf("c", "d")), mapOf("minColumnWidth" to 120.0))
    assertEquals(ceil(240 * density).toInt(), width)
  }

  @Test
  fun maxColumnWidthCapsColumnsAndWrapsTheirText() {
    val node = table(listOf("a"), listOf(longCell))
    val narrow = mapOf("maxColumnWidth" to 100.0)

    // A wrapped column is as wide as its widest line, so it ends up a little narrower than the limit.
    val width = tableWidth(node, narrow)
    assertTrue("$width", width <= ceil(100 * density).toInt() && width > 50 * density)
    assertTrue(tableHeight(node, narrow) > tableHeight(node, emptyMap()))
  }

  @Test
  fun maxColumnWidthExcludesTheCellPadding() {
    val node = table(listOf("a"), listOf(longCell))
    val unpadded = tableWidth(node, mapOf("maxColumnWidth" to 100.0))
    val padded = tableWidth(node, mapOf("maxColumnWidth" to 100.0, "cellPaddingHorizontal" to 10.0))
    // The text wraps at the same width either way, and the padding is added around it.
    assertEquals(unpadded + ceil(20 * density).toInt(), padded)
  }

  private fun table(vararg rows: List<String>): MarkdownASTNode {
    fun row(
      cells: List<String>,
      cellType: NodeType,
    ) = MarkdownASTNode(NodeType.TableRow, children = cells.map { MarkdownASTNode(cellType, children = listOf(text(it))) })

    return MarkdownASTNode(
      NodeType.Table,
      children =
        listOf(
          MarkdownASTNode(NodeType.TableHead, children = listOf(row(rows.first(), NodeType.TableHeaderCell))),
          MarkdownASTNode(NodeType.TableBody, children = rows.drop(1).map { row(it, NodeType.TableCell) }),
        ),
    )
  }

  private fun tableWidth(
    node: MarkdownASTNode,
    table: Map<String, Any>,
  ): Int {
    val view = TableContainerView(context, MarkdownRenderTestSupport.tableStyleConfig(table = table))
    view.applyTableNode(node)
    val grid = (view.getChildAt(0) as ViewGroup).getChildAt(0)
    return grid.layoutParams.width
  }

  private fun tableHeight(
    node: MarkdownASTNode,
    table: Map<String, Any>,
  ): Float = TableContainerView.measureTableNodeHeight(node, MarkdownRenderTestSupport.tableStyleConfig(table = table), context)
}
