package com.swmansion.enriched.markdown.utils.text.extensions

import android.content.Context
import android.text.TextPaint
import com.swmansion.enriched.markdown.renderer.BlockStyle
import com.swmansion.enriched.markdown.utils.text.TypefaceUtils

fun TextPaint.applyColorPreserving(
  color: Int,
  vararg preserveColors: Int,
) {
  if (this.color !in preserveColors) {
    this.color = color
  }
}

fun TextPaint.applyBlockStyleFont(
  blockStyle: BlockStyle,
  context: Context,
) {
  // TypefaceUtils caches in a ConcurrentHashMap; render workers lay out table cells off the main thread.
  typeface =
    TypefaceUtils.applyStyles(
      context = context,
      fontFamily = blockStyle.fontFamily.takeIf { it.isNotEmpty() },
      fontWeight = blockStyle.fontWeight,
    )
}
