package com.swmansion.enriched.markdown.views

import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import androidx.core.graphics.PathParser

internal class CopyGlyph {
  private val scaled = Path()
  private val scale = Matrix()

  fun draw(
    canvas: Canvas,
    width: Float,
    stroke: Paint,
  ) {
    scale.setScale(width / VIEWBOX, width / VIEWBOX)
    PATH.transform(scale, scaled)

    val cap = stroke.strokeCap
    stroke.strokeCap = Paint.Cap.BUTT
    canvas.drawPath(scaled, stroke)
    stroke.strokeCap = cap
  }

  companion object {
    const val VIEWBOX = 24f

    private const val PATH_DATA =
      "M9 5.2V3Q9 1 11 1H16L20 5V15Q20 17 18 17H15.8M16 1V5H20M3 9Q3 7 5 7H10L14 11V21Q14 23 12 23H5Q3 23 3 21ZM10 7V11H14"

    private val PATH: Path by lazy { PathParser.createPathFromPathData(PATH_DATA) }
  }
}
