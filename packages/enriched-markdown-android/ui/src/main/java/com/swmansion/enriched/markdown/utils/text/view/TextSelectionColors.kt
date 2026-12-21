package com.swmansion.enriched.markdown.utils.text.view

import android.content.Context
import android.graphics.BlendMode
import android.graphics.BlendModeColorFilter
import android.graphics.drawable.Drawable
import android.os.Build
import android.util.Log
import android.widget.TextView
import androidx.annotation.ColorInt

private const val TAG = "TextSelectionColors"

private typealias HandleGetter = (TextView) -> Drawable?
private typealias HandleSetter = (TextView, Drawable) -> Unit

private fun Context.themeHighlightColor(): Int {
  val attrs = theme.obtainStyledAttributes(intArrayOf(android.R.attr.textColorHighlight))
  return try {
    attrs.getColor(0, 0)
  } finally {
    attrs.recycle()
  }
}

/** Colors the selection highlight with [color]. A null [color] brings back the theme's highlight color. */
fun TextView.applySelectionColor(
  @ColorInt color: Int?,
) {
  highlightColor = color ?: context.themeHighlightColor()
}

/**
 * Colors the left, right and insertion handles with [color] on API 29+. A null [color]
 * clears it, bringing back the theme's handle color, which is the drawables' own tint.
 */
fun TextView.applySelectionHandleColor(
  @ColorInt color: Int?,
) {
  if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return

  val handles: List<Pair<HandleGetter, HandleSetter>> =
    listOf(
      TextView::getTextSelectHandleLeft to { tv, d -> tv.setTextSelectHandleLeft(d) },
      TextView::getTextSelectHandle to { tv, d -> tv.setTextSelectHandle(d) },
      TextView::getTextSelectHandleRight to { tv, d -> tv.setTextSelectHandleRight(d) },
    )

  handles.forEach { (getter, setter) ->
    try {
      val handle = getter(this)?.mutate() ?: return@forEach
      if (color != null) {
        handle.colorFilter = BlendModeColorFilter(color, BlendMode.SRC_IN)
      } else {
        handle.clearColorFilter()
      }
      setter(this, handle)
    } catch (e: LinkageError) {
      Log.w(TAG, "Selection handle color skipped: ${e.message}")
    }
  }
}
