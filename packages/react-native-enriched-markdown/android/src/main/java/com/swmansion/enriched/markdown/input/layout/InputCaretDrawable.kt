package com.swmansion.enriched.markdown.input.layout

import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.graphics.drawable.DrawableWrapper

internal class InputCaretDrawable(
  caret: Drawable,
  private val topInset: () -> Int,
) : DrawableWrapper(caret) {
  override fun draw(canvas: Canvas) {
    val caret = drawable ?: return
    val top = (bounds.top + topInset()).coerceAtMost(bounds.bottom)
    if (caret.bounds.top != top) caret.setBounds(bounds.left, top, bounds.right, bounds.bottom)
    caret.draw(canvas)
  }
}
