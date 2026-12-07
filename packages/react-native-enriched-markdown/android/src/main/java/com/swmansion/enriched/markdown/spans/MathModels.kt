package com.swmansion.enriched.markdown.spans

import com.swmansion.enriched.markdown.styles.MathStyle

enum class MathRenderMode {
  Text,
  Display,
}

data class MathMeasureRequest(
  val fontSize: Float,
  val latex: String,
  // The color the formula is drawn in. It does not change the size, but the measure parses with it so
  // that the view drawing the formula reuses the parse.
  val color: Int,
  val mode: MathRenderMode = MathRenderMode.Text,
)

/** The measure request for a block formula, in the mode and color MathContainerView draws it in, so both share one parse. */
internal fun blockMathMeasureRequest(
  latex: String,
  style: MathStyle,
) = MathMeasureRequest(fontSize = style.fontSize, latex = latex, mode = MathRenderMode.Display, color = style.color)

data class MathMetrics(
  val width: Int,
  val ascent: Float,
  val descent: Float,
)
