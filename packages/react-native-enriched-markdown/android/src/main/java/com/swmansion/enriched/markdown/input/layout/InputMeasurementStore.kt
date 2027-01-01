package com.swmansion.enriched.markdown.input.layout

import android.content.Context
import android.graphics.Paint
import android.os.Build
import android.text.Editable
import android.text.SpannableStringBuilder
import android.text.StaticLayout
import android.text.TextPaint
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.common.ReactConstants
import com.facebook.react.uimanager.PixelUtil
import com.facebook.react.views.text.ReactTypefaceUtils
import com.facebook.react.views.text.TextAttributes
import com.facebook.yoga.YogaMeasureMode
import com.facebook.yoga.YogaMeasureOutput
import com.swmansion.enriched.markdown.input.copy
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.formatting.InputParser
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.spans.applyBodyLineHeightSpan
import com.swmansion.enriched.markdown.input.spans.bodyLineMinimumFontMetrics
import com.swmansion.enriched.markdown.utils.input.MarkdownStyleParser
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs

object InputMeasurementStore {
  private data class MeasurementInput(
    val text: CharSequence?,
    val hint: String?,
    val textAttributes: TextAttributes,
    val paint: TextPaint,
    val minimumFontMetrics: Paint.FontMetrics?,
    val blockRanges: List<BlockRange>,
    val formatter: InputFormatter,
  )

  private data class MeasurementParams(
    val cachedWidth: Float,
    val cachedSize: Long,
    val input: MeasurementInput,
  )

  private val data = ConcurrentHashMap<Int, MeasurementParams>()

  /**
   * How Yoga last sized an input, in px. [laidOutHeight] is set when the committed
   * layout differs from what [measuredHeight] asked for: Yoga sized the view
   * without consulting measure (a fixed or stretched height), so [maxHeight] from
   * an older measure is stale.
   */
  private data class HeightBounds(
    val maxHeight: Float,
    val measuredHeight: Float,
    val laidOutHeight: Float? = null,
  )

  private val heightBounds = ConcurrentHashMap<Int, HeightBounds>()

  internal fun store(
    id: Int,
    text: Editable?,
    textAttributes: TextAttributes,
    hint: String?,
    paint: TextPaint,
    minimumFontMetrics: Paint.FontMetrics?,
    blockRanges: List<BlockRange>,
    formatter: InputFormatter,
  ): Boolean {
    val cachedWidth = data[id]?.cachedWidth ?: 0f
    val cachedSize = data[id]?.cachedSize ?: 0L

    // Most of the parameters passed in here are mutable. We create copies to
    // ensure we persist the current values forever.
    val input =
      MeasurementInput(
        text = text?.let { SpannableStringBuilder(it) },
        hint = hint,
        textAttributes = textAttributes.copy(),
        paint = TextPaint(paint),
        minimumFontMetrics = minimumFontMetrics?.copy(),
        blockRanges = blockRanges.map { it.copy() },
        formatter = formatter.copy(),
      )
    val size = measure(cachedWidth, input)

    data[id] = MeasurementParams(cachedWidth, size, input)
    return size != cachedSize
  }

  fun release(id: Int) {
    data.remove(id)
    heightBounds.remove(id)
  }

  /**
   * The largest content height, in px, the input can grow to: infinite when
   * nothing constrains its height (it grows with its text), or the max/fixed
   * height otherwise. Null before the first measure.
   */
  fun getMaxHeight(id: Int): Float? = heightBounds[id]?.let { it.laidOutHeight ?: it.maxHeight }

  /**
   * Records the content height, in px, Yoga committed for the input. When it
   * doesn't match the last measure, Yoga sized the view on its own and won't ask
   * again until the style or constraints change, so that height is the limit.
   */
  fun onLaidOut(
    id: Int,
    contentHeight: Float,
  ) {
    heightBounds.computeIfPresent(id) { _, bounds ->
      val sizedByMeasure = abs(contentHeight - bounds.measuredHeight) <= LAYOUT_ROUNDING_TOLERANCE_PX
      bounds.copy(laidOutHeight = if (sizedByMeasure) null else contentHeight)
    }
  }

  fun getMeasureById(
    context: Context,
    id: Int?,
    width: Float,
    height: Float,
    heightMode: YogaMeasureMode?,
    props: ReadableMap?,
  ): Long {
    val size = getMeasureByIdInternal(context, id, width, props)
    val finalSize =
      if (heightMode === YogaMeasureMode.AT_MOST) {
        val calculatedHeight = YogaMeasureOutput.getHeight(size)
        val atMostHeight = PixelUtil.toDIPFromPixel(height)
        YogaMeasureOutput.make(YogaMeasureOutput.getWidth(size), calculatedHeight.coerceAtMost(atMostHeight))
      } else {
        size
      }
    if (id != null) {
      recordMeasure(id, heightMode, height, PixelUtil.toPixelFromDIP(YogaMeasureOutput.getHeight(finalSize)))
    }
    return finalSize
  }

  private fun recordMeasure(
    id: Int,
    heightMode: YogaMeasureMode?,
    height: Float,
    measuredHeight: Float,
  ) {
    val maxHeight = if (heightMode == YogaMeasureMode.UNDEFINED) Float.POSITIVE_INFINITY else height
    heightBounds.compute(id) { _, previous ->
      // A new measured height means Yoga is sizing the view to its text again,
      // so an older laid-out height no longer applies.
      val laidOutHeight = previous?.laidOutHeight?.takeIf { previous.measuredHeight == measuredHeight }
      HeightBounds(maxHeight, measuredHeight, laidOutHeight)
    }
  }

