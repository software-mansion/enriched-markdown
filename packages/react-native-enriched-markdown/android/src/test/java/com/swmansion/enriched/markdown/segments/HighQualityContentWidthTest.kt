package com.swmansion.enriched.markdown.segments

import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils.TruncateAt
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.facebook.react.uimanager.PixelUtil
import com.facebook.yoga.YogaMeasureOutput
import com.swmansion.enriched.markdown.MeasureInput
import com.swmansion.enriched.markdown.MeasurementStore
import com.swmansion.enriched.markdown.measureInputOf
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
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
  private val commonMarkViewId = 13661
  private val modeViewId = 13662
  private val clampViewId = 13663
  private val splitCacheViewId = 13664
  private val storeViewId = 13665
  private val streamViewId = 13666

  @Before
  fun setUp() = DisplayMetricsHolder.initDisplayMetricsIfNotInitialized(context)

  @After
  fun release() {
    MeasurementStore.release(commonMarkViewId)
    MeasurementStore.release(modeViewId)
    MeasurementStore.release(clampViewId)
    MeasurementStore.release(splitCacheViewId)
    MeasurementStore.release(storeViewId)
    MeasurementStore.release(streamViewId)
  }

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

  // The CommonMark view keeps the rendered text and measures it again (measureKeptText),
  // instead of walking segments. Same sentence, same gap.
  @Test
  fun aContentSizedCommonMarkParagraphFitsTheLinesDrawnAtItsReturnedWidth() {
    val sentence = "Take a look at https://example.com/docs/overview and tell me what you think."
    val fontSize = 28f
    val available = widthWhereHighQualityRebreaks(sentence, fontSize)
    val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = fontSize }
    MeasurementStore.updateBreakStrategy(commonMarkViewId, "highQuality")
    MeasurementStore.recordMeasured(commonMarkViewId, available.toFloat(), YogaMeasureOutput.make(available.toFloat(), 1f))
    MeasurementStore.store(commonMarkViewId, sentence, paint)

    val size = MeasurementStore.measureKeptTextAtWidth(commonMarkViewId, available.toFloat(), hugContent = true)
    assertNotNull(size)
    val contentWidthPx = ceil(PixelUtil.toPixelFromDIP(YogaMeasureOutput.getWidth(size!!))).toInt().coerceAtLeast(1)
    val heightPx = PixelUtil.toPixelFromDIP(YogaMeasureOutput.getHeight(size))
    val drawn =
      SegmentHeightMeasurer.createStaticLayout(
        sentence,
        fontSize,
        contentWidthPx,
        Layout.BREAK_STRATEGY_HIGH_QUALITY,
      )
    assertTrue(
      "height $heightPx at content ${contentWidthPx}px is shorter than ${drawn.height} (${drawn.lineCount} lines)",
      heightPx + 0.5f >= drawn.height,
    )
  }

  // AT_MOST then EXACTLY at the same width must not reuse each other's height.
  @Test
  fun anExactMeasureAfterAHugAtTheSameWidthKeepsEachHeight() {
    val sentence = "Take a look at https://example.com/docs/overview and tell me what you think."
    val fontSize = 28f
    val available = widthWhereHighQualityRebreaks(sentence, fontSize).toFloat()
    MeasurementStore.updateBreakStrategy(modeViewId, "highQuality")
    val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = fontSize }
    MeasurementStore.recordMeasured(modeViewId, available, YogaMeasureOutput.make(available, 1f))
    MeasurementStore.store(modeViewId, sentence, paint)
    val input = measureInputOf(JavaOnlyMap.of("markdown", sentence))
    val hugged = MeasurementStore.measureKeptTextAtWidth(modeViewId, available, hugContent = true)
    assertNotNull(hugged)
    MeasurementStore.data[modeViewId] = MeasurementStore.data.getValue(modeViewId).copy(markdownHash = propsHash(input))

    val exact = measureInFull(modeViewId, available, input, hugContent = false)
    assertTrue(
      "EXACTLY ${YogaMeasureOutput.getHeight(exact)} reused the hug height ${YogaMeasureOutput.getHeight(hugged!!)}",
      YogaMeasureOutput.getHeight(exact) < YogaMeasureOutput.getHeight(hugged) - 0.5f,
    )
    val huggedAgain = measureInFull(modeViewId, available, input, hugContent = true)
    assertTrue(
      "AT_MOST ${YogaMeasureOutput.getHeight(huggedAgain)} reused the exact height ${YogaMeasureOutput.getHeight(exact)}",
      YogaMeasureOutput.getHeight(huggedAgain) > YogaMeasureOutput.getHeight(exact) + 0.5f,
    )
  }

  // numberOfLines hides the extra break, so the hug height stays the clamped one.
  @Test
  fun aLineClampKeepsTheHugHeightInsideTheVisibleLines() {
    val sentence = "Take a look at https://example.com/docs/overview and tell me what you think."
    val fontSize = 28f
    val available = widthWhereHighQualityRebreaks(sentence, fontSize)
    MeasurementStore.updateBreakStrategy(clampViewId, "highQuality")
    MeasurementStore.updateNumberOfLines(clampViewId, 2)
    val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = fontSize }
    MeasurementStore.recordMeasured(clampViewId, available.toFloat(), YogaMeasureOutput.make(available.toFloat(), 1f))
    MeasurementStore.store(clampViewId, sentence, paint)

    val size = MeasurementStore.measureKeptTextAtWidth(clampViewId, available.toFloat(), hugContent = true)
    assertNotNull(size)
    val contentWidthPx = ceil(PixelUtil.toPixelFromDIP(YogaMeasureOutput.getWidth(size!!))).toInt().coerceAtLeast(1)
    val heightPx = PixelUtil.toPixelFromDIP(YogaMeasureOutput.getHeight(size))
    val open =
      SegmentHeightMeasurer.createStaticLayout(
        sentence,
        fontSize,
        contentWidthPx,
        Layout.BREAK_STRATEGY_HIGH_QUALITY,
      )
    val clamped =
      StaticLayout.Builder
        .obtain(sentence, 0, sentence.length, TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = fontSize }, contentWidthPx)
        .setIncludePad(false)
        .setLineSpacing(0f, 1f)
        .setMaxLines(2)
        .setEllipsize(TruncateAt.END)
        .setBreakStrategy(Layout.BREAK_STRATEGY_HIGH_QUALITY)
        .build()
    assertTrue("the clamp hid nothing (${open.lineCount} lines open)", open.height > clamped.height)
    assertTrue(
      "hug height $heightPx is outside the ${clamped.height}px clamp (open ${open.height})",
      heightPx + 0.5f >= clamped.height - 1f && heightPx <= clamped.height + 0.5f,
    )
  }

  // The streaming split cache keys data[id] by width and props hash. The mode has to be in there too.
  @Test
  fun aStreamingSplitCacheDoesNotServeAHugSizeForAnExactWidth() {
    val width = 622f
    val hash = 42
    val paint = MeasurementStore.PaintParams(Typeface.DEFAULT, 28f)
    val hugged = YogaMeasureOutput.make(514f, 99f)
    val exact = YogaMeasureOutput.make(622f, 66f)
    MeasurementStore.data[splitCacheViewId] = MeasurementStore.MeasurementParams(width, hugged, null, paint, hash, hugContent = true)
    assertEquals(hugged, streamingSplitCachedSize(splitCacheViewId, width, hash, hugContent = true))
    assertNull(streamingSplitCachedSize(splitCacheViewId, width, hash, hugContent = false))

    MeasurementStore.data[splitCacheViewId] = MeasurementStore.MeasurementParams(width, exact, null, paint, hash, hugContent = false)
    assertEquals(exact, streamingSplitCachedSize(splitCacheViewId, width, hash, hugContent = false))
    assertNull(streamingSplitCachedSize(splitCacheViewId, width, hash, hugContent = true))
  }

  // The view calls store() after laying the hugged text out. That pass has to measure in the
  // same mode, or it writes the short height back and asks for another layout (#1366).
  @Test
  fun aViewStoreOfTheHuggedTextKeepsThatSize() {
    val sentence = rebreakSentence
    val available = widthWhereHighQualityRebreaks(sentence, 28f)
    val hug = huggedCommonMark(storeViewId, sentence, available)
    val changed =
      MeasurementStore.store(
        storeViewId,
        sentence,
        paint28(),
        renderedMarkdown = sentence,
        viewWidthPx = widthPx(hug),
      )
    val kept = MeasurementStore.data.getValue(storeViewId).cachedSize
    assertFalse(
      "changed=$changed hug=${widthPx(hug)}x${heightPx(hug)} stored=${widthPx(kept)}x${heightPx(kept)}",
      changed,
    )
    assertEquals(heightPx(hug), heightPx(kept), 0.5f)

    // The size store() published is the hug one. An exact measure at that width must not take it.
    val width = available.toFloat()
    streamAt(storeViewId, sentence, width, streaming = true)
    MeasurementStore.recordMeasured(storeViewId, width, hug, hugContent = true)
    val again = streamAt(storeViewId, sentence, width, streaming = true)
    assertNotNull(again)
    assertEquals(heightPx(hug), heightPx(again!!), 0.5f)
    val exact = streamAt(storeViewId, sentence, width, streaming = true, hugContent = false)
    assertNull(
      "exact width reused the hug laid-out size ${exact?.let { "${widthPx(it)}x${heightPx(it)}" }}",
      exact,
    )
  }

  // The next chunk, and the end of the stream, take the size the view stored.
  @Test
  fun aStreamEndAfterTheViewStoredFitsTheDrawnLines() {
    val sentence = rebreakSentence
    val available = widthWhereHighQualityRebreaks(sentence, 28f)
    val hug = huggedCommonMark(streamViewId, sentence, available)
    val width = available.toFloat()
    streamAt(streamViewId, sentence, width, streaming = true)
    MeasurementStore.recordMeasured(streamViewId, width, hug, hugContent = true)
    MeasurementStore.store(streamViewId, sentence, paint28(), renderedMarkdown = sentence, viewWidthPx = widthPx(hug))
    val end = streamAt(streamViewId, sentence, width, streaming = false)
    assertNotNull("measured in full", end)
    val drawn =
      SegmentHeightMeasurer.createStaticLayout(
        sentence,
        28f,
        widthPx(end!!),
        Layout.BREAK_STRATEGY_HIGH_QUALITY,
      )
    assertTrue(
      "stream end ${widthPx(end)}x${heightPx(end)}, drawn ${drawn.height} (${drawn.lineCount} lines)",
      heightPx(end) + 0.5f >= drawn.height,
    )
  }

  private val rebreakSentence = "Take a look at https://example.com/docs/overview and tell me what you think."

  private fun paint28() = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 28f }

  private fun heightPx(size: Long) = PixelUtil.toPixelFromDIP(YogaMeasureOutput.getHeight(size))

  private fun widthPx(size: Long) = ceil(PixelUtil.toPixelFromDIP(YogaMeasureOutput.getWidth(size))).toInt()

  // recordMeasured is what the shadow node does with the hug result, before the view calls store().
  private fun huggedCommonMark(
    id: Int,
    sentence: String,
    available: Int,
  ): Long {
    MeasurementStore.updateBreakStrategy(id, "highQuality")
    MeasurementStore.recordMeasured(id, available.toFloat(), YogaMeasureOutput.make(available.toFloat(), 1f))
    MeasurementStore.store(id, sentence, paint28())
    val size = MeasurementStore.measureKeptTextAtWidth(id, available.toFloat(), hugContent = true)
    assertNotNull(size)
    MeasurementStore.recordMeasured(id, available.toFloat(), size!!, hugContent = true)
    return size
  }

  private fun streamAt(
    id: Int,
    markdown: String,
    width: Float,
    streaming: Boolean,
    hugContent: Boolean = true,
  ): Long? {
    val props =
      JavaOnlyMap.of("markdown", markdown, "markdownStyle", JavaOnlyMap(), "allowTrailingMargin", false, "streaming", streaming)
    return MeasurementStore.laidOutSizeForStreamUpdate(
      id,
      width,
      measureInputOf(props),
      false,
      true,
      1f,
      0f,
      1f,
      false,
      hugContent = hugContent,
    ) { false }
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

  private fun propsHash(input: MeasureInput): Int {
    val method =
      MeasurementStore::class.java.getDeclaredMethod(
        "computePropsHash",
        MeasureInput::class.java,
        Boolean::class.javaPrimitiveType,
        Float::class.javaPrimitiveType,
        Float::class.javaPrimitiveType,
      )
    method.isAccessible = true
    return method.invoke(MeasurementStore, input, true, 1f, 0f) as Int
  }

  private fun measureInFull(
    id: Int,
    width: Float,
    input: MeasureInput,
    hugContent: Boolean,
  ): Long {
    val method =
      MeasurementStore::class.java.getDeclaredMethod(
        "measureInFull",
        Context::class.java,
        Int::class.javaObjectType,
        Float::class.javaPrimitiveType,
        MeasureInput::class.java,
        Boolean::class.javaPrimitiveType,
        List::class.java,
        Boolean::class.javaPrimitiveType,
        Float::class.javaPrimitiveType,
        Float::class.javaPrimitiveType,
        Boolean::class.javaPrimitiveType,
      )
    method.isAccessible = true
    return method.invoke(MeasurementStore, context, id, width, input, false, emptyList<String>(), true, 1f, 0f, hugContent) as Long
  }

  private fun streamingSplitCachedSize(
    id: Int,
    width: Float,
    propsHash: Int,
    hugContent: Boolean,
  ): Long? {
    val method =
      MeasurementStore::class.java.getDeclaredMethod(
        "streamingSplitCachedSize",
        Int::class.javaPrimitiveType,
        Float::class.javaPrimitiveType,
        Int::class.javaPrimitiveType,
        Boolean::class.javaPrimitiveType,
      )
    method.isAccessible = true
    return method.invoke(MeasurementStore, id, width, propsHash, hugContent) as Long?
  }
}
