package com.swmansion.enriched.markdown.segments

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Typeface
import android.text.Spanned
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.emoji2.bundled.BundledEmojiCompatConfig
import androidx.emoji2.text.EmojiCompat
import androidx.emoji2.text.EmojiSpan
import androidx.emoji2.text.MetadataRepo
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.After
import org.junit.Assert.assertEquals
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
import org.robolectric.shadows.ShadowLooper

// Table cells are plain text views, so the table gives them EmojiCompat's glyphs itself. When EmojiCompat
// loads after a table rendered, the table's cells get their text again, processed: also when its load had
// not started yet, and when the table was detached and attached again meanwhile.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@SuppressLint("RestrictedApi") // EmojiCompat.reset and an empty MetadataRepo are meant for tests.
class TableEmojiCompatTest {
  private var loaded: EmojiCompat.MetadataRepoLoaderCallback? = null

  @Before
  fun setUp() {
    DisplayMetricsHolder.initDisplayMetrics(RuntimeEnvironment.getApplication())
    // As EmojiCompat's initializer sets it up: configured, with the load started later.
    val config =
      object : EmojiCompat.Config(EmojiCompat.MetadataRepoLoader { loaded = it }) {}
        .setMetadataLoadStrategy(EmojiCompat.LOAD_STRATEGY_MANUAL)
    EmojiCompat.reset(config)
  }

  @After
  fun tearDown() {
    EmojiCompat.reset(null as EmojiCompat?)
    DisplayMetricsHolder.setScreenDisplayMetrics(null)
  }

  @Test
  fun cellsGetTheirTextAgainWhenALoadThatHadNotStartedSucceeds() {
    val (view, _) = attachedTable()
    val before = cellText(view)

    finishLoading()

    assertNotSame(before, cellText(view))
  }

  @Test
  fun aTableDetachedAndAttachedAgainStillWaitsForTheLoad() {
    val (view, parent) = attachedTable()
    parent.removeView(view)
    parent.addView(view)
    val before = cellText(view)

    finishLoading()

    assertNotSame(before, cellText(view))
  }

  @Test
  fun aTableDetachedWhileTheLoadSucceededGetsTheGlyphsWhenAttachedAgain() {
    val (view, parent) = attachedTable()
    parent.removeView(view)
    val before = cellText(view)

    finishLoading()
    assertSame("a detached table waits", before, cellText(view))

    parent.addView(view)
    assertNotSame(before, cellText(view))
  }

  @Test
  fun aTableRenderedBeforeTheEmojiLoadedLaysOutLikeOneRenderedAfter() {
    // The real emoji set, replacing every emoji it has, whatever the system font draws.
    EmojiCompat.reset(
      BundledEmojiCompatConfig(RuntimeEnvironment.getApplication())
        .setReplaceAll(true)
        .setMetadataLoadStrategy(EmojiCompat.LOAD_STRATEGY_MANUAL),
    )
    val emoji = "Party \uD83C\uDF89\uD83C\uDF89\uD83C\uDF89 time \uD83D\uDE80\uD83D\uDE80 and more \uD83E\uDD73\uD83E\uDD73\uD83E\uDD73"
    val (early, _) = attachedTable(emoji, width = 120)
    assertTrue("no emoji spans before the load", emojiSpans(cellText(early)) == 0)

    EmojiCompat.get().load()
    val deadline = System.currentTimeMillis() + 20_000
    while (EmojiCompat.get().loadState != EmojiCompat.LOAD_STATE_SUCCEEDED && System.currentTimeMillis() < deadline) {
      Thread.sleep(10)
      ShadowLooper.idleMainLooper()
    }
    ShadowLooper.idleMainLooper()
    assertEquals(EmojiCompat.LOAD_STATE_SUCCEEDED, EmojiCompat.get().loadState)
    val (late, _) = attachedTable(emoji, width = 120)

    // Both cells draw EmojiCompat's glyphs, and the tables are sized for them alike.
    assertEquals(8, emojiSpans(cellText(late)))
    assertEquals(8, emojiSpans(cellText(early)))
    assertEquals(geometry(late), geometry(early))
  }

  private fun finishLoading() {
    EmojiCompat.get().load()
    loaded!!.onLoaded(MetadataRepo.create(Typeface.DEFAULT))
    ShadowLooper.idleMainLooper()
  }

  private fun attachedTable(
    body: String = "Happy \uD83D\uDE00",
    width: Int = 360,
  ): Pair<TableContainerView, ViewGroup> {
    val activity =
      Robolectric
        .buildActivity(Activity::class.java)
        .setup()
        .visible()
        .get()
    val style = StyleConfig(MarkdownRenderTestSupport.exportStyleMap(), activity, false, 0f)
    val view = TableContainerView(activity, style)
    val parent = FrameLayout(activity)
    parent.addView(view, FrameLayout.LayoutParams(width, FrameLayout.LayoutParams.WRAP_CONTENT))
    activity.setContentView(parent)
    view.applyTableNode(table(body))
    return view to parent
  }

  private fun table(body: String): MarkdownASTNode {
    fun row(
      content: String,
      type: NodeType,
    ) = MarkdownASTNode(NodeType.TableRow, children = listOf(MarkdownASTNode(type, children = listOf(text(content)))))
    return MarkdownASTNode(
      NodeType.Table,
      children =
        listOf(
          MarkdownASTNode(NodeType.TableHead, children = listOf(row("Mood", NodeType.TableHeaderCell))),
          MarkdownASTNode(NodeType.TableBody, children = listOf(row(body, NodeType.TableCell))),
        ),
    )
  }

  private fun emojiSpans(text: CharSequence): Int {
    val spanned = text as? Spanned ?: return 0
    return spanned.getSpans(0, spanned.length, EmojiSpan::class.java).size
  }

  // Where each cell sits and how big it is, and the grid's size.
  private fun geometry(view: TableContainerView): List<List<Int>> {
    val grid = (view.getChildAt(0) as ViewGroup).getChildAt(0) as ViewGroup
    val cells =
      (0 until grid.childCount).map { grid.getChildAt(it) }.map {
        val params = it.layoutParams as ViewGroup.MarginLayoutParams
        listOf(params.leftMargin, params.topMargin, params.width, params.height)
      }
    return cells + listOf(listOf(grid.layoutParams.width, grid.layoutParams.height))
  }

  // The body cell's text, as its text view holds it.
  private fun cellText(view: TableContainerView): CharSequence {
    val grid = (view.getChildAt(0) as ViewGroup).getChildAt(0) as ViewGroup
    val cells = (0 until grid.childCount).mapNotNull { (grid.getChildAt(it) as? ViewGroup)?.getChildAt(0) as? TextView }
    return cells.last().text
  }
}