  private fun getMeasureByIdInternal(
    context: Context,
    id: Int?,
    width: Float,
    props: ReadableMap?,
  ): Long {
    if (id == null) return initialMeasure(context, width, props)
    val value = data[id] ?: return initialMeasure(context, width, props)

    if (width == value.cachedWidth) {
      return value.cachedSize
    }

    val size = measure(width, value.input)
    data[id] = value.copy(cachedWidth = width, cachedSize = size)
    return size
  }

  private fun initialMeasure(
    context: Context,
    width: Float,
    props: ReadableMap?,
  ): Long {
    // Measure the rendered plain text, not the raw markdown. A mention link such as
    // [Label](placeholder://x) hides its URL in the source, so measuring the markdown counts those
    // invisible characters and over-estimates the height into extra lines, until the next text
    // change forces a re-measure. Parsing first matches what the editor actually renders.
    val parseResult = InputParser.parseToPlainTextAndRanges(props?.getString("defaultValue").orEmpty())

    val textAttributes = TextAttributes()
    textAttributes.fontSize = props?.positiveFloat("fontSize") ?: DEFAULT_FONT_SIZE_SP
    // lineHeight stays in SP; TextAttributes.effectiveLineHeight converts it
    // to pixels, as React Native does:
    // https://github.com/react/react-native/blob/v0.86.2/packages/react-native/ReactAndroid/src/main/java/com/facebook/react/views/text/TextAttributes.kt#L25
    props?.positiveFloat("lineHeight")?.let { textAttributes.lineHeight = it }

    val formatter = InputFormatter(context.resources.displayMetrics.density)
    formatter.bodyTextAttributes = textAttributes
    props?.getMap("markdownStyle")?.let { markdownStyleMap ->
      formatter.updateStyle(MarkdownStyleParser.parse(markdownStyleMap, context.assets))
    }

    val fontFamily = props?.getString("fontFamily")?.ifEmpty { null }
    val fontWeight = ReactTypefaceUtils.parseFontWeight(props?.getString("fontWeight"))
    val paint =
      TextPaint().apply {
        textSize = textAttributes.effectiveFontSize.toFloat()
        isAntiAlias = true
        typeface = ReactTypefaceUtils.applyStyles(null, ReactConstants.UNSET, fontWeight, fontFamily, context.assets)
      }

    val text = SpannableStringBuilder(parseResult.plainText)
    // Every style, because bold text is wider and can take more lines.
    formatter.applyFormatting(text, parseResult.formattingRanges)

    return measure(
      width,
      MeasurementInput(
        text = text,
        hint = props?.getString("placeholder"),
        textAttributes = textAttributes,
        paint = paint,
        minimumFontMetrics = bodyLineMinimumFontMetrics(paint, textAttributes),
        blockRanges = parseResult.blockRanges,
        formatter = formatter,
      ),
    )
  }

  /**
   * Lays out the same spans the editor draws with. The formatter must already
   * have the input's text attributes as its body text attributes.
   */
  private fun measure(
    maxWidth: Float,
    input: MeasurementInput,
  ): Long {
    val (text, hint, textAttributes, paint, minimumFontMetrics, blockRanges, formatter) = input

    // An empty editor is measured with its hint, like React Native TextInput:
    // https://github.com/react/react-native/blob/v0.86.2/packages/react-native/ReactAndroid/src/main/java/com/facebook/react/views/textinput/ReactEditText.kt#L1093-L1100
    // With no hint either, StaticLayout still gives the empty text one line
    // from the paint's font metrics, so the field never collapses to 0.
    val hasText = !text.isNullOrEmpty()
    val spannable = SpannableStringBuilder(if (hasText) text else hint ?: "")
    applyBodyLineHeightSpan(spannable, textAttributes)
    val widthPx = maxWidth.toInt().coerceAtLeast(0)
    if (hasText) {
      formatter.measuring(paint, widthPx).applyBlockFormatting(spannable, blockRanges)
    }

    val builder =
      StaticLayout.Builder
        .obtain(spannable, 0, spannable.length, paint, widthPx)
        .setIncludePad(true)
        // Line height comes from InputLineHeightSpan / InputHeadingSpan, not
        // extra line spacing.
        .setLineSpacing(0f, 1f)

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      builder.setBreakStrategy(android.graphics.text.LineBreaker.BREAK_STRATEGY_HIGH_QUALITY)
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      builder.setUseLineSpacingFromFallbacks(true)
    }

    // The editor's own minimum (Android 15+), not one recomputed from [paint]:
    // on an empty heading line the paint is heading-sized but the editor's
    // minimum is still body-sized (see updateMinimumFontMetrics), and the two
    // give different line heights.
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
      builder.setMinimumFontMetrics(minimumFontMetrics)
    }

    val staticLayout = builder.build()
    val heightInDip = PixelUtil.toDIPFromPixel(staticLayout.height.toFloat())
    val widthInDip = PixelUtil.toDIPFromPixel(maxWidth)
    return YogaMeasureOutput.make(widthInDip, heightInDip)
  }

  private fun Paint.FontMetrics.copy() =
    Paint.FontMetrics().also {
      it.top = top
      it.ascent = ascent
      it.descent = descent
      it.bottom = bottom
      it.leading = leading
    }

  private fun ReadableMap.positiveFloat(key: String): Float? = if (hasKey(key)) getDouble(key).toFloat().takeIf { it > 0f } else null

  private const val DEFAULT_FONT_SIZE_SP = 16f

  // Yoga snaps layout to whole pixels, so a view sized by measure can differ
  // from the measured height by up to a pixel.
  private const val LAYOUT_ROUNDING_TOLERANCE_PX = 1f
}
