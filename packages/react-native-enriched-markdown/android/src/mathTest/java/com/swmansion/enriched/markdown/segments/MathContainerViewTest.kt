package com.swmansion.enriched.markdown.segments

import android.content.Context
import androidx.core.view.ViewCompat
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
class MathContainerViewTest {
  private val context: Context = RuntimeEnvironment.getApplication()

  private val style =
    styleConfig(
      elements =
        mapOf(
          "math" to
            mapOf(
              "fontSize" to 20.0,
              "color" to 0xFF225588.toInt(),
              "backgroundColor" to 0,
              "padding" to 8.0,
              "marginTop" to 0.0,
              "marginBottom" to 0.0,
            ),
        ),
    )

  /** View.setScreenReaderFocusable exists only from API 28; calling it directly left every block formula blank below that. */
  @Test
  @Config(sdk = [24, 27])
  fun blockFormulaRendersBelowApi28() {
    assertTrue(MathContainerView(context, style).isFocusable)
  }

  @Test
  @Config(sdk = [28])
  fun blockFormulaIsScreenReaderFocusable() {
    assertTrue(ViewCompat.isScreenReaderFocusable(MathContainerView(context, style)))
  }
}
