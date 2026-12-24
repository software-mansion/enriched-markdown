package com.swmansion.enriched.markdown.math

import android.content.ComponentCallbacks2
import android.content.Context
import android.graphics.Bitmap
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

// Formula bitmaps are kept up to 8 MB of pixels, without one over 2 MB, and dropped when the system asks
// the app to free memory.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
class MathBitmapsTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private val drawn = mutableListOf<String>()

  @Before
  @After
  fun clear() = MathBitmaps.clearForTesting()

  // A bitmap of [bytes] bytes of pixels, counted as drawn.
  private fun get(
    latex: String,
    bytes: Int,
  ) = MathBitmaps.get(context, latex, fontSize = 40f, color = 0) {
    drawn += latex
    Bitmap.createBitmap(bytes / 4, 1, Bitmap.Config.ARGB_8888)
  }

  @Test
  fun aFormulaOfAQuarterOfTheCacheIsKeptAndOneBiggerIsNot() {
    repeat(2) { get("kept", QUARTER) }
    repeat(2) { get("dropped", QUARTER + 4) }
    assertEquals(listOf("kept", "dropped", "dropped"), drawn)
  }

  @Test
  fun theCacheIsBoundedByTheSizeOfItsBitmaps() {
    // Five bitmaps of a quarter of the cache each: the first is pushed out.
    ('a'..'e').forEach { get("$it", QUARTER) }
    get("e", QUARTER)
    get("a", QUARTER)
    assertEquals(listOf("a", "b", "c", "d", "e", "a"), drawn)
  }

  @Test
  fun bitmapsAreDroppedWhenTheSystemRunsLowOnMemoryAndKeptOtherwise() {
    get("x", 400)
    MathBitmaps.trimForTesting(ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE)
    get("x", 400)
    MathBitmaps.trimForTesting(ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW)
    get("x", 400)
    assertEquals(listOf("x", "x"), drawn)
  }

  private companion object {
    const val QUARTER = 2 * 1024 * 1024
  }
}
