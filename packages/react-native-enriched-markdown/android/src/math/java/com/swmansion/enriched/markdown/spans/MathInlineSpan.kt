package com.swmansion.enriched.markdown.spans

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RenderNode
import android.os.Build
import android.text.Spanned
import android.text.style.ReplacementSpan
import androidx.annotation.RequiresApi
import com.swmansion.enriched.markdown.accessibility.AccessibilityLabels
import com.swmansion.enriched.markdown.accessibility.SpokenSpan
import com.swmansion.enriched.markdown.math.LatexErrorReporter
import com.swmansion.enriched.markdown.math.MathDisplayLists
import com.swmansion.enriched.markdown.math.mathLabel
import com.swmansion.enriched.markdown.spoiler.colorWithAlpha
import com.swmansion.enriched.markdown.spoiler.spoilerTextAlpha
import io.ratex.RaTeXFontLoader
import io.ratex.RaTeXRenderer
import kotlin.math.ceil
import kotlin.math.roundToInt

class MathInlineSpan(
  private val context: Context,
  internal val latex: String,
  internal val fontSize: Float,
  internal val textColor: Int,
  private val onLatexError: LatexErrorReporter? = null,
) : ReplacementSpan(),
  SpokenSpan {
  // Measuring needs only the formula's metrics. Its glyphs used to be drawn into a bitmap then, in
  // software and again for every new span: most of the time a text with math took to measure on the main
  // thread. They are now drawn when the line is (see [draw]).
  private var renderer: RaTeXRenderer? = null

  // The formula's box: its width cut to a whole pixel and its height rounded up. The glyphs are clipped
  // to it, and the line is measured with it.
  private var cachedWidth = 0
  private var cachedHeight = 0
  private var mathAscent = 0f
  private var renderFailed = false

  // On a hardware canvas from Android 10: the formula recorded once (see [FormulaLayer]).
  private var layer: FormulaLayer? = null

  private var fallbackText: String? = null

  override fun accessibilityLabel(labels: AccessibilityLabels): String = labels.mathLabel(latex)

  private fun prepareResources() {
    if (renderer != null || renderFailed) return

    try {
      val displayList = MathDisplayLists.get(latex, displayMode = false, color = textColor)
      val prepared = RaTeXRenderer(displayList, fontSize) { RaTeXFontLoader.getTypeface(it) }

      cachedWidth = prepared.widthPx.toInt().coerceAtLeast(1)
      cachedHeight = ceil(prepared.totalHeightPx).toInt().coerceAtLeast(1)
      mathAscent = prepared.heightPx
      renderer = prepared
    } catch (e: Exception) {
      renderFailed = true
      fallbackText = "\$" + latex + "\$"
      onLatexError?.report(latex, e.message, false)
    }
  }

  override fun getSize(
    paint: Paint,
    text: CharSequence?,
    start: Int,
    end: Int,
    fm: Paint.FontMetricsInt?,
  ): Int {
    prepareResources()

    val fallback = fallbackText
    if (fallback != null) {
      cachedWidth = ceil(paint.measureText(fallback)).toInt().coerceAtLeast(1)
      fm?.apply {
        val paintFm = paint.fontMetricsInt
        ascent = paintFm.ascent
        top = paintFm.top
        descent = paintFm.descent
        bottom = paintFm.bottom
      }
      return cachedWidth
    }

    fm?.apply {
      val ascentPx = ceil(mathAscent).toInt()
      ascent = -ascentPx
      top = ascent
      descent = cachedHeight - ascentPx
      bottom = descent
    }

    return cachedWidth
  }

  override fun draw(
    canvas: Canvas,
    text: CharSequence?,
    start: Int,
    end: Int,
    x: Float,
    top: Int,
    y: Int,
    bottom: Int,
    paint: Paint,
  ) {
    // The platform gives a replacement span a paint without the spoiler's transparency applied,
    // so concealment is read from the text instead.
    val visibility = (text as? Spanned)?.spoilerTextAlpha(start, end) ?: 1f
    if (visibility <= 0f) return

    prepareResources()

    val prepared = renderer
    if (prepared != null) {
      // Drawn as a whole with the text paint's alpha and a spoiler's fade, over glyphs already in the
      // text colour, as the formula always was: in a light theme the text paint carries its theme's alpha.
      val alpha = (paint.alpha * visibility).roundToInt()
      val saved = canvas.save()
      canvas.translate(x, y - ceil(mathAscent))
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && canvas.isHardwareAccelerated) {
        val formulaLayer = layer ?: FormulaLayer(prepared, cachedWidth, cachedHeight).also { layer = it }
        formulaLayer.draw(canvas, alpha)
      } else {
        canvas.clipRect(0, 0, cachedWidth, cachedHeight)
        if (alpha < 255) canvas.saveLayerAlpha(0f, 0f, cachedWidth.toFloat(), cachedHeight.toFloat(), alpha)
        prepared.draw(canvas)
      }
      canvas.restoreToCount(saved)
      return
    }

    fallbackText?.let { fallback ->
      val originalColor = paint.color
      paint.color = colorWithAlpha(textColor, visibility)
      canvas.drawText(fallback, x, y.toFloat(), paint)
      paint.color = originalColor
    }
  }
}

// The text view records its drawing again on every invalidation, as on each frame of a streamed tail's
// fade: recorded once into its own node, the formula is replayed rather than built again glyph by glyph.
// As a compositing layer, the GPU draws it once and keeps it, and its alpha applies to it as a whole
// without an offscreen pass on every frame. The node clips to the formula's box. A class of its own, so
// that RenderNode is only referenced where it exists.
@RequiresApi(Build.VERSION_CODES.Q)
private class FormulaLayer(
  renderer: RaTeXRenderer,
  width: Int,
  height: Int,
) {
  private val node =
    RenderNode("MathInlineSpan").apply {
      setPosition(0, 0, width, height)
      val recording = beginRecording(width, height)
      try {
        renderer.draw(recording)
      } finally {
        endRecording()
      }
      setUseCompositingLayer(true, null)
    }

  fun draw(
    canvas: Canvas,
    alpha: Int,
  ) {
    node.setAlpha(alpha / 255f)
    canvas.drawRenderNode(node)
  }
}
