package com.swmansion.enriched.markdown.math

import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.util.LruCache
import androidx.annotation.VisibleForTesting

/**
 * Inline formulas drawn into bitmaps, shared by the spans that show the same formula in the same color
 * and size, so a formula is drawn once while it stays cached rather than once per span: a text gets new
 * spans on every mount and on every render, as a streamed answer does on each chunk.
 *
 * Drawing a formula into its bitmap is done in software, glyph by glyph, and was most of the time a text
 * with math took on the main thread. A bitmap is never changed once drawn, so spans can share it, and one
 * dropped from the cache stays alive while a span still shows it. Main thread only, as drawing is.
 */
internal object MathBitmaps {
  private data class Key(
    val latex: String,
    val fontSize: Float,
    val color: Int,
  )

  // In bytes of pixels. An inline formula on the phone took about 50 KB (about 250 by 50 pixels), so this
  // holds about 160 distinct formulas: those of a few long answers, as MathDisplayLists does. It outlives
  // the views, so it is emptied when the system asks the app to free memory.
  private const val CAPACITY_BYTES = 8 * 1024 * 1024

  // A formula bigger than this is not kept: it would push most of the others out.
  private const val MAX_ENTRY_BYTES = CAPACITY_BYTES / 4

  private val cache =
    object : LruCache<Key, Bitmap>(CAPACITY_BYTES) {
      override fun sizeOf(
        key: Key,
        value: Bitmap,
      ): Int = value.allocationByteCount
    }

  // Main thread only, as get is.
  private var listening = false

  private val trimmer =
    object : ComponentCallbacks2 {
      override fun onTrimMemory(level: Int) {
        // Running low, or in the background: what is not on screen can be drawn again.
        if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW) cache.evictAll()
      }

      override fun onConfigurationChanged(newConfig: Configuration) = Unit

      @Deprecated("Deprecated in Java")
      override fun onLowMemory() = cache.evictAll()
    }

  /** The bitmap of [latex] at [fontSize] in [color], drawn by [draw] on first use. */
  fun get(
    context: Context,
    latex: String,
    fontSize: Float,
    color: Int,
    draw: () -> Bitmap,
  ): Bitmap {
    if (!listening) {
      listening = true
      context.applicationContext.registerComponentCallbacks(trimmer)
    }
    val key = Key(latex, fontSize, color)
    cache.get(key)?.let { return it }
    val drawn = draw()
    if (drawn.allocationByteCount <= MAX_ENTRY_BYTES) cache.put(key, drawn)
    return drawn
  }

  @VisibleForTesting
  internal fun clearForTesting() {
    cache.evictAll()
  }

  @VisibleForTesting
  internal fun trimForTesting(level: Int) = trimmer.onTrimMemory(level)
}
