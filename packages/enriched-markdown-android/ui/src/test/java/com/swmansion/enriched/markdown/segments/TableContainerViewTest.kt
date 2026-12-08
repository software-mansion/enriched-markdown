@file:OptIn(InternalPluginApi::class)

package com.swmansion.enriched.markdown.segments

import android.app.Activity
import android.content.Context
import android.text.Spanned
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.swmansion.enriched.markdown.plugin.InternalPluginApi
import com.swmansion.enriched.markdown.plugin.PluginSnapshot
import com.swmansion.enriched.markdown.spans.LinkSpan
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.defaultStyle
import com.swmansion.enriched.markdown.test.TestAstFactory.lineBreak
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.table
import com.swmansion.enriched.markdown.test.TestAstFactory.tableBody
import com.swmansion.enriched.markdown.test.TestAstFactory.tableCell
import com.swmansion.enriched.markdown.test.TestAstFactory.tableHead
import com.swmansion.enriched.markdown.test.TestAstFactory.tableHeaderCell
import com.swmansion.enriched.markdown.test.TestAstFactory.tableRow
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.annotation.Config

@RunWith(AndroidJUnit4::class)
@Config(sdk = [28, 35])
class TableContainerViewTest {
  private val context: Context = ApplicationProvider.getApplicationContext()

  private fun newTableView(): TableContainerView = TableContainerView(context, defaultStyle)

  private fun gridOf(view: TableContainerView): ViewGroup = (view.getChildAt(0) as HorizontalScrollView).getChildAt(0) as ViewGroup

  private fun gridChildren(view: TableContainerView): List<View> {
    val grid = gridOf(view)
    return (0 until grid.childCount).map { grid.getChildAt(it) }
  }

  /** Row overlays are plain [View]s; every cell background is a [ViewGroup] holding one [TextView]. */
  private fun overlaysOf(view: TableContainerView): List<View> = gridChildren(view).filter { it !is ViewGroup }

  private fun cellBackgroundsOf(view: TableContainerView): List<ViewGroup> = gridChildren(view).filterIsInstance<ViewGroup>()

  /** TextView.setGravity ORs in a vertical bit of its own, so only the horizontal half is comparable. */
  private fun horizontalGravityOf(view: TextView): Int = view.gravity and Gravity.RELATIVE_HORIZONTAL_GRAVITY_MASK

  private fun textViewWithText(
    view: TableContainerView,
    expected: String,
  ): TextView =
    cellBackgroundsOf(view)
      .mapNotNull { it.getChildAt(0) as? TextView }
      .first { it.text.toString() == expected }

  private fun layOut(
    view: View,
    width: Int,
  ) {
    view.measure(
      View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
    )
    view.layout(0, 0, view.measuredWidth, view.measuredHeight)
  }

  private val threeByThreeTable =
    table(
      head =
        tableHead(
          tableRow(
            tableHeaderCell("default", text("H1")),
            tableHeaderCell("default", text("H2")),
            tableHeaderCell("default", text("H3")),
          ),
        ),
      body =
        tableBody(
          tableRow(tableCell("default", text("R1C1")), tableCell("default", text("R1C2")), tableCell("default", text("R1C3"))),
          tableRow(tableCell("default", text("R2C1")), tableCell("default", text("R2C2")), tableCell("default", text("R2C3"))),
        ),
    )

  @Test
  fun gridHoldsOneOverlayPerRowAndOneCellPerCell() {
    val view = newTableView().apply { applyTableNode(threeByThreeTable, plugins = PluginSnapshot.EMPTY) }
    layOut(view, CONTAINER_WIDTH)

    val overlays = overlaysOf(view)
    val cells = cellBackgroundsOf(view)

    assertEquals(3, overlays.size)
    assertEquals(9, cells.size)

    // Child order drives accessibility traversal, so overlays must already be in document order.
    assertEquals(listOf(1, 2, 3), overlays.map { rowNumberOf(it) })
    val byRowNumber = overlays

    val expectedRowTexts = listOf(listOf("H1", "H2", "H3"), listOf("R1C1", "R1C2", "R1C3"), listOf("R2C1", "R2C2", "R2C3"))
    byRowNumber.forEachIndexed { index, overlay ->
      val description = overlay.contentDescription.toString()
      assertNotNull(overlay.contentDescription)
      assertTrue(description.startsWith("Row "))
      expectedRowTexts[index].forEach { cellText -> assertTrue(description.contains(cellText)) }
    }
  }

