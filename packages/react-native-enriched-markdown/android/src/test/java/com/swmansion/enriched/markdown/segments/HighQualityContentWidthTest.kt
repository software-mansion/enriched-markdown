package com.swmansion.enriched.markdown.segments

import android.content.Context
import android.text.Layout
import android.text.SpannableStringBuilder
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.ceil

// #1366: a content-sized bubble lays the paragraph out at the widest line, which is
// narrower than the width the height was measured at. highQuality can re-break there
// into more lines than that height fits.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class HighQualityContentWidthTest {
  private val context: Context get() = RuntimeEnvironment.getApplication()

  @Before
  fun setUp() = DisplayMetricsHolder.initDisplayMetricsIfNotInitialized(context)

  @Test
  fun aContentSizedHighQualityParagraphFitsTheLinesDrawnAtItsReturnedWidth() {
    val sentence = "Take a look at https://example.com/docs/overview and tell me what you think."
    val fontSize = 28f
    val available = widthWhereHighQualityRebreaks(sentence, fontSize)
    val segment =
      RenderedSegment.Text(
        styledText = SpannableStringBuilder(sentence),
        imageSpans = emptyList(),
        needsJustify = false,
        lastElementMarginBottom = 0f,
        signature = 1L,
      )
    val measured =
      SegmentHeightMeasurer.measureRootStack(
        segments = listOf(segment),
        style = MarkdownRenderTestSupport.styleConfig(),
        context = context,
        contentWidthPx = available.toFloat(),
        fontSizePx = fontSize,
        breakStrategy = Layout.BREAK_STRATEGY_HIGH_QUALITY,
        allowTrailingMargin = false,
        mathHeightForIndex = { 0f },
        hugContent = true,
      )
    val drawnWidth = ceil(measured.maxContentWidthPx).toInt().coerceAtLeast(1)
    val drawn =
      SegmentHeightMeasurer.createStaticLayout(
        sentence,
        fontSize,
        drawnWidth,
        Layout.BREAK_STRATEGY_HIGH_QUALITY,
      )
    assertTrue(
      "height ${measured.heightPx} measured at ${available}px (content ${measured.maxContentWidthPx}) is shorter than $drawnWidth x ${drawn.height} (${drawn.lineCount} lines)",
      measured.heightPx + 0.5f >= drawn.height,
    )
  }

  // The reported case is 622px at 16sp on a 280dpi screen (28px). Another font may
  // re-break at a different width; any such width shows the same gap.
  private fun widthWhereHighQualityRebreaks(
    sentence: String,
    fontSize: Float,
  ): Int {
    val candidates = listOf(622) + (280..900 step 4)
    for (width in candidates) {
      val wide =
        SegmentHeightMeasurer.createStaticLayout(
          sentence,
          fontSize,
          width,
          Layout.BREAK_STRATEGY_HIGH_QUALITY,
        )
      if (wide.lineCount < 2) continue
      val narrow =
        (0 until wide.lineCount).maxOf { ceil(wide.getLineWidth(it)) }.toInt().coerceAtLeast(1)
      if (narrow >= width) continue
      val again =
        SegmentHeightMeasurer.createStaticLayout(
          sentence,
          fontSize,
          narrow,
          Layout.BREAK_STRATEGY_HIGH_QUALITY,
        )
      if (again.height > wide.height) return width
    }
    fail("highQuality did not re-break the reported sentence on this font")
    return 622
  }
}
