package com.swmansion.enriched.markdown.segments

import android.animation.ValueAnimator
import android.app.Activity
import android.content.Context
import android.graphics.Bitmap
import android.provider.Settings
import android.text.NoCopySpan
import android.text.Spanned
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.spoiler
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.utils.text.ImageDownloader
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowLooper
import org.robolectric.shadows.ShadowSystemClock
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter
import java.time.Duration
import java.util.concurrent.TimeUnit

// A streamed table is applied again on every chunk. Cells whose content did not change keep their text
// views and measurements, instead of being rendered and measured again.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
// Real text measurement, so a longer cell widens its column.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TableStreamingReuseTest {
  private val context: Context get() = RuntimeEnvironment.getApplication()

  @Before
  fun useThisDensity() {
    DisplayMetricsHolder.initDisplayMetrics(context)
  }

  @After
  fun resetDensity() {
    DisplayMetricsHolder.setScreenDisplayMetrics(null)
  }

  @Test
  fun unchangedCellsKeepTheirViewsWhenRowsArrive() {
    val view = tableView()
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1")))
    val before = cellTexts(view)

    // The parser builds new nodes on every chunk: reuse goes by content, not node identity.
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")))
    val after = cellTexts(view)

    assertEquals(6, after.size)
    for (i in before.indices) assertSame("cell $i keeps its view", before[i], after[i])
    assertEquals(listOf("b", "2"), after.drop(4).map { it.text.toString() })
  }

  @Test
  fun aCellWhoseTextGrewRendersAgain() {
    val view = tableView()
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1")))
    val before = cellTexts(view)

    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "12")))
    val after = cellTexts(view)

    assertSame(before[2], after[2])
    assertNotSame(before[3], after[3])
    assertEquals("12", after[3].text.toString())
  }

  @Test
  fun repeatedCellsAreReusedButNeverShareSpans() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(LINKED, LINKED)))
    val before = cellTexts(view)

    view.applyTableNode(table(listOf("A", "B"), listOf(LINKED, LINKED), listOf("x", "y")))
    val after = cellTexts(view)

    assertSame(before[2], after[2])
    assertSame(before[3], after[3])
    // A link span holds the view it draws in: two cells sharing one would draw it in only one.
    val left = spans(after[2])
    val right = spans(after[3])
    assertTrue("the cells have spans", left.isNotEmpty())
    assertTrue("no span in both cells", left.none { span -> right.any { it === span } })
  }

  @Test
  fun aTableBuiltOverManyAppliesMatchesOneBuiltAtOnce() {
    val steps =
      listOf(
        table(listOf("Name", "Value"), listOf("a much longer name than the rest", "1")),
        // The long cell shrinks: its column narrows again.
        table(listOf("Name", "Value"), listOf("a", "1")),
        // A short row: its missing cell is a blank one.
        table(listOf("Name", "Value"), listOf("a", "1"), listOf("b")),
        table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "22"), listOf("c", "3")),
        // A row inserted in the middle, repeating cells of the rows around it: everything below it shifts.
        table(listOf("Name", "Value"), listOf("a", "1"), listOf("a", "3"), listOf("b", "22"), listOf("c", "3")),
      )
    val streamed = tableView()
    steps.forEach { streamed.applyTableNode(it) }

    val fresh = tableView()
    fresh.applyTableNode(steps.last())

    assertEquals(fresh.shownColumnWidths, streamed.shownColumnWidths)
    assertEquals(layout(fresh), layout(streamed))
    assertEquals(cellTexts(fresh).map { it.text.toString() }, cellTexts(streamed).map { it.text.toString() })
  }

  @Test
  fun aReusedCellDropsTheOffsetOfAStoppedColumnAnimation() {
    val view = tableView()
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), align = "center"))
    val header = cellTexts(view)[0]
    val narrow = header.layoutParams.width

    // A longer cell widens the column, and the widths start animating (Robolectric holds them at the start).
    val widths = view.shownColumnWidths
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf(LONG, "2"), align = "center"))
    view.animateColumnWidths(widths, 200)
    assertNotEquals("a centred cell is offset while its column widens", 0f, header.translationX)

    // The next chunk lands before the animation ends.
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf(LONG, "2"), listOf("b", "3"), align = "center"))
    val cells = cellTexts(view)

    assertSame(header, cells[0])
    assertTrue("${header.layoutParams.width} > $narrow", header.layoutParams.width > narrow)
    assertEquals(cells[4].layoutParams.width, header.layoutParams.width)
    assertEquals(0f, header.translationX)
  }

  @Test
  fun aCellReplacedWhileItsRowFadesInKeepsFadingWithIt() {
    val view = tableView()
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1")))
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")))
    // Robolectric holds the fade at its start.
    view.animateNewRows(previousRowCount = 2, durationMs = 200)

    val before = cellBackgrounds(view).last()

    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "23")))
    val (kept, replaced) = cellBackgrounds(view).takeLast(2)

    assertNotSame(before, replaced)
    assertEquals(0f, kept.alpha)
    assertEquals(kept.alpha, replaced.alpha)
    // And it finishes the fade with its row.
    ShadowLooper.idleMainLooper(200, TimeUnit.MILLISECONDS)
    assertEquals(1f, kept.alpha)
    assertEquals(1f, replaced.alpha)
  }

  @Test
  fun anUnchangedSpoilerCellKeepsItsOwnRevealWhenAnIdenticalCellChanges() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, SPOILER)))
    val before = cellTexts(view)
    spoilers(before[3]).forEach { it.markRevealed() }

    // The first of the two identical cells changes: the second keeps its own, revealed, data.
    view.applyTableNode(table(listOf("A", "B"), listOf("x", SPOILER)))
    val after = cellTexts(view)

    assertSame(before[3], after[3])
    assertTrue(spoilers(after[3]).all { it.revealed })
  }

  @Test
  fun aRevealedSpoilerDoesNotPassToAnIdenticalCell() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, SPOILER)))
    val before = cellTexts(view)
    spoilers(before[2]).forEach { it.markRevealed() }

    // The revealed cell changes: the unchanged one must not take its data and show its secret.
    view.applyTableNode(table(listOf("A", "B"), listOf("x", SPOILER)))
    val after = cellTexts(view)

    assertSame(before[3], after[3])
    assertTrue(spoilers(after[3]).none { it.revealed })
  }

  @Test
  fun aRevealedSpoilerDoesNotMoveWithAReusedCell() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "a")))
    val revealed = spoilers(cellTexts(view)[2])
    revealed.forEach { it.markRevealed() }

    // The cells swap columns: the spoiler cell is rendered again, concealed, as a fresh table shows it.
    view.applyTableNode(table(listOf("A", "B"), listOf("a", SPOILER)))
    val moved = spoilers(cellTexts(view)[3])

    assertTrue("the cell has a spoiler", moved.isNotEmpty())
    assertTrue(moved.none { it.revealed })
    assertTrue(moved.none { span -> revealed.any { it === span } })
  }

  @Test
  fun aRowMovedUpByADeletedRowDoesNotTakeItsReveal() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "a"), listOf(SPOILER, "b")))
    spoilers(cellTexts(view)[2]).forEach { it.markRevealed() }
    val second = spoilers(cellTexts(view)[4])

    // The revealed row is deleted: the other spoiler moves into its place with its own data, concealed.
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "b")))
    val moved = spoilers(cellTexts(view)[2])

    assertEquals(second, moved)
    assertTrue(moved.none { it.revealed })
  }

  @Test
  fun aRowEditedWhileTheRowAboveIsDeletedDoesNotTakeItsReveal() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "delete me"), listOf(SPOILER, "b")))
    spoilers(cellTexts(view)[2]).forEach { it.markRevealed() }

    // The revealed row is deleted and the other one edited in the same update: the remaining row is not
    // matched to the deleted row by its place, so its spoiler stays concealed.
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "bc")))
    val cells = cellTexts(view)

    assertEquals("bc", cells[3].text.toString())
    assertTrue(spoilers(cells[2]).none { it.revealed })
  }

  @Test
  fun aRowMovedDownByAnInsertedRowKeepsItsReveal() {
    val view = tableView()
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "a")))
    val revealed = spoilers(cellTexts(view)[2])
    revealed.forEach { it.markRevealed() }

    // A row is inserted above it: the revealed row moves down with its reveal, and the new row in its old
    // place shows its spoiler concealed.
    view.applyTableNode(table(listOf("A", "B"), listOf(SPOILER, "z"), listOf(SPOILER, "a")))
    val cells = cellTexts(view)

    assertEquals(revealed, spoilers(cells[4]))
    assertTrue(revealed.all { it.revealed })
    assertTrue(spoilers(cells[2]).none { it.revealed })
  }

  @Test
  fun aCellReplacedPartWayEndsItsFadeWithItsRowUnderASlowerAnimatorScale() {
    setAnimatorScale(2f)
    try {
      val view = tableView()
      view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1")))
      view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")))
      // At scale 2, the animator stretches this 200 ms fade to 400 ms.
      view.animateNewRows(previousRowCount = 2, durationMs = 200)
      // 250 ms in (the clock only: Robolectric would finish the fade on the next frame).
      ShadowSystemClock.advanceBy(Duration.ofMillis(250))

      view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "23")))
      val replaced = cellBackgrounds(view).last()

      // 150 ms of the row's fade are left, which the animator stretches from 75.
      assertEquals(75.0, replaced.animate().duration.toDouble(), 5.0)
    } finally {
      setAnimatorScale(1f)
    }
  }

  @Test
  fun aCellReplacedPartWayEndsItsFadeWithItsOwnRowWhenANewerRowIsFading() {
    val view = tableView()
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1")))
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")))
    // Row b fades in over 200 ms; 100 ms in, row c starts its own fade (the clock only, as above).
    view.animateNewRows(previousRowCount = 2, durationMs = 200)
    ShadowSystemClock.advanceBy(Duration.ofMillis(100))
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2"), listOf("c", "3")))
    view.animateNewRows(previousRowCount = 3, durationMs = 200)
    ShadowSystemClock.advanceBy(Duration.ofMillis(50))

    // A cell of row b is replaced 150 ms into its fade, and a cell of row c 50 ms into its own.
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "23"), listOf("c", "34")))
    val cells = cellBackgrounds(view)

    assertEquals(50.0, cells[5].animate().duration.toDouble(), 5.0)
    assertEquals(150.0, cells[7].animate().duration.toDouble(), 5.0)
  }

  @Test
  fun cellsKeptWhenAnAttachedTableIsRebuiltFinishTheirRowFade() {
    val view = attachedTableView()
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1")))
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2")))
    view.animateNewRows(previousRowCount = 2, durationMs = 200)
    val fading = cellBackgrounds(view).takeLast(2)

    // The next chunk rebuilds the grid, taking every cell off the window and putting the kept ones back.
    view.applyTableNode(table(listOf("Name", "Value"), listOf("a", "1"), listOf("b", "2"), listOf("c", "3")))
    assertEquals(fading, cellBackgrounds(view).subList(4, 6))

    ShadowLooper.idleMainLooper(200, TimeUnit.MILLISECONDS)
    assertEquals(listOf(1f, 1f), fading.map { it.alpha })
  }

  @Test
  fun aTableLaidOutAfterEveryApplyBreaksItsLinesLikeOneBuiltAtOnce() {
    val steps =
      listOf(
        table(listOf("Name", "Value"), listOf("short", "1")),
        // A long cell widens its column, then wraps once the table reaches the screen's width.
        table(listOf("Name", "Value"), listOf("short", "1"), listOf("$LONG $LONG $LONG $LONG", "2")),
        // It shrinks: the column narrows again, and the kept cells are resized.
        table(listOf("Name", "Value"), listOf("short", "1"), listOf("b", "2")),
        table(listOf("Name", "Value"), listOf("short", "1"), listOf("b", "2"), listOf("a wider cell than short", "3")),
      )
    val streamed = attachedTableView()
    steps.forEach {
      streamed.applyTableNode(it)
      layOut(streamed)
    }
    val fresh = attachedTableView()
    fresh.applyTableNode(steps.last())
    layOut(fresh)

    assertEquals(textLayouts(fresh), textLayouts(streamed))
  }

  @Test
  fun aRowResizedByItsImageLoadingKeepsItsNewHeightOnTheNextApply() {
    var finishLoading: (Bitmap?) -> Unit = {}
    val realLoader = ImageDownloader.remoteLoader
    ImageDownloader.remoteLoader = { _, _, _, onLoaded -> finishLoading = onLoaded }
    try {
      val chunk = table(listOf("Name", "Picture"), listOf("a", IMAGE))
      val view = attachedTableView(imageStyle())
      view.applyTableNode(chunk)
      layOut(view)
      val beforeLoad = layout(view)

      // Until it loads, the image holds its maximum height. A wide picture arrives: the image fits its
      // height to it, and the table measures its cells again.
      finishLoading(Bitmap.createBitmap(200, 20, Bitmap.Config.ARGB_8888))
      layOut(view)
      val loaded = layout(view)
      assertNotEquals("the image's row shrinks when it loads", beforeLoad, loaded)

      // The next chunk leaves the table as it was: its cells keep the sizes measured since the load.
      view.applyTableNode(chunk)
      layOut(view)
      assertEquals(loaded, layout(view))
    } finally {
      ImageDownloader.remoteLoader = realLoader
    }
  }

  @Test
  fun aCellWhoseImageFailedAsksForItAgainOnTheNextChunkAndALoadedOneDoesNot() {
    val requests = mutableListOf<String>()
    val realLoader = ImageDownloader.remoteLoader
    ImageDownloader.remoteLoader = { _, url, _, onLoaded ->
      requests += url
      // The first picture fails, the second loads.
      onLoaded(if (url.endsWith("picture.png")) null else Bitmap.createBitmap(20, 20, Bitmap.Config.ARGB_8888))
    }
    try {
      val view = tableView()
      val chunk = table(listOf("Name", "Picture"), listOf("a", IMAGE), listOf("b", LOADED_IMAGE))
      view.applyTableNode(chunk)
      view.applyTableNode(chunk)

      assertEquals(
        listOf("https://example.com/picture.png", "https://example.com/loaded.png", "https://example.com/picture.png"),
        requests,
      )
    } finally {
      ImageDownloader.remoteLoader = realLoader
    }
  }

  @Test
  fun anUnchangedCellAskingAgainForItsFailedImageKeepsItsReveal() {
    val requests = mutableListOf<String>()
    val realLoader = ImageDownloader.remoteLoader
    ImageDownloader.remoteLoader = { _, url, _, onLoaded ->
      requests += url
      onLoaded(null)
    }
    try {
      val view = tableView()
      val chunk = table(listOf("Name", "Picture"), listOf("a", SPOILED_IMAGE))
      view.applyTableNode(chunk)
      spoilers(cellTexts(view)[3]).forEach { it.markRevealed() }

      view.applyTableNode(chunk)
      val retried = spoilers(cellTexts(view)[3])

      assertEquals(2, requests.size)
      assertTrue(retried.isNotEmpty())
      assertTrue(retried.all { it.revealed })
    } finally {
      ImageDownloader.remoteLoader = realLoader
    }
  }

  private fun tableView() = TableContainerView(context, style())

  // A table in an activity's window, laid out by its own passes like one on screen.
  private fun attachedTableView(style: StyleConfig = style()): TableContainerView {
    val activity =
      Robolectric
        .buildActivity(Activity::class.java)
        .setup()
        .visible()
        .get()
    val view = TableContainerView(activity, style)
    activity.setContentView(
      FrameLayout(activity).apply {
        addView(view, FrameLayout.LayoutParams(SCREEN_WIDTH, FrameLayout.LayoutParams.WRAP_CONTENT))
      },
    )
    return view
  }

  private fun layOut(view: TableContainerView) {
    ShadowLooper.idleMainLooper()
    assertTrue("the table was laid out", !view.isLayoutRequested && view.width > 0)
  }

  // Each cell's text as laid out: its size, and where each of its lines ends and how wide it is.
  private fun textLayouts(view: TableContainerView): List<List<Any>> =
    cellTexts(view).map { text ->
      val layout = text.layout
      listOf(text.text.toString(), text.width, text.height) +
        (0 until layout.lineCount).map { listOf(layout.getLineEnd(it), layout.getLineWidth(it)) }
    }

  // The full style map JS sends, tables included.
  private fun style() = StyleConfig(MarkdownRenderTestSupport.exportStyleMap(), context, false, 0f)

  // Images up to 100 px tall, fitted to the loaded picture.
  private fun imageStyle(): StyleConfig {
    val map = MarkdownRenderTestSupport.exportStyleMap()
    (map.getMap("image") as JavaOnlyMap).apply {
      putDouble("height", 40.0)
      putDouble("maxHeight", 100.0)
      putString("resizeMode", "contain")
    }
    return StyleConfig(map, context, false, 0f)
  }

  private fun table(
    header: List<String>,
    vararg rows: List<String>,
    align: String? = null,
  ): MarkdownASTNode {
    fun cell(
      content: String,
      type: NodeType,
    ) = MarkdownASTNode(
      type,
      attributes = align?.let { mapOf("align" to it) } ?: emptyMap(),
      children =
        listOf(
          when (content) {
            LINKED -> link("https://example.com", text("docs"))
            SPOILER -> spoiler(text("secret"))
            SPOILED_IMAGE -> spoiler(image("https://example.com/hidden.png"))
            IMAGE -> image("https://example.com/picture.png")
            LOADED_IMAGE -> image("https://example.com/loaded.png")
            else -> text(content)
          },
        ),
    )

    fun row(
      cells: List<String>,
      type: NodeType,
    ) = MarkdownASTNode(NodeType.TableRow, children = cells.map { cell(it, type) })
    return MarkdownASTNode(
      NodeType.Table,
      children =
        listOf(
          MarkdownASTNode(NodeType.TableHead, children = listOf(row(header, NodeType.TableHeaderCell))),
          MarkdownASTNode(NodeType.TableBody, children = rows.map { row(it, NodeType.TableCell) }),
        ),
    )
  }

  private fun grid(view: TableContainerView) = (view.getChildAt(0) as ViewGroup).getChildAt(0) as ViewGroup

  // The cells' backgrounds in reading order, blank cells included.
  private fun cellBackgrounds(view: TableContainerView): List<ViewGroup> {
    val grid = grid(view)
    return (0 until grid.childCount).mapNotNull { grid.getChildAt(it) as? ViewGroup }
  }

  // The cells' text views in reading order: each cell's background holds its text.
  private fun cellTexts(view: TableContainerView): List<TextView> = cellBackgrounds(view).mapNotNull { it.getChildAt(0) as? TextView }

  // The text's own spans, without the TextView's selection markers (shared singletons).
  private fun spans(text: TextView): List<Any> =
    (text.text as Spanned).let { it.getSpans(0, it.length, Any::class.java).filterNot { span -> span is NoCopySpan } }

  private fun spoilers(text: TextView): List<SpoilerSpan> =
    (text.text as Spanned).let { it.getSpans(0, it.length, SpoilerSpan::class.java).toList() }

  // The scale the system stretches animations by, as the table reads it and as the animators apply it.
  private fun setAnimatorScale(scale: Float) {
    Settings.Global.putFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, scale)
    ReflectionHelpers.callStaticMethod<Unit>(
      ValueAnimator::class.java,
      "setDurationScale",
      ClassParameter.from(Float::class.javaPrimitiveType, scale),
    )
  }

  // Where every view of the grid sits, and how large it is.
  private fun layout(view: TableContainerView): List<List<Int>> {
    val out = mutableListOf<List<Int>>()

    fun add(child: View) {
      val params = child.layoutParams as FrameLayout.LayoutParams
      out.add(listOf(params.leftMargin, params.topMargin, params.width, params.height))
      if (child is ViewGroup) for (i in 0 until child.childCount) add(child.getChildAt(i))
    }
    val grid = grid(view)
    for (i in 0 until grid.childCount) add(grid.getChildAt(i))
    return out
  }

  private companion object {
    const val LINKED = "<link>"
    const val SPOILER = "<spoiler>"
    const val SPOILED_IMAGE = "<spoiler with an image>"
    const val IMAGE = "<image>"
    const val LOADED_IMAGE = "<loaded image>"
    const val LONG = "a much longer name than before"
    const val SCREEN_WIDTH = 360
  }
}
