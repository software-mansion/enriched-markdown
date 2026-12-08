package com.swmansion.enriched.markdown.views

import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import androidx.core.graphics.PathParser

/**
 * Material "wrap_text" glyph as strokes on a 24-unit grid, drawn with the same
 * paint as [CopyGlyph] so the two header buttons match in weight.
 */
internal class WrapGlyph {
  private val scaled = Path()
  private val scale = Matrix()

  fun draw(
    canvas: Canvas,
    width: Float,
    stroke: Paint,
  ) {
    scale.setScale(width / VIEWBOX, width / VIEWBOX)
    PATH.transform(scale, scaled)
    canvas.drawPath(scaled, stroke)
  }

  companion object {
    const val VIEWBOX = 24f

    private const val PATH_DATA =
      "M4 6H20M4 18H10M4 12H17A2 2 0 0 1 17 16H13M15 14L13 16L15 18"

    private val PATH: Path by lazy { PathParser.createPathFromPathData(PATH_DATA) }
  }
}
