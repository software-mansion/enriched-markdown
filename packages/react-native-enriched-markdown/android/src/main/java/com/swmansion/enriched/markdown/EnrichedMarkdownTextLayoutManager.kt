package com.swmansion.enriched.markdown

import android.text.Layout
import com.facebook.react.bridge.Arguments

class EnrichedMarkdownTextLayoutManager(
  private val view: EnrichedMarkdownText,
) {
  private var forceHeightRecalculationCounter = 0

  // The view's text changed before it had a frame (it gets its text when it joins the window): its
  // size is checked when it is laid out.
  private var checkWhenLaidOut = false

  /**
   * The view's text changed from [changedFrom] on: stores the size the new text lays out at, from
   * the layout the view built for it, the one it draws. Measuring would lay all the text out again.
   * A view without a frame yet is checked when it gets one.
   */
  fun textChanged(changedFrom: Int) {
    checkWhenLaidOut = false
    val stored = storeFromViewLayout(changedFrom)
    when {
      stored != null -> {
        updateHeight(stored)
      }

      // A streaming view measures in full until it has a layout, as before.
      view.isStreaming || !laysOutAsMeasured() -> {
        invalidateLayout(changedFrom)
      }

      // No frame yet: Fabric lays the view out next.
      view.width == 0 -> {
        checkWhenLaidOut = true
      }

      // New text on a view with a frame: TextView dropped its layout and asked for a layout pass,
      // which runs before the next draw (layOutAtFrame). Run it now and store the size from it.
      view.layout == null && view.isLayoutRequested -> {
        checkWhenLaidOut = true
        view.layOutAtFrame()
        // A guard: the layout pass checks the size (viewLaidOut), so this finds nothing to do.
        if (checkWhenLaidOut) viewLaidOut()
      }

      else -> {
        invalidateLayout(changedFrom)
      }
    }
  }

  /** Called after the view's layout pass. */
  fun viewLaidOut() {
    if (!checkWhenLaidOut) return
    checkWhenLaidOut = false
    storeFromViewLayout(0)?.let { updateHeight(it) } ?: invalidateLayout()
  }

  // Whether the view lays its text out as the measurement does: not with a line limit (left to
  // the measurement), not justified (justified lines measure their natural width in the
  // measurement's layout), and not hyphenated (TextView's default below Android 10; the
  // measurement never hyphenates). A streaming view keeps the rules it had.
  private fun laysOutAsMeasured(): Boolean {
    if (view.isJustified) return false
    if (view.isStreaming) return true
    return !MeasurementStore.hasLineLimit(view.id) &&
      view.maxLines == Int.MAX_VALUE &&
      view.hyphenationFrequency == Layout.HYPHENATION_FREQUENCY_NONE
  }

  // Null when the view's layout isn't the one the measurement would build: none yet, for other
  // text, at another width, or laid out differently (laysOutAsMeasured).
  private fun storeFromViewLayout(changedFrom: Int): Boolean? {
    if (!laysOutAsMeasured()) return null
    val layout = view.layout?.takeIf { it.text === view.text } ?: return null
    return MeasurementStore.storeLaidOut(
      view.id,
      layout,
      // Outside a stream, every line's width is read again: cheap next to laying the text out, and
      // nothing has to vouch that the lines before the change kept theirs.
      if (view.isStreaming) changedFrom else 0,
      view.trailingMarginBottomPx(),
      view.renderedMarkdown,
      keepsText = !view.isStreaming,
    )
  }

  /**
   * [changedFrom] is where the shown text changed. While streaming, the size comes from the
   * view's own layout, which reflowed only the edit; measuring would lay all the text out again.
   */
  fun invalidateLayout(changedFrom: Int = 0) {
    // Justified lines measure their natural width in the measurement's layout, not the view's.
    val layout = view.layout.takeIf { view.isStreaming && !view.isJustified }
    val heightChanged =
      layout?.let { MeasurementStore.storeLaidOut(view.id, it, changedFrom, view.trailingMarginBottomPx(), view.renderedMarkdown) }
        ?: MeasurementStore.store(
          view.id,
          view.text,
          view.paint,
          view.trailingMarginBottomPx(),
          view.renderedMarkdown,
          viewWidthPx = view.layout?.width ?: (view.width - view.compoundPaddingLeft - view.compoundPaddingRight).coerceAtLeast(0),
        )
    updateHeight(heightChanged)
  }

  private fun updateHeight(heightChanged: Boolean) {
    if (!heightChanged) return
    val stateWrapper = view.stateWrapper ?: return
    val state = Arguments.createMap()
    state.putInt("forceHeightRecalculationCounter", ++forceHeightRecalculationCounter)
    stateWrapper.updateState(state)
  }

  fun releaseMeasurementStore() {
    MeasurementStore.release(view.id)
  }
}
