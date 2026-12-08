@file:OptIn(InternalPluginApi::class)

package com.swmansion.enriched.markdown.segments

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.swmansion.enriched.markdown.AdmonitionTitles
import com.swmansion.enriched.markdown.plugin.InternalPluginApi
import com.swmansion.enriched.markdown.plugin.PluginSnapshot
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.defaultStyle
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.table
import com.swmansion.enriched.markdown.test.TestAstFactory.tableBody
import com.swmansion.enriched.markdown.test.TestAstFactory.tableCell
import com.swmansion.enriched.markdown.test.TestAstFactory.tableRow
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

@RunWith(AndroidJUnit4::class)
@Config(sdk = [28])
class RenderedTableCacheTest {
  private val context: Context = ApplicationProvider.getApplicationContext()

  // One instance: the cache compares styles by identity, and every defaultStyle read builds a new one.
  private val style = defaultStyle
  private val node = table(body = tableBody(tableRow(tableCell("default", text("A")))))
  private var renders = 0

  private fun render(): RenderedTable {
    renders++
    return RenderedTable.render(node, style, context, emptyMap(), PluginSnapshot.EMPTY, null)
  }

  private fun inputs(
    generation: Int = 0,
    headers: Map<String, String> = emptyMap(),
  ) = RenderedTableCache.Inputs(style, PluginSnapshot.EMPTY, headers, generation, context)

  /** Streaming re-renders the document per token; a table it already rendered is handed back as is. */
  @Test
  fun anUnchangedTableIsRenderedOnce() {
    val cache = RenderedTableCache()

    val first = cache.getOrRender(SIGNATURE, inputs()) { render() }
    val second = cache.getOrRender(SIGNATURE, inputs()) { render() }

    assertSame(first, second)
    assertEquals(1, renders)
  }

  /** A new document has its plugin events reported again, which only a fresh render emits. */
  @Test
  fun aNewDocumentRendersTheTableAgain() {
    val cache = RenderedTableCache()

    val first = cache.getOrRender(SIGNATURE, inputs(generation = 0)) { render() }
    val second = cache.getOrRender(SIGNATURE, inputs(generation = 1)) { render() }

    assertNotSame(first, second)
    assertEquals(2, renders)
  }

  @Test
  fun newImageHeadersRenderTheTableAgain() {
    val cache = RenderedTableCache()

    cache.getOrRender(SIGNATURE, inputs()) { render() }
    cache.getOrRender(SIGNATURE, inputs(headers = mapOf("Authorization" to "x"))) { render() }

    assertEquals(2, renders)
  }

  /** A configuration change clears the cache mid-render; that render's table may hold the old configuration. */
  @Test
  fun aRenderThatOutlivesAClearIsNotCached() {
    val cache = RenderedTableCache()

    cache.getOrRender(SIGNATURE, inputs()) {
      cache.clear()
      render()
    }
    cache.getOrRender(SIGNATURE, inputs()) { render() }

    assertEquals(2, renders)
  }

  @Test
  fun aClearedCacheRendersTheTableAgain() {
    val cache = RenderedTableCache()

    cache.getOrRender(SIGNATURE, inputs()) { render() }
    cache.clear()
    cache.getOrRender(SIGNATURE, inputs()) { render() }

    assertEquals(2, renders)
  }

  /** Twins each get their own table, so one view moving on can't take the other's links or spans with it. */
  @Test
  fun twoEqualTablesInOneDocumentAreRenderedSeparately() {
    val cache = RenderedTableCache()

    fun renderTwins() =
      MarkdownSegmentRenderer
        .render(
          listOf(MarkdownSegment.Table(node), MarkdownSegment.Table(node)),
          style,
          context,
          emptyMap(),
          onLinkPress = null,
          onLinkLongPress = null,
          onPluginEvent = null,
          plugins = PluginSnapshot.EMPTY,
          admonitionTitles = AdmonitionTitles.Default,
          tableCache = cache,
          pluginEventGeneration = 0,
        ).map { (it as RenderedSegment.Table).table }

    val (first, twin) = renderTwins()
    val (firstAgain, _) = renderTwins()

    assertNotSame(first, twin)
    assertSame(first, firstAgain)
  }

  /** The cache keeps the most recently used tables; the oldest is rendered again once enough newer ones pass. */
  @Test
  fun theLeastRecentlyUsedTableIsEvicted() {
    val cache = RenderedTableCache()
    (0L..CACHE_CAPACITY).forEach { signature -> cache.getOrRender(signature, inputs()) { render() } }
    val rendersBefore = renders

    cache.getOrRender(CACHE_CAPACITY, inputs()) { render() }
    assertEquals(rendersBefore, renders)
    cache.getOrRender(0L, inputs()) { render() }
    assertEquals(rendersBefore + 1, renders)
  }

  /** A table's image has no size until it loads, so a table holding one is measured afresh every time. */
  @Test
  fun aTableWithAnImageIsNotCached() {
    val cache = RenderedTableCache()
    val imageTable = table(body = tableBody(tableRow(tableCell("default", image("file:///missing.png", "pic")))))
    val renderImageTable = { RenderedTable.render(imageTable, style, context, emptyMap(), PluginSnapshot.EMPTY, null) }

    val first = cache.getOrRender(SIGNATURE, inputs(), renderImageTable)
    val second = cache.getOrRender(SIGNATURE, inputs(), renderImageTable)

    assertNotSame(first, second)
  }

  private companion object {
    const val SIGNATURE = 42L

    /** RenderedTableCache.MAX_ENTRIES. */
    const val CACHE_CAPACITY = 32L
  }
}