  private fun rowNumberOf(overlay: View): Int =
    requireNotNull(Regex("""Row (\d+):""").find(overlay.contentDescription.toString())).groupValues[1].toInt()

  @Test
  fun headerRowOverlayIsAnAccessibilityHeadingAndBodyRowsAreNot() {
    val view = newTableView().apply { applyTableNode(threeByThreeTable, plugins = PluginSnapshot.EMPTY) }
    layOut(view, CONTAINER_WIDTH)

    val overlays = overlaysOf(view).sortedBy { rowNumberOf(it) }

    assertTrue(ViewCompat.isAccessibilityHeading(overlays[0]))
    assertFalse(ViewCompat.isAccessibilityHeading(overlays[1]))
    assertFalse(ViewCompat.isAccessibilityHeading(overlays[2]))
  }

  /** View.setScreenReaderFocusable exists only from API 28; calling it directly crashed every table render below that. */
  @Test
  @Config(sdk = [27])
  fun tableRendersBelowApi28() {
    val view = newTableView().apply { applyTableNode(threeByThreeTable, plugins = PluginSnapshot.EMPTY) }
    layOut(view, CONTAINER_WIDTH)

    assertEquals(3, overlaysOf(view).size)
  }

  @Test
  fun cellTextUsesHeaderOrBodyColorAndCarriesTheExpectedString() {
    val view = newTableView().apply { applyTableNode(threeByThreeTable, plugins = PluginSnapshot.EMPTY) }
    layOut(view, CONTAINER_WIDTH)

    val headerCell = textViewWithText(view, "H2")
    val bodyCell = textViewWithText(view, "R1C2")

    assertEquals("H2", headerCell.text.toString())
    assertEquals(defaultStyle.tableStyle.headerTextColor, headerCell.currentTextColor)

    assertEquals("R1C2", bodyCell.text.toString())
    assertEquals(defaultStyle.tableStyle.color, bodyCell.currentTextColor)
  }

  @Test
  fun cellAlignmentReachesTheTextViewGravity() {
    val node =
      table(
        body =
          tableBody(
            tableRow(
              tableCell("center", text("Centered")),
              tableCell("right", text("Righted")),
              tableCell("default", text("Started")),
            ),
          ),
      )
    val view = newTableView().apply { applyTableNode(node, plugins = PluginSnapshot.EMPTY) }
    layOut(view, CONTAINER_WIDTH)

    assertEquals(Gravity.CENTER_HORIZONTAL, horizontalGravityOf(textViewWithText(view, "Centered")))
    assertEquals(Gravity.END, horizontalGravityOf(textViewWithText(view, "Righted")))
    assertEquals(Gravity.START, horizontalGravityOf(textViewWithText(view, "Started")))
  }

  @Test
  fun columnWidthGrowsWithItsLongestCellContent() {
    val longText = "This is a substantially longer piece of cell content than its neighbour"
    val shortText = "Hi"
    val node = table(body = tableBody(tableRow(tableCell("default", text(longText)), tableCell("default", text(shortText)))))

    val view = newTableView().apply { applyTableNode(node, plugins = PluginSnapshot.EMPTY) }

    val cells = cellBackgroundsOf(view)
    assertEquals(2, cells.size)
    val firstColumnWidth = (cells[0].layoutParams as FrameLayout.LayoutParams).width
    val secondColumnWidth = (cells[1].layoutParams as FrameLayout.LayoutParams).width

    assertTrue("expected first column ($firstColumnWidth) wider than second ($secondColumnWidth)", firstColumnWidth > secondColumnWidth)
  }

  @Test
  fun wideTableScrollsWhileNarrowTableDoesNot() {
    val longCell = "A very long line of cell text that forces this column wide"
    val wideTable =
      table(
        body =
          tableBody(
            tableRow(
              tableCell("default", text(longCell)),
              tableCell("default", text(longCell)),
              tableCell("default", text(longCell)),
              tableCell("default", text(longCell)),
              tableCell("default", text(longCell)),
            ),
          ),
      )
    val narrowTable = table(body = tableBody(tableRow(tableCell("default", text("A")), tableCell("default", text("B")))))

    val wideView = newTableView().apply { applyTableNode(wideTable, plugins = PluginSnapshot.EMPTY) }
    val narrowView = newTableView().apply { applyTableNode(narrowTable, plugins = PluginSnapshot.EMPTY) }

    layOut(wideView, SCROLL_TEST_WIDTH)
    layOut(narrowView, SCROLL_TEST_WIDTH)

    val wideScrollView = wideView.getChildAt(0) as HorizontalScrollView
    val narrowScrollView = narrowView.getChildAt(0) as HorizontalScrollView

    assertTrue(wideScrollView.isHorizontalScrollBarEnabled)
    assertFalse(narrowScrollView.isHorizontalScrollBarEnabled)
  }

