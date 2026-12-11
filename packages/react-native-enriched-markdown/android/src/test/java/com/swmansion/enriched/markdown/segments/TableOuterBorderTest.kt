package com.swmansion.enriched.markdown.segments

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.view.View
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
import kotlin.math.abs

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TableOuterBorderTest {
  private val context get() = RuntimeEnvironment.getApplication()

  @Test
  fun outerBorderIsDrawnByDefault() {
    val table = render(outerBorder = true, borderColor = Color.BLACK)
    assertTrue(table.brightness(1, table.rowBoundary / 2) < 128)
    assertTrue(table.brightness(table.columnBoundary / 2, 1) < 128)
  }

  @Test
  fun hiddenOuterBorderKeepsTheLinesBetweenCells() {
    val table = render(outerBorder = false, borderColor = Color.BLACK)
    assertEquals(255, table.brightness(1, table.rowBoundary / 2))
    assertEquals(255, table.brightness(table.columnBoundary / 2, 1))
    assertTrue(table.brightness(table.columnBoundary + 1, table.rowBoundary / 2) < 128)
    assertTrue(table.brightness(table.columnBoundary / 2, table.rowBoundary + 1) < 128)
  }

  @Test
  fun translucentLinesAreNotDarkerWhereTheyCross() {
    val table = render(outerBorder = false, borderColor = Color.argb(128, 0, 0, 0))
    val line = table.brightness(table.columnBoundary / 2, table.rowBoundary + 1)
    val crossing = table.brightness(table.columnBoundary + 1, table.rowBoundary + 1)
    assertTrue(line < 255)
    assertTrue("$crossing vs $line", abs(crossing - line) <= 2)
  }

  private class RenderedTable(
    val bitmap: Bitmap,
    val columnBoundary: Int,
    val rowBoundary: Int,
  ) {
    fun brightness(
      x: Int,
      y: Int,
    ): Int = Color.red(bitmap.getPixel(x, y))
  }

  // A 2x2 table with invisible text, so the only dark pixels are the borders.
  private fun render(
    outerBorder: Boolean,
    borderColor: Int,
  ): RenderedTable {
    fun row(
      type: NodeType,
      vararg cells: String,
    ) = MarkdownASTNode(NodeType.TableRow, children = cells.map { MarkdownASTNode(type, children = listOf(text(it))) })

    val node =
      MarkdownASTNode(
        NodeType.Table,
        children =
          listOf(
            MarkdownASTNode(NodeType.TableHead, children = listOf(row(NodeType.TableHeaderCell, "a", "b"))),
            MarkdownASTNode(NodeType.TableBody, children = listOf(row(NodeType.TableCell, "c", "d"))),
          ),
      )
    val style =
      MarkdownRenderTestSupport.tableStyleConfig(
        table =
          mapOf(
            "outerBorder" to outerBorder,
            "borderColor" to borderColor,
            "borderWidth" to 4.0,
            "cellPaddingVertical" to 8.0,
            "color" to Color.TRANSPARENT,
            "headerTextColor" to Color.TRANSPARENT,
          ),
      )
    val view = TableContainerView(context, style)
    view.applyTableNode(node)
    val widthSpec = View.MeasureSpec.makeMeasureSpec(1000, View.MeasureSpec.EXACTLY)
    val heightSpec = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
    view.measure(widthSpec, heightSpec)
    view.layout(0, 0, view.measuredWidth, view.measuredHeight)

    val grid = (view.getChildAt(0) as ViewGroup).getChildAt(0) as ViewGroup
    val bitmap = Bitmap.createBitmap(grid.width, grid.height, Bitmap.Config.ARGB_8888)
    bitmap.eraseColor(Color.WHITE)
    grid.draw(Canvas(bitmap))

    // The second column's cell background starts at the line between the columns, and the body row's at the line below the header.
    val cells = (0 until grid.childCount).map { grid.getChildAt(it) }.filter { it is ViewGroup }
    return RenderedTable(bitmap, columnBoundary = cells[1].left, rowBoundary = cells[2].top)
  }
}
