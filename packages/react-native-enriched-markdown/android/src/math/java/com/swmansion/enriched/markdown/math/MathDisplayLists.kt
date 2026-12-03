package com.swmansion.enriched.markdown.math

import android.util.LruCache
import androidx.annotation.VisibleForTesting
import io.ratex.DisplayItem
import io.ratex.DisplayList
import io.ratex.RaTeXEngine

/**
 * Parsed formulas, shared by the measure on the JS thread and the views that draw them on the main
 * thread, so a formula is parsed once while it stays cached, rather than once per thread and once more
 * on every render.
 *
 * Parsing is most of the cost of a formula: RaTeX lays it out natively and returns it as JSON,
 * which is decoded into a [DisplayList]. A display list is immutable, so threads can share it.
 * It does not depend on the font size, which only scales it when drawn, but its colors are baked
 * in, so the color is part of the key.
 */
internal object MathDisplayLists {
  private data class Key(
    val latex: String,
    val displayMode: Boolean,
    val color: Int,
  )

  // Sized in display items, path commands and the length of the LaTeX (see costOf). An item with what it
  // holds (its color and font name) takes about 110 bytes, and a path command about 29, so four commands
  // count as one unit; at up to about 200 bytes a unit, a full cache stays under a megabyte. A formula on
  // the phone took 11 to 25 items (glyphs are drawn from the fonts, not kept as outlines), so this holds
  // about 200 distinct formulas: those of a few long answers. Stretchy symbols, such as
  // `\overrightarrow` (about 330 commands) or `\underbrace` (about 440), come as paths.
  private const val CAPACITY = 4_096

  private const val COMMANDS_PER_UNIT = 4

  // A formula bigger than this is not kept: it would push most of the others out.
  private const val MAX_ENTRY_COST = CAPACITY / 4

  private val cache =
    object : LruCache<Key, DisplayList>(CAPACITY) {
      override fun sizeOf(
        key: Key,
        value: DisplayList,
      ): Int = costOf(key.latex, value)
    }

  /**
   * Parses with RaTeX. Only tests swap it out, since the native engine does not load on the JVM; a swap
   * does not clear what was parsed before.
   */
  @VisibleForTesting
  @Volatile
  internal var parser: (latex: String, displayMode: Boolean, color: Int) -> DisplayList =
    { latex, displayMode, color -> RaTeXEngine.parseBlocking(latex, displayMode, color) }

  /**
   * The display list of [latex], parsed on first use. Throws as RaTeX does for invalid LaTeX, which is
   * not kept: an invalid formula is parsed again each time, as before.
   */
  fun get(
    latex: String,
    displayMode: Boolean,
    color: Int,
  ): DisplayList {
    val key = Key(latex, displayMode, color)
    cache.get(key)?.let { return it }
    // Two threads may parse the same formula at once; both get an equal list, and one is kept.
    val parsed = parser(latex, displayMode, color)
    if (costOf(latex, parsed) <= MAX_ENTRY_COST) cache.put(key, parsed)
    return parsed
  }

  @VisibleForTesting
  internal fun clearForTesting() {
    cache.evictAll()
  }

  // One for the list and for each item, one for every four path commands the items hold, and one for each
  // 64 characters of the LaTeX the key holds.
  private fun costOf(
    latex: String,
    displayList: DisplayList,
  ): Int {
    val commands =
      displayList.items.sumOf { item ->
        when (item) {
          is DisplayItem.GlyphPath -> item.commands.size
          is DisplayItem.Path -> item.commands.size
          else -> 0
        }
      }
    return 1 + latex.length / 64 + displayList.items.size + commands / COMMANDS_PER_UNIT
  }
}
