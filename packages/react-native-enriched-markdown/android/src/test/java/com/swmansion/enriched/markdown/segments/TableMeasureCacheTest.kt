package com.swmansion.enriched.markdown.segments

import android.content.Context
import android.text.Layout
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.facebook.yoga.YogaMeasureMode
import com.swmansion.enriched.markdown.MeasurementStore
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.listItem
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.test.TestAstFactory.unorderedList
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.concurrent.ConcurrentHashMap
import kotlin.random.Random

// A view's table measured again, as when its document is appended to without `streaming`, renders and
// measures only the cells its last measure did not, and comes to the height a fresh measure does.
// MeasurementStore's own measure renders through the native parser, which the JVM lacks, so these
// measure tables and quotes directly, with the cells MeasurementStore keeps for a view.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
// Real text measurement, so a longer cell widens its column.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TableMeasureCacheTest {
  private val context: Context get() = RuntimeEnvironment.getApplication()
  private val views = ConcurrentHashMap<Int, TableContainerView.MeasuredCells>()

  @Before
  fun useThisDensity() {
    DisplayMetricsHolder.initDisplayMetrics(context)
  }

  @After
  fun resetDensity() {
    DisplayMetricsHolder.setScreenDisplayMetrics(null)
  }

  @Test
  fun aTableMeasuredOverManyUpdatesComesToTheHeightOfAFreshMeasure() {
    val steps =
      listOf(
        table(listOf("Name", "Value"), listOf("a", "1")),
        table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")),
        // A long cell widens its column, and wraps: every row is measured at the new width.
        table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "a value long enough to wrap in its column ".repeat(4))),
        // It shrinks again: the column narrows back.
        table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")),
        // A row deleted, and a short row.
        table(listOf("Name", "Value"), listOf("b", "2"), listOf("c")),
        // A third column.
        table(listOf("Name", "Value", "More"), listOf("b", "2", "x"), listOf("c")),
      )
    for (step in steps) assertEquals(freshHeight(step), keptHeight(step))
  }

  @Test
  fun repeatedAndEmptyCellsInColumnsOfEveryWidthComeToTheHeightOfAFreshMeasure() {
    // Values repeated across columns of different widths, in the header too, edited at random.
    val values = listOf("", "Yes", "-", "Name", "a much longer value that wraps once its column is narrow enough ")
    val random = Random(7)
    val rows = mutableListOf(List(4) { values.random(random) })
    repeat(60) {
      when (random.nextInt(4)) {
        0 -> {
          rows.add(List(4) { values.random(random) })
        }

        1 -> {
          if (rows.size > 2) rows.removeAt(1 + random.nextInt(rows.size - 1))
        }

        else -> {
          val row = random.nextInt(rows.size)
          rows[row] = rows[row].toMutableList().also { it[random.nextInt(4)] = values.random(random) }
        }
      }
      val step = table(rows.first(), *rows.drop(1).toTypedArray())
      assertEquals(freshHeight(step), keptHeight(step))
    }
  }

  @Test
  fun cellsMeasuredBeforeAreNotRenderedAgain() {
    keptHeight(table(listOf("Name"), listOf("a")))
    val kept = cells().take(key("a"))

    // The parser builds new nodes for every update: cells are kept by content.
    keptHeight(table(listOf("Name"), listOf("a"), listOf("b")))

    assertSame(kept, cells().take(key("a")))
  }

  @Test
  fun cellsTheLastMeasureDidNotUseAreLetGoAsItFinishes() {
    keptHeight(table(listOf("Name"), listOf("a"), listOf("b")))
    val dropped = cells().take(key("a"))

    // A measure without the row: its cell is not held while the view is not measured again.
    keptHeight(table(listOf("Name"), listOf("b")))
    assertNull(cells().take(key("a")))

    // With it again: its cell is rendered anew.
    keptHeight(table(listOf("Name"), listOf("a"), listOf("b")))
    assertNotSame(dropped, cells().take(key("a")))
  }

  @Test
  fun cellsAreLetGoOnlyOnceNoMeasureOfTheViewIsRunning() {
    keptHeight(table(listOf("Name"), listOf("a"), listOf("b")))
    val kept = cells().take(key("a"))

    // Two measures at once: the first to finish leaves the other the cells it has yet to use.
    val first = TableContainerView.MeasuredCells.forDocument(views, VIEW, LAYOUT)
    TableContainerView.measureTableNodeHeight(table(listOf("Name"), listOf("a"), listOf("b")), style(), context, first)
    val second = TableContainerView.MeasuredCells.forDocument(views, VIEW, LAYOUT)
    first.finishDocument()
    assertSame(kept, second.take(key("a")))

    // Both done: what neither used since is let go, and what the second used stays.
    second.finishDocument()
    assertNull(cells().take(key("b")))
    assertSame(kept, cells().take(key("a")))
  }

  @Test
  fun cellsWhoseSizeChangesAsTheyLoadAreNotKept() {
    val imageCell = MarkdownASTNode(NodeType.TableCell, children = listOf(image("https://example.com/a.png")))
    val withImage =
      MarkdownASTNode(
        NodeType.Table,
        children =
          listOf(
            MarkdownASTNode(NodeType.TableHead, children = listOf(row(listOf("Name"), NodeType.TableHeaderCell))),
            MarkdownASTNode(NodeType.TableBody, children = listOf(MarkdownASTNode(NodeType.TableRow, children = listOf(imageCell)))),
          ),
      )

    keptHeight(withImage)

    assertNull(
      cells().take(TableContainerView.MeasuredCellKey(TableContainerView.CellKey(SegmentSignature.signatureForNode(imageCell), false), 0)),
    )
  }

  @Test
  fun anotherLayoutStartsOverAndAMeasureStillRunningKeepsItsOwnCells() {
    keptHeight(table(listOf("Name"), listOf("a")))
    val running = cells()

    // The style, font scale, density or direction changed: what MeasurementStore keys a view's cells by.
    val restarted = TableContainerView.MeasuredCells.forDocument(views, VIEW, "another layout")

    assertNotSame(running, restarted)
    assertNull(restarted.take(key("a")))
    assertNotNull(running.take(key("a")))
  }

  @Test
  fun aViewWhoseMarkdownIsClearedLetsGoOfItsCells() {
    @Suppress("UNCHECKED_CAST")
    val stored =
      MeasurementStore::class.java.getDeclaredField("tableCells").run {
        isAccessible = true
        get(MeasurementStore) as ConcurrentHashMap<Int, TableContainerView.MeasuredCells>
      }
    val running = TableContainerView.MeasuredCells.forDocument(stored, VIEW, LAYOUT)
    try {
      TableContainerView.measureTableNodeHeight(table(listOf("Name"), listOf("a")), style(), context, running)

      // Measured without markdown, while the table's measure is still running.
      MeasurementStore.getMeasureById(context, VIEW, 1000f, YogaMeasureMode.EXACTLY, 0f, YogaMeasureMode.UNDEFINED, null)

      assertNull(stored[VIEW])
      assertNotNull(running.take(key("a")))
    } finally {
      running.finishDocument()
      MeasurementStore.release(VIEW)
    }
  }

  @Test
  fun aTableInAQuoteIsMeasuredWithTheViewsCells() {
    val quote = MarkdownASTNode(NodeType.Blockquote, children = listOf(table(listOf("Name"), listOf("a"))))
    val cells = TableContainerView.MeasuredCells.forDocument(views, VIEW, LAYOUT)

    val kept = BlockquoteContainerView.measureBlockquoteNodeHeight(quote, style(), context, 1000f, tableCells = cells)

    assertNotNull(cells.take(key("a")))
    assertEquals(BlockquoteContainerView.measureBlockquoteNodeHeight(quote, style(), context, 1000f), kept)
  }

  @Test
  fun tablesInsideListsAndQuotesReuseTheViewsMeasuredCells() {
    fun quote(child: MarkdownASTNode) = MarkdownASTNode(NodeType.Blockquote, children = listOf(child))
    val table = table(listOf("Name"), listOf("a"))
    val list = unorderedList(listItem(table))
    val blocks = listOf(list, quote(list), unorderedList(listItem(quote(table))), unorderedList(listItem(quote(list))))
    for (block in blocks) {
      views.clear()

      fun measure(cells: TableContainerView.MeasuredCells? = null): Float {
        val style = style()
        val document = MarkdownASTNode(NodeType.Document, children = listOf(block))
        val rendered = MarkdownSegmentRenderer.render(splitASTIntoSegments(document), style, context, null, null)
        return SegmentHeightMeasurer
          .measureRootStack(
            rendered,
            style,
            context,
            1000f,
            style.paragraphStyle.fontSize,
            Layout.BREAK_STRATEGY_SIMPLE,
            false,
            { 0f },
            tableCells = cells,
          ).heightPx
      }
      val fresh = measure()
      val first = TableContainerView.MeasuredCells.forDocument(views, VIEW, LAYOUT)
      try {
        assertEquals(fresh, measure(first))
      } finally {
        first.finishDocument()
      }
      val kept = cells().take(key("a"))
      assertNotNull("The nested table must use the view's cell cache", kept)
      val second = TableContainerView.MeasuredCells.forDocument(views, VIEW, LAYOUT)
      try {
        assertEquals(fresh, measure(second))
      } finally {
        second.finishDocument()
      }
      assertSame(kept, cells().take(key("a")))
    }
  }

  // A new style per measure, as MeasurementStore builds one.
  private fun style() = StyleConfig(MarkdownRenderTestSupport.exportStyleMap(), context, false, 0f)

  private fun freshHeight(table: MarkdownASTNode) = TableContainerView.measureTableNodeHeight(table, style(), context)

  // A document measure of the view, as MeasurementStore makes one.
  private fun keptHeight(table: MarkdownASTNode): Float {
    val cells = TableContainerView.MeasuredCells.forDocument(views, VIEW, LAYOUT)
    try {
      return TableContainerView.measureTableNodeHeight(table, style(), context, cells)
    } finally {
      cells.finishDocument()
    }
  }

  // The view's cells, without starting another measure.
  private fun cells() = requireNotNull(views[VIEW])

  private fun key(content: String) =
    TableContainerView.MeasuredCellKey(
      TableContainerView.CellKey(
        SegmentSignature.signatureForNode(MarkdownASTNode(NodeType.TableCell, children = listOf(text(content)))),
        false,
      ),
      0,
    )

  private fun row(
    cells: List<String>,
    type: NodeType,
  ) = MarkdownASTNode(NodeType.TableRow, children = cells.map { MarkdownASTNode(type, children = listOf(text(it))) })

  private fun table(
    header: List<String>,
    vararg rows: List<String>,
  ) = MarkdownASTNode(
    NodeType.Table,
    children =
      listOf(
        MarkdownASTNode(NodeType.TableHead, children = listOf(row(header, NodeType.TableHeaderCell))),
        MarkdownASTNode(NodeType.TableBody, children = rows.map { row(it, NodeType.TableCell) }),
      ),
  )

  private companion object {
    const val VIEW = 1
    const val LAYOUT = "layout"
  }
}
