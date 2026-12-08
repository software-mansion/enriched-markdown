package com.swmansion.enriched.markdown.spoiler

import android.animation.ValueAnimator
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import android.provider.Settings
import android.text.Layout
import android.text.Spannable
import android.text.Spanned
import android.text.TextPaint
import android.view.View
import android.view.ViewTreeObserver
import android.view.animation.AnimationUtils
import android.widget.TextView
import androidx.core.graphics.withTranslation
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.styles.SpoilerStyle
import java.lang.ref.WeakReference
import kotlin.math.roundToLong

/** Draws a [SpoilerSliceOverlay] over each line of every concealed spoiler, and runs reveals. */
class SpoilerOverlayDrawer(
  textView: TextView,
) {
  private class LiveSlice(
    val span: SpoilerSpan,
    val overlay: SpoilerSliceOverlay,
    val slice: SpoilerSlice,
    val contentVersion: Int,
  )

  private class Reveal(
    val startTime: Long,
    val durationMillis: Long,
    val onComplete: () -> Unit,
  ) {
    fun progressAt(time: Long): Float = if (durationMillis <= 0) 1f else ((time - startTime).toFloat() / durationMillis).coerceIn(0f, 1f)
  }

  private class SlicePlacement(
    val line: Int,
    val start: Int,
    val end: Int,
    val rect: SliceRect,
  )

  private val textViewReference = WeakReference(textView)
  private val animator = SpoilerAnimator(::onFrame)

  private val slices = LinkedHashMap<SliceKey, LiveSlice>()
  private val reveals = LinkedHashMap<SpoilerSpan, Reveal>()

  private val activeKeys = HashSet<SliceKey>()

  // The animated slices of the last draw, in the view's coordinates. Each animation frame costs a
  // window frame, so the frame loop runs only while one of them is shown; meanwhile a pre-draw
  // listener watches for one to come into view (a scroll, a layout change).
  private val animatedRects = ArrayList<SliceRect>()
  private val visibleRect = Rect()
  private var resumeListener: ViewTreeObserver.OnPreDrawListener? = null
  private var resumeObserver: ViewTreeObserver? = null
  private val placements = ArrayList<SlicePlacement>()

  // On a hardware canvas (Android 10+) the animated slices go into their own RenderNode, so a frame
  // that only animates them records that node again instead of the whole text view (its text and
  // the slices' placement). The slices the last full draw put there, with their rects:
  private val animatedLayer: SpoilerAnimatedLayer? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) SpoilerAnimatedLayer() else null
  private val layeredSlices = ArrayList<LiveSlice>()
  private val layeredRects = ArrayList<SliceRect>()
  private val metricsPaint = TextPaint()
  private val fontMetrics = Paint.FontMetrics()

  private var style: SpoilerStyle? = null

  // The overlays' view of the text view, kept off this class's own API.
  private val host =
    object : SpoilerOverlayHost {
      // Read on each use: a configuration change the view handles itself can alter it while it lives.
      override val density: Float
        get() =
          textViewReference
            .get()
            ?.resources
            ?.displayMetrics
            ?.density ?: 1f

      override fun invalidate() {
        textViewReference.get()?.postInvalidateOnAnimation()
      }
    }

  /** The `spoilerOverlay` prop; the overlay it picks is tuned by the spoiler style. */
  var overlayMode: SpoilerOverlayMode = SpoilerOverlayMode.PARTICLES
    set(value) {
      if (field == value) return
      field = value
      updateOverlay()
    }

  private var spoilerOverlay: SpoilerOverlay = SpoilerOverlay.Particles()
    set(value) {
      if (field == value) return
      field = value
      rebuild()
    }

  fun registerSpans(spans: Array<SpoilerSpan>) {
    if (spans.isEmpty()) return
    // The spoiler style is per document, so any span of one render carries it.
    val newStyle = spans[0].styleCache.spoilerStyle
    if (style == newStyle) return
    val restyled = style != null
    style = newStyle
    if (restyled) rebuild()
    updateOverlay()
  }

  private fun updateOverlay() {
    val style = style ?: return
    spoilerOverlay = overlayMode.toOverlay(style)
  }

  fun draw(canvas: Canvas) {
    val ctx = buildContext() ?: return stopWaitingToBeShown()
    val style = style ?: return stopWaitingToBeShown()
    val now = AnimationUtils.currentAnimationTimeMillis()
    advanceReveals(now)

    activeKeys.clear()
    animatedRects.clear()
    layeredSlices.clear()
    layeredRects.clear()
    // A reveal changes the text's alpha every frame, so the text view draws whole meanwhile anyway.
    val layered = animatedLayer != null && canvas.isHardwareAccelerated && reveals.isEmpty()
    for (span in ctx.spans) {
      if (span.revealed) continue
      val spanStart = ctx.text.getSpanStart(span)
      val spanEnd = ctx.text.getSpanEnd(span)
      if (spanStart < 0 || spanEnd < 0 || spanStart >= spanEnd) continue

      collectPlacements(ctx, span, spanStart, spanEnd)
      val reveal = reveals[span]
      for ((index, placement) in placements.withIndex()) {
        val key = SliceKey(span, placement.line, placement.start, placement.end)
        var existing = slices[key]
        // New content under a slice that stayed put (an image loading) starts its overlay over,
        // so nothing it cached goes stale. A reveal in flight keeps fading out what it started with.
        if (existing != null && existing.contentVersion != span.contentVersion && reveal == null) {
          slices.remove(key)?.overlay?.onRemoved()
          existing = null
        }
        // A reveal in flight only fades out the slices it started with.
        if (existing == null && reveal != null) continue
        val live =
          existing ?: LiveSlice(
            span = span,
            overlay = spoilerOverlay.createSliceOverlay(host, style),
            slice = SpoilerSlice(spanStart, spanEnd, placement.start, placement.end, ctx.text),
            contentVersion = span.contentVersion,
          ).also { slices[key] = it }
        activeKeys.add(key)

        live.slice.place(
          layout = ctx.layout,
          rect = placement.rect,
          lineBaseline = ctx.layout.getLineBaseline(placement.line).toFloat(),
          paddingLeft = ctx.paddingLeft,
          paddingTop = ctx.paddingTop,
          isRtl = ctx.layout.getParagraphDirection(placement.line) == Layout.DIR_RIGHT_TO_LEFT,
          index = index,
          count = placements.size,
          frameTimeMillis = now,
        )
        if (layered && live.overlay.isAnimated) {
          layeredSlices.add(live)
          layeredRects.add(placement.rect)
        } else {
          drawSlice(canvas, live, placement.rect, reveal?.progressAt(now))
        }
        if (live.overlay.isAnimated) animatedRects.add(placement.rect)
      }
    }

    pruneStaleSlices()

    if (layeredSlices.isNotEmpty()) {
      recordAnimatedLayer()
      animatedLayer?.drawInto(canvas)
    } else if (canvas.isHardwareAccelerated) {
      // The text view's display list no longer draws the node. A snapshot's software draw leaves it
      // alone: the display list on screen still does.
      animatedLayer?.discard()
    }

    if (reveals.isNotEmpty() || showsAnimatedSlice()) {
      stopWaitingToBeShown()
      animator.requestFrame()
    } else if (animatedRects.isNotEmpty()) {
      waitToBeShown()
    } else {
      stopWaitingToBeShown()
    }
  }

  // Whether the part of the text view within the window and the views that clip their children (a
  // native ScrollView does; React Native's views clip on the canvas instead, so within them this errs
  // toward animating) holds an animated slice.
  private fun showsAnimatedSlice(): Boolean {
    if (animatedRects.isEmpty()) return false
    val textView = textViewReference.get() ?: return false
    if (!textView.getLocalVisibleRect(visibleRect)) return false
    // getLocalVisibleRect maps back by an offset only: under a scaled or rotated view, or one a view
    // Animation transforms, its rect is off, so any part shown counts.
    if (!onlyTranslatedUpTo(textView)) return true
    for (index in animatedRects.indices) {
      val rect = animatedRects[index]
      if (rect.left < visibleRect.right &&
        rect.left + rect.width > visibleRect.left &&
        rect.top < visibleRect.bottom &&
        rect.top + rect.height > visibleRect.top
      ) {
        return true
      }
    }
    return false
  }

  private fun onlyTranslatedUpTo(view: View): Boolean {
    var current: Any? = view
    while (current is View) {
      // A view Animation (ScaleAnimation and the like) transforms by its own matrix, not these properties.
      if (current.scaleX != 1f || current.scaleY != 1f || current.rotation != 0f || current.rotationX != 0f ||
        current.rotationY != 0f || current.animation != null
      ) {
        return false
      }
      current = current.parent
    }
    return true
  }

  private fun waitToBeShown() {
    if (resumeListener != null) return
    val textView = textViewReference.get() ?: return
    val listener =
      ViewTreeObserver.OnPreDrawListener {
        if (showsAnimatedSlice()) {
          stopWaitingToBeShown()
          textViewReference.get()?.invalidate()
        }
        true
      }
    resumeObserver = textView.viewTreeObserver.also { it.addOnPreDrawListener(listener) }
    resumeListener = listener
  }

  private fun stopWaitingToBeShown() {
    val listener = resumeListener ?: return
    resumeListener = null
    val observer = resumeObserver?.takeIf { it.isAlive } ?: textViewReference.get()?.viewTreeObserver
    observer?.removeOnPreDrawListener(listener)
    resumeObserver = null
  }

  fun revealSpan(
    span: SpoilerSpan,
    onAllComplete: () -> Unit,
  ) {
    if (span.revealed) {
      onAllComplete()
      return
    }
    val inFlight = reveals[span]
    if (inFlight != null) {
      reveals[span] =
        Reveal(inFlight.startTime, inFlight.durationMillis) {
          inFlight.onComplete()
          onAllComplete()
        }
      return
    }
    // Nothing on screen to fade out: the span was never drawn, or has no area.
    if (slices.keys.none { it.span === span }) {
      span.markRevealed()
      refreshText(span)
      onAllComplete()
      return
    }
    span.markRevealing()
    reveals[span] =
      Reveal(AnimationUtils.currentAnimationTimeMillis(), revealDurationMillis(), onAllComplete)
    textViewReference.get()?.invalidate()
  }

  fun stop() {
    animator.stop()
    stopWaitingToBeShown()
    forgetLayeredSlices()
    animatedLayer?.discard()
    slices.keys.toList().forEach(::dropSlice)
    reveals.keys.toList().forEach(::finishReveal)
  }

  // A reveal runs on its own clock rather than a ValueAnimator's, so it applies the system's
  // animator duration scale itself: slower or faster, or at once with animations turned off.
  private fun revealDurationMillis(): Long = (spoilerOverlay.revealDurationMillis * animatorDurationScale()).roundToLong()

  private fun animatorDurationScale(): Float {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return ValueAnimator.getDurationScale()
    // The process can turn animators off without touching the setting, as battery saver does.
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !ValueAnimator.areAnimatorsEnabled()) return 0f
    val resolver = textViewReference.get()?.context?.contentResolver ?: return 1f
    return Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f).coerceAtLeast(0f)
  }

  private fun onFrame() {
    val textView = textViewReference.get() ?: return stop()
    val now = AnimationUtils.currentAnimationTimeMillis()
    // Ahead of the draw, so the text is drawn at the alpha the overlays fade by this frame.
    advanceReveals(now)
    val parent = textView.parent
    // The slices drawn in place (no layered ones since the last full draw, or a reveal), a hidden
    // view or window, or a dirty one: invalidate. A hidden one draws nothing until it shows again,
    // which stops the loop, and its next draw starts it over. A dirty one may only have moved, which
    // keeps its display list and draws nothing; invalidating it redraws it whole, and that draw
    // records the slices and asks for the next frame. One already invalidated ignores this.
    if (layeredSlices.isEmpty() ||
      reveals.isNotEmpty() ||
      parent == null ||
      !textView.isShown ||
      textView.windowVisibility != View.VISIBLE ||
      textView.isDirty
    ) {
      textView.invalidate()
      return
    }
    // Only the animated slices change: record their node again and have the window draw a frame,
    // as a change to a view's drawing property does. The text view keeps its display list.
    if (!showsAnimatedSlice()) return waitToBeShown()
    for (live in layeredSlices) live.slice.frameTimeMillis = now
    recordAnimatedLayer()
    parent.onDescendantInvalidated(textView, textView)
    animator.requestFrame()
  }

  private fun recordAnimatedLayer() {
    val textView = textViewReference.get() ?: return
    animatedLayer?.record(textView.width, textView.height) { canvas ->
      for (index in layeredSlices.indices) {
        val rect = layeredRects[index]
        canvas.withTranslation(rect.left, rect.top) {
          clipRect(0f, 0f, rect.width, rect.height)
          layeredSlices[index].overlay.draw(this, layeredSlices[index].slice)
        }
      }
    }
  }

  private fun collectPlacements(
    ctx: SpoilerDrawContext,
    span: SpoilerSpan,
    spanStart: Int,
    spanEnd: Int,
  ) {
    placements.clear()

    // Measured with the block's font size, which can differ from the view's (e.g. in a heading).
    metricsPaint.set(ctx.layout.paint)
    metricsPaint.textSize = span.blockStyle.fontSize
    metricsPaint.getFontMetrics(fontMetrics)

    val firstLine = ctx.layout.getLineForOffset(spanStart)
    val lastLine = ctx.layout.getLineForOffset(spanEnd)
    for (line in firstLine..lastLine) {
      val start = maxOf(spanStart, ctx.layout.getLineStart(line))
      val end = minOf(spanEnd, ctx.layout.getLineEnd(line))
      if (start >= end) continue

      val rect =
        computeSliceRect(
          ctx.layout,
          line,
          start,
          end,
          fontMetrics,
          ctx.paddingLeft,
          ctx.paddingTop,
        ) ?: continue
      placements.add(SlicePlacement(line, start, end, rect))
    }
  }

  private fun drawSlice(
    canvas: Canvas,
    live: LiveSlice,
    rect: SliceRect,
    revealProgress: Float?,
  ) {
    canvas.withTranslation(rect.left, rect.top) {
      clipRect(0f, 0f, rect.width, rect.height)
      if (revealProgress != null) {
        live.overlay.drawReveal(this, live.slice, revealProgress)
      } else {
        live.overlay.draw(this, live.slice)
      }
    }
  }

  private fun advanceReveals(now: Long) {
    if (reveals.isEmpty()) return
    val finished = mutableListOf<SpoilerSpan>()
    for ((span, reveal) in reveals.entries.toList()) {
      val progress = reveal.progressAt(now)
      val textAlpha = 1f - overlayAlphaAt(progress)
      if (span.textAlpha != textAlpha) {
        span.textAlpha = textAlpha
        refreshText(span)
      }
      if (progress >= 1f) finished.add(span)
    }
    finished.forEach(::finishReveal)
  }

  private fun finishReveal(span: SpoilerSpan) {
    val reveal = reveals.remove(span) ?: return
    forgetLayeredSlices()
    slices.keys.filter { it.span === span }.forEach { key -> slices.remove(key)?.overlay?.onRemoved() }
    span.markRevealed()
    refreshText(span)
    reveal.onComplete()
  }

  private fun pruneStaleSlices() {
    if (slices.size == activeKeys.size) return
    // Not among this draw's slices, so not among the layered ones it just listed either.
    slices.keys.filter { it !in activeKeys }.forEach { dropSlice(it, forgetLayered = false) }
  }

  // A reflow, an overlay switch or a detach can drop a slice mid-reveal; finishing the reveal
  // keeps the span from being stuck in `revealing` with nothing left to complete it.
  private fun dropSlice(
    key: SliceKey,
    forgetLayered: Boolean = true,
  ) {
    val live = slices.remove(key) ?: return
    if (forgetLayered) forgetLayeredSlices()
    live.overlay.onRemoved()
    finishReveal(live.span)
  }

  // Slices leaving between draws: frames draw the text view whole until its next draw lists the
  // animated slices again, so none draws a removed overlay.
  private fun forgetLayeredSlices() {
    layeredSlices.clear()
    layeredRects.clear()
  }

  private fun rebuild() {
    slices.keys.toList().forEach(::dropSlice)
    textViewReference.get()?.invalidate()
  }

  // A selectable TextView caches its rendered text per block, which a plain invalidate() does not
  // refresh; setting the span again marks its range dirty.
  private fun refreshText(span: SpoilerSpan) {
    val textView = textViewReference.get() ?: return
    val text = textView.text as? Spannable
    val start = text?.getSpanStart(span) ?: -1
    if (text != null && start >= 0) {
      text.setSpan(span, start, text.getSpanEnd(span), text.getSpanFlags(span))
    }
    textView.invalidate()
  }

  private fun buildContext(): SpoilerDrawContext? {
    val textView = textViewReference.get() ?: return null
    val layout = textView.layout ?: return null
    val text = textView.text as? Spanned ?: return null
    val spans = text.getSpans(0, text.length, SpoilerSpan::class.java)
    if (spans.isEmpty()) return null
    return SpoilerDrawContext(
      textView = textView,
      layout = layout,
      text = text,
      spans = spans,
      paddingLeft = textView.totalPaddingLeft.toFloat(),
      paddingTop = textView.totalPaddingTop.toFloat(),
    )
  }

  companion object {
    fun setupIfNeeded(
      textView: TextView,
      styledText: CharSequence,
      existing: SpoilerOverlayDrawer?,
      overlayMode: SpoilerOverlayMode = SpoilerOverlayMode.PARTICLES,
    ): SpoilerOverlayDrawer? {
      if (styledText !is Spanned) return tearDown(existing)
      val spans = styledText.getSpans(0, styledText.length, SpoilerSpan::class.java)
      if (spans.isEmpty()) return tearDown(existing)
      val drawer = existing ?: SpoilerOverlayDrawer(textView)
      drawer.overlayMode = overlayMode
      drawer.registerSpans(spans)
      return drawer
    }

    /**
     * A restyle renders the same content again with fresh spans, so reveals the reader already
     * made are carried over by position whenever the text itself is unchanged.
     */
    fun carryOverReveals(
      previousText: CharSequence?,
      nextText: CharSequence,
    ) {
      if (previousText !is Spanned || nextText !is Spanned) return
      if (previousText.toString() != nextText.toString()) return
      val previous = previousText.spoilerSpansInOrder()
      val next = nextText.spoilerSpansInOrder()
      if (previous.size != next.size) return
      previous.zip(next).forEach { (old, new) ->
        if (old.revealed || old.revealing) new.markRevealed()
      }
    }

    private fun Spanned.spoilerSpansInOrder(): List<SpoilerSpan> =
      getSpans(0, length, SpoilerSpan::class.java).sortedBy { getSpanStart(it) }

    private fun tearDown(existing: SpoilerOverlayDrawer?): Nothing? {
      existing?.stop()
      return null
    }
  }
}
