package com.swmansion.enriched.markdown.spoiler

import android.graphics.Canvas
import android.graphics.RenderNode
import android.os.Build
import androidx.annotation.RequiresApi

/**
 * The animated slices of a text view, recorded into their own [RenderNode] that the text view's
 * display list draws. A frame that only moves them records this node again, not the text view: its
 * text, and the placement of its slices, stay as the last full draw left them.
 */
@RequiresApi(Build.VERSION_CODES.Q)
internal class SpoilerAnimatedLayer {
  // Not clipped to the text view's bounds: the slices are drawn wherever the text view's canvas
  // puts them, as when they were drawn in place.
  private val node = RenderNode("EnrichedMarkdownSpoilers").apply { setClipToBounds(false) }

  /**
   * Records [draw] for the slices (it draws in the text view's space). The node covers the whole
   * text view ([width] by [height]), so a frame redraws the same part of the window as
   * invalidating the text view did.
   */
  fun record(
    width: Int,
    height: Int,
    draw: (Canvas) -> Unit,
  ) {
    if (width <= 0 || height <= 0) {
      node.discardDisplayList()
      return
    }
    node.setPosition(0, 0, width, height)
    val canvas = node.beginRecording()
    try {
      draw(canvas)
    } finally {
      node.endRecording()
    }
  }

  /** Draws the node into the text view's display list; [canvas] must be hardware accelerated. */
  fun drawInto(canvas: Canvas) {
    if (node.hasDisplayList()) canvas.drawRenderNode(node)
  }

  fun discard() {
    node.discardDisplayList()
  }
}