  @Test
  fun unboundedWidthMeasuresToTheTablesOwnWidth() {
    val view = newTableView().apply { applyTableNode(threeByThreeTable, plugins = PluginSnapshot.EMPTY) }

    view.measure(
      View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
      View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
    )

    assertTrue(view.measuredWidth > 0)
  }

  /** Links are rendered before the view exists, so a tap asks the view for its callback at tap time. */
  @Test
  fun aLinkInACellReachesTheCallbackTheViewHoldsWhenTapped() {
    val linkTable =
      table(
        head = tableHead(tableRow(tableHeaderCell("default", text("Site")))),
        body = tableBody(tableRow(tableCell("default", link("https://example.com", text("example"))))),
      )
    val rendered = RenderedTable.render(linkTable, defaultStyle, context, emptyMap(), PluginSnapshot.EMPTY, null)
    val view = newTableView().apply { applyRenderedTable(rendered) }
    val pressed = mutableListOf<String>()
    view.onLinkPress = { pressed += it }

    val cellText = textViewWithText(view, "example")
    val linkSpan = (cellText.text as Spanned).getSpans(0, cellText.text.length, LinkSpan::class.java).single()
    linkSpan.onClick(cellText)

    assertEquals(listOf("https://example.com"), pressed)
  }

  /** One rendered table can reach a second view; the first view moving on must not unhook the second's links. */
  @Test
  fun aViewMovingToAnotherTableLeavesTheLinksOfTheViewNowShowingItsOldOne() {
    val linkTable =
      table(
        head = tableHead(tableRow(tableHeaderCell("default", text("Site")))),
        body = tableBody(tableRow(tableCell("default", link("https://example.com", text("example"))))),
      )
    val rendered = RenderedTable.render(linkTable, defaultStyle, context, emptyMap(), PluginSnapshot.EMPTY, null)
    val first = newTableView().apply { applyRenderedTable(rendered) }
    val second = newTableView().apply { applyRenderedTable(rendered) }
    val pressed = mutableListOf<String>()
    second.onLinkPress = { pressed += it }

    first.applyTableNode(threeByThreeTable, plugins = PluginSnapshot.EMPTY)
    val cellText = textViewWithText(second, "example")
    (cellText.text as Spanned).getSpans(0, cellText.text.length, LinkSpan::class.java).single().onClick(cellText)

    assertEquals(listOf("https://example.com"), pressed)
  }

  /** A cached table outlives the view that showed it; a detached view lets the table's links go. */
  @Test
  fun aDetachedViewReleasesItsTablesLinksAndTakesThemBackOnReattach() {
    val linkTable =
      table(
        head = tableHead(tableRow(tableHeaderCell("default", text("Site")))),
        body = tableBody(tableRow(tableCell("default", link("https://example.com", text("example"))))),
      )
    val rendered = RenderedTable.render(linkTable, defaultStyle, context, emptyMap(), PluginSnapshot.EMPTY, null)
    val view = newTableView().apply { applyRenderedTable(rendered) }
    val root =
      Robolectric
        .buildActivity(Activity::class.java)
        .setup()
        .get()
        .findViewById<ViewGroup>(android.R.id.content)

    root.addView(view)
    root.removeView(view)
    assertNull(rendered.links.view)

    root.addView(view)
    assertSame(view, rendered.links.view)
  }

  /** A line break inside a cell lays it out on two lines, so its row is taller than a row of one-line cells. */
  @Test
  fun aCellWithALineBreakMakesItsRowTaller() {
    val node =
      table(
        body =
          tableBody(
            tableRow(tableCell("default", text("short"))),
            tableRow(tableCell("default", text("first"), lineBreak(), text("second"))),
          ),
      )

    val rendered = RenderedTable.render(node, defaultStyle, context, emptyMap(), PluginSnapshot.EMPTY, null)

    assertTrue(rendered.rowHeights[1] > rendered.rowHeights[0])
  }

  private companion object {
    const val CONTAINER_WIDTH = 720
    const val SCROLL_TEST_WIDTH = 400
  }
}
